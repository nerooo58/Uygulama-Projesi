import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore/firestore_paths.dart';
import '../../core/media/cloudinary_config.dart';
import '../../core/media/photo_quota_repository.dart';
import '../../core/notifications/push_notification_service.dart';
import '../friends/friends_model.dart';
import '../friends/friends_repository.dart';
import '../profile/profile_model.dart';
import 'chat_model.dart';

class ChatRepository implements ChatDataSource {
  ChatRepository({
    FirebaseFirestore? firestore,
    FriendsProfileCache? profileCache,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _profileCache =
           profileCache ??
           (firestore == null ? _sharedProfileCache : FriendsProfileCache());

  static final FriendsProfileCache _sharedProfileCache = FriendsProfileCache();

  static void clearSharedCache() => _sharedProfileCache.clear();

  final FirebaseFirestore _firestore;
  final FriendsProfileCache _profileCache;

  DocumentReference<Map<String, dynamic>> _threadDoc(
    String currentUid,
    String peerUid,
  ) => _firestore.doc(FirestorePaths.directConversation(currentUid, peerUid));

  CollectionReference<Map<String, dynamic>> _messagesCol(
    String currentUid,
    String peerUid,
  ) => _threadDoc(currentUid, peerUid).collection('messages');

  DocumentReference<Map<String, dynamic>> _typingDoc(
    String currentUid,
    String peerUid,
    String typingUid,
  ) => _firestore.doc(
    FirestorePaths.directConversationTypingDoc(currentUid, peerUid, typingUid),
  );

  @override
  void clearCache() {
    _profileCache.clear();
  }

  @override
  Stream<List<ChatThreadPreview>> watchThreads(String uid) {
    if (uid.isEmpty) {
      return Stream<List<ChatThreadPreview>>.value(const <ChatThreadPreview>[]);
    }
    return _firestore
        .collectionGroup('threads')
        .where('memberUids', arrayContains: uid)
        .orderBy('updatedAt', descending: true)
        .limit(ChatFormatting.maxThreadsLimit)
        .snapshots()
        .asyncMap((snapshot) async {
          final records = snapshot.docs
              .map(_safeParseThread)
              .whereType<ChatThreadRecord>()
              .toList(growable: false);
          if (records.isEmpty) return const <ChatThreadPreview>[];

          final peerUids = records.map((r) => r.otherUid(uid)).toSet();
          final profiles = await _loadProfiles(peerUids);

          return records
              .map((record) {
                final peerUid = record.otherUid(uid);
                return ChatThreadPreview(
                  thread: record,
                  peer: profiles[peerUid] ?? _fallbackProfile(peerUid),
                );
              })
              .toList(growable: false);
        });
  }

  @override
  Future<void> verifyCanMessage({
    required String currentUid,
    required String peerUid,
  }) async {
    if (currentUid.isEmpty || peerUid.isEmpty || currentUid == peerUid) {
      throw const ChatOperationException(
        'Geçerli bir arkadaş seçmeden mesaj gönderilemez.',
      );
    }
    try {
      final results = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>(
        [
          _firestore.doc(FirestorePaths.friendship(currentUid, peerUid)).get(),
          _firestore
              .doc(FirestorePaths.blockedUser(currentUid, peerUid))
              .get(),
        ],
      );
      if (results[1].exists) {
        throw const ChatOperationException(
          'Engellediğiniz bir kullanıcıya mesaj gönderemezsiniz.',
        );
      }
      final relation = _safeParseRelationship(results[0]);
      if (relation == null || relation.status != RelationshipStatus.accepted) {
        throw const ChatOperationException(
          'Yalnızca arkadaş listenizdeki kişilerle mesajlaşabilirsiniz.',
        );
      }
    } on ChatOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<ChatThreadRecord> getOrCreateThread({
    required String currentUid,
    required String peerUid,
  }) async {
    await verifyCanMessage(currentUid: currentUid, peerUid: peerUid);
    try {
      final ref = _threadDoc(currentUid, peerUid);
      final existing = await ref.get();
      final parsed = _safeParseThread(existing);
      if (parsed != null) return parsed;

      final pair = FirestorePaths.canonicalPairUids(currentUid, peerUid);
      await ref.set(<String, Object?>{
        'memberUids': pair,
        'createdByUid': currentUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      final created = await ref.get();
      final createdParsed = _safeParseThread(created);
      if (createdParsed != null) return createdParsed;
      return ChatThreadRecord(
        path: ref.path,
        firstUid: pair[0],
        secondUid: pair[1],
        memberUids: pair,
        createdByUid: currentUid,
      );
    } on ChatOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Stream<List<ChatMessageRecord>> watchMessages({
    required String currentUid,
    required String peerUid,
    int limit = ChatFormatting.liveMessageLimit,
  }) {
    return _messagesCol(currentUid, peerUid)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(_safeParseMessage)
              .whereType<ChatMessageRecord>()
              .toList(growable: false),
        );
  }

  @override
  Future<List<ChatMessageRecord>> loadOlderMessages({
    required String currentUid,
    required String peerUid,
    required ChatMessageRecord before,
    int limit = ChatFormatting.liveMessageLimit,
  }) async {
    final beforeDate = before.createdAt;
    if (beforeDate == null) return const <ChatMessageRecord>[];
    try {
      final snapshot = await _messagesCol(currentUid, peerUid)
          .orderBy('createdAt', descending: true)
          .startAfter(<Object>[Timestamp.fromDate(beforeDate)])
          .limit(limit)
          .get();
      return snapshot.docs
          .map(_safeParseMessage)
          .whereType<ChatMessageRecord>()
          .toList(growable: false);
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> sendMessage({
    required String currentUid,
    required String peerUid,
    required String text,
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
  }) async {
    final trimmed = text.trim();
    final cleanImageUrl = imageUrl?.trim();
    final hasImage = cleanImageUrl != null && cleanImageUrl.isNotEmpty;
    if (!hasImage && trimmed.isEmpty) {
      throw const ChatOperationException('Boş mesaj gönderilemez.');
    }
    if (trimmed.length > ChatFormatting.maxMessageLength) {
      throw const ChatOperationException(
        'Mesaj en fazla 4000 karakter olabilir.',
      );
    }
    if (hasImage && !CloudinaryConfig.isValidCloudinaryUrl(cleanImageUrl)) {
      throw const ChatOperationException('Geçersiz fotoğraf bağlantısı.');
    }
    await verifyCanMessage(currentUid: currentUid, peerUid: peerUid);

    try {
      final threadRef = _threadDoc(currentUid, peerUid);
      final messageRef = _messagesCol(currentUid, peerUid).doc();
      final preview = trimmed.isNotEmpty
          ? ChatFormatting.previewText(trimmed)
          : '📷 Fotoğraf';

      final messagePayload = <String, Object?>{
        'senderUid': currentUid,
        'text': trimmed,
        'createdAt': FieldValue.serverTimestamp(),
        'pinned': false,
      };
      if (hasImage) {
        final effectiveImageExpiry = (imageExpiresAt ??
                DateTime.now().toUtc().add(PhotoQuotaLimits.chatPhotoLifetime))
            .toUtc();
        messagePayload['imageUrl'] = cleanImageUrl;
        messagePayload['imageExpiresAt'] = Timestamp.fromDate(
          effectiveImageExpiry,
        );
      }
      if (retentionSeconds > 0) {
        messagePayload['expiresAt'] = Timestamp.fromDate(
          DateTime.now().toUtc().add(Duration(seconds: retentionSeconds + 2)),
        );
      }

      final batch = _firestore.batch();
      batch.set(messageRef, messagePayload);
      batch.update(threadRef, <String, Object?>{
        'lastMessageText': preview,
        'lastMessageSenderUid': currentUid,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'lastReadAt.$currentUid': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      unawaited(
        _dispatchDirectMessagePush(
          senderUid: currentUid,
          peerUid: peerUid,
          preview: preview,
        ),
      );
    } on ChatOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  Future<void> _dispatchDirectMessagePush({
    required String senderUid,
    required String peerUid,
    required String preview,
  }) async {
    if (!PushDispatchService.isEnabled) return;
    try {
      final profiles = await _loadProfiles(<String>{senderUid});
      final sender = profiles[senderUid];
      final senderTitle = PushDispatchService.formatProfileTitle(
        sender?.displayName,
        sender?.username,
        fallback: 'Yeni Mesaj',
      );
      await PushDispatchService.dispatch(
        recipientUid: peerUid,
        type: 'dm',
        title: senderTitle,
        body: preview,
        additionalData: <String, dynamic>{
          'type': 'dm',
          'peerUid': senderUid,
          'peerName': senderTitle,
        },
      );
    } catch (_) {
      // Push dispatch is best-effort and must never fail message sending.
    }
  }

  @override
  Future<void> editMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const ChatOperationException('Mesaj boş olamaz.');
    }
    if (trimmed.length > ChatFormatting.maxMessageLength) {
      throw const ChatOperationException(
        'Mesaj en fazla 4000 karakter olabilir.',
      );
    }
    try {
      await _messagesCol(currentUid, peerUid).doc(messageId).update(
        <String, Object?>{
          'text': trimmed,
          'editedAt': FieldValue.serverTimestamp(),
        },
      );
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> deleteMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
  }) async {
    try {
      final expiresAt = DateTime.now().toUtc().add(
        ChatFormatting.deletedMessageLifetime,
      );
      await _messagesCol(currentUid, peerUid).doc(messageId).update(
        <String, Object?>{
          'text': ChatFormatting.deletedMessageText,
          'isDeleted': true,
          'deletedAt': FieldValue.serverTimestamp(),
          'expiresAt': Timestamp.fromDate(expiresAt),
          'imageUrl': null,
          'imageExpiresAt': null,
          'pinned': false,
        },
      );
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> hideThread({
    required String currentUid,
    required String peerUid,
  }) async {
    try {
      await _threadDoc(currentUid, peerUid).update(<String, Object?>{
        'hiddenAt.$currentUid': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      if (error.code == 'not-found') {
        return;
      }
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> markThreadRead({
    required String currentUid,
    required String peerUid,
  }) async {
    try {
      await _threadDoc(currentUid, peerUid).update(<String, Object?>{
        'lastReadAt.$currentUid': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      // Read receipts are best-effort and must not disrupt messaging.
    }
  }

  @override
  Future<void> updateThreadSettings({
    required String currentUid,
    required String peerUid,
    required int slowmodeSeconds,
    required int retentionSeconds,
  }) async {
    try {
      await _threadDoc(currentUid, peerUid).update(<String, Object?>{
        'slowmodeSeconds': MessageSlowmodeOption.fromSeconds(
          slowmodeSeconds,
        ).seconds,
        'retentionSeconds': MessageRetentionOption.fromSeconds(
          retentionSeconds,
        ).seconds,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> togglePinMessage({
    required String currentUid,
    required String peerUid,
    ChatMessageRecord? message,
  }) async {
    try {
      final threadRef = _threadDoc(currentUid, peerUid);
      final batch = _firestore.batch();
      if (message == null) {
        batch.update(threadRef, <String, Object?>{
          'pinnedMessageId': null,
          'pinnedMessageText': null,
          'pinnedByUid': null,
          'pinnedAt': null,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        final rawPinText = message.text.trim().isNotEmpty
            ? message.text
            : (message.hasImage ? '📷 Fotoğraf' : '');
        batch.update(threadRef, <String, Object?>{
          'pinnedMessageId': message.id,
          'pinnedMessageText': ChatFormatting.previewText(
            rawPinText,
            maxLength: ChatFormatting.maxPinnedPreviewLength,
          ),
          'pinnedByUid': currentUid,
          'pinnedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        batch.update(
          _messagesCol(currentUid, peerUid).doc(message.id),
          <String, Object?>{'pinned': true},
        );
      }
      await batch.commit();
    } on FirebaseException catch (error) {
      throw ChatOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<int> purgeExpiredMessages({
    required String currentUid,
    required String peerUid,
  }) async {
    try {
      final snap = await _messagesCol(currentUid, peerUid)
          .where('expiresAt', isLessThanOrEqualTo: Timestamp.now())
          .limit(20)
          .get();
      if (snap.docs.isEmpty) return 0;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      return snap.docs.length;
    } on FirebaseException {
      // Best-effort lazy cleanup must not block messaging.
      return 0;
    }
  }

  @override
  Stream<ChatTypingRecord?> watchTyping({
    required String currentUid,
    required String peerUid,
  }) {
    return _typingDoc(currentUid, peerUid, peerUid).snapshots().map((snap) {
      try {
        return ChatTypingRecord.fromSnapshot(snap);
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Future<void> setTyping({
    required String currentUid,
    required String peerUid,
    required bool isTyping,
  }) async {
    try {
      await _typingDoc(currentUid, peerUid, currentUid).set(<String, Object?>{
        'isTyping': isTyping,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      // Typing indicator is best-effort and must never block chat input.
    }
  }

  Future<Map<String, ProfileRecord>> _loadProfiles(Set<String> uids) async {
    if (uids.isEmpty) return const <String, ProfileRecord>{};
    final entries = await Future.wait<MapEntry<String, ProfileRecord>?>(
      uids.map((uid) async {
        final profile = await _profileCache.getOrLoad(uid, () async {
          try {
            final snap = await _firestore
                .doc(FirestorePaths.publicProfile(uid))
                .get();
            return ProfileRecord.fromSnapshot(snap);
          } catch (_) {
            return null;
          }
        });
        return profile == null ? null : MapEntry(uid, profile);
      }),
    );
    final result = <String, ProfileRecord>{};
    for (final entry in entries) {
      if (entry != null) result[entry.key] = entry.value;
    }
    return result;
  }

  ChatThreadRecord? _safeParseThread(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ChatThreadRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ChatMessageRecord? _safeParseMessage(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ChatMessageRecord.fromSnapshot(snapshot);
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
        'Mesajlaşma izni yok. Yalnızca engellenmemiş arkadaşlarınızla mesajlaşabilirsiniz.',
      'failed-precondition' =>
        'Sunucu dizini veya işlem ön koşulu henüz hazır değil.',
      'not-found' => 'Sohbet veya mesaj bulunamadı.',
      'unavailable' ||
      'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
      _ => 'Mesaj işlemi tamamlanamadı. Lütfen tekrar deneyin.',
    };
    return '$base (Kod: ${error.code})';
  }
}
