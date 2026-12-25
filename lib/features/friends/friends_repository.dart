import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore/firestore_paths.dart';
import '../../core/notifications/push_notification_service.dart';
import '../profile/profile_model.dart';
import 'friends_model.dart';

/// Short-lived in-memory cache for `publicProfiles/{uid}` reads to conserve
/// Firestore Spark quota across Friends and Notifications transitions.
class FriendsProfileCache {
  FriendsProfileCache({
    this.ttl = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final DateTime Function() _clock;
  final Map<String, _CachedProfileEntry> _entries =
      <String, _CachedProfileEntry>{};
  final Map<String, Future<ProfileRecord?>> _inFlight =
      <String, Future<ProfileRecord?>>{};

  ProfileRecord? getFresh(String uid) {
    final entry = _entries[uid];
    if (entry == null) return null;
    if (_clock().difference(entry.storedAt) >= ttl) {
      _entries.remove(uid);
      return null;
    }
    return entry.profile;
  }

  void put(ProfileRecord profile) {
    _entries[profile.uid] = _CachedProfileEntry(
      profile: profile,
      storedAt: _clock(),
    );
  }

  Future<ProfileRecord?> getOrLoad(
    String uid,
    Future<ProfileRecord?> Function() loader, {
    bool forceRefresh = false,
  }) {
    if (!forceRefresh) {
      final cached = getFresh(uid);
      if (cached != null) return Future<ProfileRecord?>.value(cached);
    }
    final existingFlight = _inFlight[uid];
    if (existingFlight != null) return existingFlight;

    final future = () async {
      try {
        final loaded = await loader();
        if (loaded != null) {
          put(loaded);
        } else if (forceRefresh) {
          _entries.remove(uid);
        }
        return loaded;
      } finally {
        _inFlight.remove(uid);
      }
    }();
    _inFlight[uid] = future;
    return future;
  }

  void clear() {
    _entries.clear();
    _inFlight.clear();
  }
}

class _CachedProfileEntry {
  const _CachedProfileEntry({required this.profile, required this.storedAt});

  final ProfileRecord profile;
  final DateTime storedAt;
}

class FriendsRepository implements FriendsDataSource {
  FriendsRepository({
    FirebaseFirestore? firestore,
    FriendsProfileCache? profileCache,
    Duration profileCacheTtl = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _profileCache =
           profileCache ??
           (firestore == null
               ? _sharedProfileCache
               : FriendsProfileCache(ttl: profileCacheTtl, clock: clock));

  static final FriendsProfileCache _sharedProfileCache = FriendsProfileCache();

  /// Clears the shared in-memory profile cache (e.g. on sign-out to prevent
  /// cross-account data leaks).
  static void clearSharedCache() => _sharedProfileCache.clear();

  final FirebaseFirestore _firestore;
  final FriendsProfileCache _profileCache;

  @override
  void clearCache() {
    _profileCache.clear();
  }

  DocumentReference<Map<String, dynamic>> _relationshipDoc(
    String uidA,
    String uidB,
  ) => _firestore.doc(FirestorePaths.friendship(uidA, uidB));

  DocumentReference<Map<String, dynamic>> _blockedDoc(
    String ownerUid,
    String blockedUid,
  ) => _firestore.doc(FirestorePaths.blockedUser(ownerUid, blockedUid));

  @override
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  }) async {
    if (forceRefresh) {
      _profileCache.clear();
    }
    try {
      final results = await Future.wait<Object>([
        _queryRelationships(uid: uid, status: RelationshipStatus.accepted),
        _queryRelationships(uid: uid, status: RelationshipStatus.pending),
        _loadBlockedUids(uid),
      ]);

      final acceptedRecords = results[0] as List<FriendshipRecord>;
      final pendingRecords = results[1] as List<FriendshipRecord>;
      final blockedUids = results[2] as Set<String>;

    final incomingRecords = <FriendshipRecord>[];
    final outgoingRecords = <FriendshipRecord>[];
    for (final record in pendingRecords) {
      if (record.recipientUid == uid) {
        incomingRecords.add(record);
      } else if (record.requesterUid == uid) {
        outgoingRecords.add(record);
      }
    }

    final excludedFromSuggestions = <String>{uid, ...blockedUids};
    final uidsToHydrate = <String>{...blockedUids};
    for (final record in acceptedRecords) {
      final other = record.otherUid(uid);
      excludedFromSuggestions.add(other);
      uidsToHydrate.add(other);
    }
    for (final record in incomingRecords) {
      final other = record.otherUid(uid);
      excludedFromSuggestions.add(other);
      uidsToHydrate.add(other);
    }
    for (final record in outgoingRecords) {
      final other = record.otherUid(uid);
      excludedFromSuggestions.add(other);
      uidsToHydrate.add(other);
    }

      final profiles = await _loadProfilesByUid(
        uidsToHydrate,
        forceRefresh: forceRefresh,
      );

      final friends = <FriendPerson>[];
      for (final record in acceptedRecords) {
        final otherUid = record.otherUid(uid);
        if (blockedUids.contains(otherUid)) continue;
        final profile = profiles[otherUid] ?? _fallbackProfile(otherUid);
        friends.add(
          FriendPerson(
            profile: profile,
            state: FriendRelationshipState.friends,
            relationship: record,
          ),
        );
      }

      final incoming = <FriendPerson>[];
      for (final record in incomingRecords) {
        final otherUid = record.otherUid(uid);
        if (blockedUids.contains(otherUid)) continue;
        final profile = profiles[otherUid] ?? _fallbackProfile(otherUid);
        incoming.add(
          FriendPerson(
            profile: profile,
            state: FriendRelationshipState.incomingPending,
            relationship: record,
          ),
        );
      }

      final outgoing = <FriendPerson>[];
      for (final record in outgoingRecords) {
        final otherUid = record.otherUid(uid);
        if (blockedUids.contains(otherUid)) continue;
        final profile = profiles[otherUid] ?? _fallbackProfile(otherUid);
        outgoing.add(
          FriendPerson(
            profile: profile,
            state: FriendRelationshipState.outgoingPending,
            relationship: record,
          ),
        );
      }

      final blocked = blockedUids
          .map(
            (blockedUid) => FriendPerson(
              profile: profiles[blockedUid] ?? _fallbackProfile(blockedUid),
              state: FriendRelationshipState.blockedByMe,
            ),
          )
          .toList(growable: false);

      final suggestions = await _loadSuggestions(
        currentUid: uid,
        excludedUids: excludedFromSuggestions,
      );

      return FriendsSnapshot(
        friends: friends,
        incoming: incoming,
        outgoing: outgoing,
        blocked: blocked,
        suggestions: suggestions,
      );
    } on FriendsOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<int> loadIncomingCount(String uid) async {
    try {
      final snapshot = await _firestore
          .collectionGroup('relationships')
          .where('memberUids', arrayContains: uid)
          .where('status', isEqualTo: RelationshipStatus.pending.value)
          .orderBy('updatedAt', descending: true)
          .limit(FriendsRules.maxPendingCountLimit)
          .get();

      var count = 0;
      for (final doc in snapshot.docs) {
        if (doc.data()['recipientUid'] == uid) {
          count += 1;
        }
      }
      return count;
    } on FirebaseException {
      return 0;
    }
  }

  @override
  Future<FriendPerson?> searchByUsername({
    required String currentUid,
    required String rawTag,
  }) async {
    final normalized = FriendsRules.normalizeSearchTag(rawTag);
    if (!ProfileUsernamePolicy.isValid(normalized)) {
      throw const FriendsOperationException(
        'Geçerli bir kullanıcı adı girin (3-24 karakter).',
      );
    }

    try {
      final querySnapshot = await _firestore
          .collection(FirestorePaths.publicProfiles)
          .where('profileVisibility', isEqualTo: 'public')
          .where('username', isEqualTo: normalized)
          .limit(FriendsRules.maxSearchQueryLimit)
          .get();

      if (querySnapshot.docs.isEmpty) {
        return null;
      }

      final doc = querySnapshot.docs.first;
      final profile = _safeParseProfile(doc);
      if (profile == null) return null;
      _profileCache.put(profile);

      if (profile.uid == currentUid) {
        return FriendPerson(
          profile: profile,
          state: FriendRelationshipState.self,
        );
      }

      final results = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>(
        [
          _relationshipDoc(currentUid, profile.uid).get(),
          _blockedDoc(currentUid, profile.uid).get(),
        ],
      );

      final relSnapshot = results[0];
      final blockedSnapshot = results[1];
      final relationship = _safeParseRelationship(relSnapshot);
      final blockedByMe = blockedSnapshot.exists;

      final state = FriendsRules.relationshipStateFor(
        currentUid: currentUid,
        targetUid: profile.uid,
        relationship: relationship,
        blockedByMe: blockedByMe,
      );

      return FriendPerson(
        profile: profile,
        state: state,
        relationship: relationship,
      );
    } on FriendsOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> sendRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    if (currentUid == targetUid) {
      throw const FriendsOperationException(
        'Kendinize arkadaşlık isteği gönderemezsiniz.',
      );
    }

    try {
      final pair = FirestorePaths.canonicalPairUids(currentUid, targetUid);
      final ref = _relationshipDoc(currentUid, targetUid);
      final results = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>(
        [ref.get(), _blockedDoc(currentUid, targetUid).get()],
      );

      final existing = _safeParseRelationship(results[0]);
      final blockedByMe = results[1].exists;
      final state = FriendsRules.relationshipStateFor(
        currentUid: currentUid,
        targetUid: targetUid,
        relationship: existing,
        blockedByMe: blockedByMe,
      );

      if (state != FriendRelationshipState.none) {
        if (state == FriendRelationshipState.incomingPending ||
            state == FriendRelationshipState.friends ||
            state == FriendRelationshipState.outgoingPending) {
          throw FriendRequestConflictException(
            state: state,
            relationship: existing,
            message: state == FriendRelationshipState.incomingPending
                ? 'Bu kişi size zaten istek göndermiş. Kabul Et veya Reddet seçeneğini kullanabilirsiniz.'
                : FriendsRules.actionErrorMessage(state),
          );
        }
        throw FriendsOperationException(FriendsRules.actionErrorMessage(state));
      }

      if (existing == null) {
        try {
          await ref.set(<String, Object?>{
            'memberUids': pair,
            'requesterUid': currentUid,
            'recipientUid': targetUid,
            'status': RelationshipStatus.pending.value,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } on FirebaseException catch (writeError) {
          if (writeError.code == 'already-exists' ||
              writeError.code == 'permission-denied') {
            final reloaded = await _tryReadRelationship(ref);
            if (reloaded != null) {
              final reloadedState = FriendsRules.relationshipStateFor(
                currentUid: currentUid,
                targetUid: targetUid,
                relationship: reloaded,
                blockedByMe: false,
              );
              if (reloadedState == FriendRelationshipState.incomingPending ||
                  reloadedState == FriendRelationshipState.friends ||
                  reloadedState == FriendRelationshipState.outgoingPending) {
                throw FriendRequestConflictException(
                  state: reloadedState,
                  relationship: reloaded,
                  message:
                      reloadedState == FriendRelationshipState.incomingPending
                      ? 'Bu kişi size zaten istek göndermiş. Kabul Et veya Reddet seçeneğini kullanabilirsiniz.'
                      : FriendsRules.actionErrorMessage(reloadedState),
                );
              }
            }
          }
          rethrow;
        }
      } else {
        await ref.update(<String, Object?>{
          'requesterUid': currentUid,
          'recipientUid': targetUid,
          'status': RelationshipStatus.pending.value,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      unawaited(
        PushDispatchService.dispatch(
          recipientUid: targetUid,
          type: 'friend_request',
          title: 'Arkadaşlık İsteği',
          body: 'Yeni bir arkadaşlık isteği aldınız.',
        ),
      );
    } on FriendsOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> acceptRequest({
    required String currentUid,
    required String targetUid,
  }) => _updateStatus(
    currentUid: currentUid,
    targetUid: targetUid,
    status: RelationshipStatus.accepted,
  );

  @override
  Future<void> declineRequest({
    required String currentUid,
    required String targetUid,
  }) => _updateStatus(
    currentUid: currentUid,
    targetUid: targetUid,
    status: RelationshipStatus.declined,
  );

  @override
  Future<void> cancelRequest({
    required String currentUid,
    required String targetUid,
  }) => _updateStatus(
    currentUid: currentUid,
    targetUid: targetUid,
    status: RelationshipStatus.cancelled,
  );

  @override
  Future<void> removeFriend({
    required String currentUid,
    required String targetUid,
  }) => _updateStatus(
    currentUid: currentUid,
    targetUid: targetUid,
    status: RelationshipStatus.removed,
  );

  @override
  Future<void> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    if (currentUid == targetUid) {
      throw const FriendsOperationException('Kendinizi engelleyemezsiniz.');
    }
    try {
      final relRef = _relationshipDoc(currentUid, targetUid);
      final blockedRef = _blockedDoc(currentUid, targetUid);
      final results = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>(
        [relRef.get(), blockedRef.get()],
      );
      final existing = _safeParseRelationship(results[0]);
      final alreadyBlocked = results[1].exists;

      final batch = _firestore.batch();
      var hasWrites = false;
      if (!alreadyBlocked) {
        batch.set(blockedRef, <String, Object?>{
          'uid': targetUid,
          'createdAt': FieldValue.serverTimestamp(),
        });
        hasWrites = true;
      }

      if (existing != null) {
        if (existing.status == RelationshipStatus.accepted) {
          batch.update(relRef, <String, Object?>{
            'status': RelationshipStatus.removed.value,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          hasWrites = true;
        } else if (existing.status == RelationshipStatus.pending) {
          final nextStatus = existing.requesterUid == currentUid
              ? RelationshipStatus.cancelled
              : RelationshipStatus.declined;
          batch.update(relRef, <String, Object?>{
            'status': nextStatus.value,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          hasWrites = true;
        }
      }

      if (hasWrites) {
        await batch.commit();
      }
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    try {
      await _blockedDoc(currentUid, targetUid).delete();
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error), code: error.code);
    }
  }

  Future<void> _updateStatus({
    required String currentUid,
    required String targetUid,
    required RelationshipStatus status,
  }) async {
    try {
      await _relationshipDoc(currentUid, targetUid).update(<String, Object?>{
        'status': status.value,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error), code: error.code);
    }
  }

  Future<List<FriendshipRecord>> _queryRelationships({
    required String uid,
    required RelationshipStatus status,
  }) async {
    final snapshot = await _firestore
        .collectionGroup('relationships')
        .where('memberUids', arrayContains: uid)
        .where('status', isEqualTo: status.value)
        .orderBy('updatedAt', descending: true)
        .get();

    return snapshot.docs
        .map(_safeParseRelationship)
        .whereType<FriendshipRecord>()
        .toList(growable: false);
  }

  Future<Set<String>> _loadBlockedUids(String uid) async {
    final snapshot = await _firestore
        .collection(FirestorePaths.users)
        .doc(uid)
        .collection('blockedUsers')
        .get();
    return snapshot.docs.map((doc) => doc.id).toSet();
  }

  Future<Map<String, ProfileRecord>> _loadProfilesByUid(
    Set<String> uids, {
    bool forceRefresh = false,
  }) async {
    if (uids.isEmpty) return const <String, ProfileRecord>{};

    final entries = await Future.wait<MapEntry<String, ProfileRecord>?>(
      uids.map((uid) async {
        final profile = await _profileCache.getOrLoad(uid, () async {
          try {
            final snap = await _firestore
                .doc(FirestorePaths.publicProfile(uid))
                .get();
            return _safeParseProfile(snap);
          } catch (_) {
            return null;
          }
        }, forceRefresh: forceRefresh);
        return profile == null ? null : MapEntry(uid, profile);
      }),
    );

    final map = <String, ProfileRecord>{};
    for (final entry in entries) {
      if (entry != null) {
        map[entry.key] = entry.value;
      }
    }
    return map;
  }

  Future<List<FriendPerson>> _loadSuggestions({
    required String currentUid,
    required Set<String> excludedUids,
  }) async {
    try {
      final snapshot = await _firestore
          .collection(FirestorePaths.publicProfiles)
          .where('profileVisibility', isEqualTo: 'public')
          .limit(FriendsRules.maxSuggestions)
          .get();

      final suggestions = <FriendPerson>[];
      for (final doc in snapshot.docs) {
        if (excludedUids.contains(doc.id)) continue;
        final profile = _safeParseProfile(doc);
        if (profile == null || profile.uid == currentUid) continue;
        _profileCache.put(profile);
        suggestions.add(
          FriendPerson(profile: profile, state: FriendRelationshipState.none),
        );
      }
      return suggestions;
    } on FirebaseException {
      // Fail closed with an empty list instead of surfacing fake data or crashing.
      return const <FriendPerson>[];
    }
  }

  Future<FriendshipRecord?> _tryReadRelationship(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    try {
      final snap = await ref.get();
      return _safeParseRelationship(snap);
    } catch (_) {
      return null;
    }
  }

  ProfileRecord? _safeParseProfile(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ProfileRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  FriendshipRecord? _safeParseRelationship(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return FriendshipRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ProfileRecord _fallbackProfile(String uid) =>
      ProfileRecord(uid: uid, displayName: 'Kullanıcı');

  String _friendlyError(FirebaseException error) {
    final base = switch (error.code) {
      'permission-denied' =>
        'Bu işlem gerçekleştirilemiyor. Gizlilik veya engel ayarlarını kontrol edin.',
      'failed-precondition' =>
        'Sunucu dizini veya işlem ön koşulu henüz hazır değil.',
      'not-found' => 'Kayıt bulunamadı.',
      'unavailable' ||
      'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
      _ => 'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
    };
    return '$base (Kod: ${error.code})';
  }
}
