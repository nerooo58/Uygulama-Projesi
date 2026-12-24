import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore/firestore_paths.dart';
import '../profile/profile_model.dart';
import 'friends_model.dart';

class FriendsRepository implements FriendsDataSource {
  FriendsRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _relationshipDoc(
    String uidA,
    String uidB,
  ) => _firestore.doc(FirestorePaths.friendship(uidA, uidB));

  DocumentReference<Map<String, dynamic>> _blockedDoc(
    String ownerUid,
    String blockedUid,
  ) => _firestore.doc(FirestorePaths.blockedUser(ownerUid, blockedUid));

  @override
  Future<FriendsSnapshot> loadOverview(String uid) async {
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

    final profiles = await _loadProfilesByUid(uidsToHydrate);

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

    QuerySnapshot<Map<String, dynamic>> querySnapshot;
    try {
      querySnapshot = await _firestore
          .collection(FirestorePaths.publicProfiles)
          .where('profileVisibility', isEqualTo: 'public')
          .where('username', isEqualTo: normalized)
          .limit(FriendsRules.maxSearchQueryLimit)
          .get();
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        return null;
      }
      throw FriendsOperationException(_friendlyError(error));
    }

    if (querySnapshot.docs.isEmpty) {
      return null;
    }

    final doc = querySnapshot.docs.first;
    final profile = ProfileRecord.fromSnapshot(doc);
    if (profile == null) return null;

    if (profile.uid == currentUid) {
      return FriendPerson(
        profile: profile,
        state: FriendRelationshipState.self,
      );
    }

    final results = await Future.wait<Object?>([
      _relationshipDoc(currentUid, profile.uid).get(),
      _blockedDoc(currentUid, profile.uid).get(),
    ]);

    final relSnapshot = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    final blockedSnapshot =
        results[1] as DocumentSnapshot<Map<String, dynamic>>;
    final relationship = FriendshipRecord.fromSnapshot(relSnapshot);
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

      final existing = FriendshipRecord.fromSnapshot(results[0]);
      final blockedByMe = results[1].exists;
      final state = FriendsRules.relationshipStateFor(
        currentUid: currentUid,
        targetUid: targetUid,
        relationship: existing,
        blockedByMe: blockedByMe,
      );

      if (state != FriendRelationshipState.none) {
        throw FriendsOperationException(FriendsRules.actionErrorMessage(state));
      }

      if (existing == null) {
        await ref.set(<String, Object?>{
          'memberUids': pair,
          'requesterUid': currentUid,
          'recipientUid': targetUid,
          'status': RelationshipStatus.pending.value,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await ref.update(<String, Object?>{
          'requesterUid': currentUid,
          'recipientUid': targetUid,
          'status': RelationshipStatus.pending.value,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } on FriendsOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error));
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
      final relSnapshot = await relRef.get();
      final existing = FriendshipRecord.fromSnapshot(relSnapshot);

      final batch = _firestore.batch();
      batch.set(_blockedDoc(currentUid, targetUid), <String, Object?>{
        'uid': targetUid,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (existing != null) {
        if (existing.status == RelationshipStatus.accepted) {
          batch.update(relRef, <String, Object?>{
            'status': RelationshipStatus.removed.value,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } else if (existing.status == RelationshipStatus.pending) {
          final nextStatus = existing.requesterUid == currentUid
              ? RelationshipStatus.cancelled
              : RelationshipStatus.declined;
          batch.update(relRef, <String, Object?>{
            'status': nextStatus.value,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }

      await batch.commit();
    } on FirebaseException catch (error) {
      throw FriendsOperationException(_friendlyError(error));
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
      throw FriendsOperationException(_friendlyError(error));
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
      throw FriendsOperationException(_friendlyError(error));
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
        .map(FriendshipRecord.fromSnapshot)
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
    Set<String> uids,
  ) async {
    if (uids.isEmpty) return const <String, ProfileRecord>{};

    final entries = await Future.wait<MapEntry<String, ProfileRecord>?>(
      uids.map((uid) async {
        try {
          final snap = await _firestore
              .doc(FirestorePaths.publicProfile(uid))
              .get();
          final profile = ProfileRecord.fromSnapshot(snap);
          return profile == null ? null : MapEntry(uid, profile);
        } on FirebaseException {
          return null;
        }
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
        final profile = ProfileRecord.fromSnapshot(doc);
        if (profile == null || profile.uid == currentUid) continue;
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

  ProfileRecord _fallbackProfile(String uid) =>
      ProfileRecord(uid: uid, displayName: 'Kullanıcı');

  String _friendlyError(FirebaseException error) => switch (error.code) {
    'permission-denied' =>
      'Bu işlem gerçekleştirilemiyor. Gizlilik veya engel ayarlarını kontrol edin.',
    'not-found' => 'Kayıt bulunamadı.',
    'unavailable' ||
    'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
    _ => 'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
  };
}
