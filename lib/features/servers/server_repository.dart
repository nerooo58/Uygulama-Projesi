import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';

import '../../core/firestore/firestore_paths.dart';
import '../../core/media/cloudinary_config.dart';
import '../../core/media/photo_quota_repository.dart';
import '../../core/notifications/push_notification_service.dart';
import '../chat/chat_model.dart';
import '../friends/friends_repository.dart';
import '../profile/profile_model.dart';
import '../salons/salon_repository.dart';
import 'server_model.dart';

class ServerRepository implements ServerDataSource {
  ServerRepository({
    FirebaseFirestore? firestore,
    FriendsProfileCache? profileCache,
  }) : _firestoreOverride = firestore,
       _profileCache =
           profileCache ??
           (firestore == null ? _sharedProfileCache : FriendsProfileCache());

  static final FriendsProfileCache _sharedProfileCache = FriendsProfileCache();
  static void clearSharedCache() => _sharedProfileCache.clear();

  static const String _inviteAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  final FirebaseFirestore? _firestoreOverride;
  final FriendsProfileCache _profileCache;
  final Random _random = Random.secure();

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _serverDoc(String serverId) =>
      _firestore.doc(FirestorePaths.server(serverId));

  CollectionReference<Map<String, dynamic>> _membersCol(String serverId) =>
      _serverDoc(serverId).collection('members');

  CollectionReference<Map<String, dynamic>> _rolesCol(String serverId) =>
      _serverDoc(serverId).collection('roles');

  CollectionReference<Map<String, dynamic>> _channelsCol(String serverId) =>
      _serverDoc(serverId).collection('channels');

  CollectionReference<Map<String, dynamic>> _channelMessagesCol(
    String serverId,
    String channelId,
  ) => _channelsCol(serverId).doc(channelId).collection('messages');

  CollectionReference<Map<String, dynamic>> _invitesCol(String serverId) =>
      _serverDoc(serverId).collection('invites');

  DocumentReference<Map<String, dynamic>> _quotaDoc(String uid) =>
      _firestore.doc(FirestorePaths.userServerQuota(uid));

  @override
  void clearCache() {
    _profileCache.clear();
  }

  @override
  Stream<List<ServerRecord>> watchUserServers(String uid) {
    if (uid.isEmpty) {
      return Stream<List<ServerRecord>>.value(const <ServerRecord>[]);
    }
    return _firestore
        .collectionGroup('members')
        .where('uid', isEqualTo: uid)
        .snapshots()
        .asyncMap((snapshot) async {
          final serverIds = <String>[];
          for (final doc in snapshot.docs) {
            final parentCol = doc.reference.parent;
            final parentDoc = parentCol.parent;
            if (parentDoc != null &&
                parentDoc.parent.id == FirestorePaths.servers) {
              if (!serverIds.contains(parentDoc.id)) {
                serverIds.add(parentDoc.id);
              }
            }
          }
          if (serverIds.isEmpty) {
            return const <ServerRecord>[];
          }
          final loaded = await Future.wait<ServerRecord?>(
            serverIds.map((serverId) async {
              try {
                final snap = await _serverDoc(serverId).get();
                return _safeParseServer(snap);
              } on FirebaseException catch (error) {
                if (error.code == 'not-found' ||
                    error.code == 'permission-denied') {
                  return null;
                }
                throw ServerOperationException(
                  _friendlyError(error),
                  code: error.code,
                );
              }
            }),
          );
          final servers = loaded.whereType<ServerRecord>().toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );
          return servers;
        })
        .handleError((Object error, StackTrace stackTrace) {
          if (error is ServerOperationException) {
            Error.throwWithStackTrace(error, stackTrace);
          }
          if (error is FirebaseException) {
            if (error.code == 'failed-precondition') {
              Error.throwWithStackTrace(
                const ServerOperationException(
                  'Sunucular yüklenemedi: members.uid koleksiyon grubu dizini Firestore üzerinde tanımlı veya hazır değil.',
                  code: 'failed-precondition',
                ),
                stackTrace,
              );
            }
            Error.throwWithStackTrace(
              ServerOperationException(_friendlyError(error), code: error.code),
              stackTrace,
            );
          }
          Error.throwWithStackTrace(
            ServerOperationException(
              'Sunucular yüklenemedi.',
              code: error.runtimeType.toString(),
            ),
            stackTrace,
          );
        });
  }

  @override
  Stream<ServerRecord?> watchServer(String serverId) =>
      _serverDoc(serverId).snapshots().map(_safeParseServer);

  @override
  Stream<List<ServerRoleRecord>> watchRoles(String serverId) =>
      _rolesCol(serverId).snapshots().map((snapshot) {
        final roles = snapshot.docs
            .map(_safeParseRole)
            .whereType<ServerRoleRecord>()
            .toList()
          ..sort((a, b) {
            final prioCmp = b.priority.compareTo(a.priority);
            if (prioCmp != 0) return prioCmp;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
        return roles;
      });

  @override
  Stream<List<ServerMemberRecord>> watchMembers(String serverId) =>
      _membersCol(serverId).snapshots().asyncMap((snapshot) async {
        final members = snapshot.docs
            .map(_safeParseMember)
            .whereType<ServerMemberRecord>()
            .toList(growable: false);
        if (members.isEmpty) return const <ServerMemberRecord>[];
        final uids = members.map((m) => m.uid).toSet();
        final profiles = await _loadProfiles(uids);
        return members
            .map((m) => m.copyWith(profile: profiles[m.uid] ?? _fallbackProfile(m.uid)))
            .toList(growable: false);
      });

  @override
  Stream<List<ServerChannelRecord>> watchChannels(String serverId) =>
      _channelsCol(serverId).snapshots().map((snapshot) {
        final channels = snapshot.docs
            .map(_safeParseChannel)
            .whereType<ServerChannelRecord>()
            .toList()
          ..sort((a, b) {
            final typeCmp = a.type.index.compareTo(b.type.index);
            if (typeCmp != 0) return typeCmp;
            final orderCmp = a.order.compareTo(b.order);
            if (orderCmp != 0) return orderCmp;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
        return channels;
      });

  @override
  Stream<List<ServerChannelMessageRecord>> watchChannelMessages({
    required String serverId,
    required String channelId,
    int limit = ServerLimits.liveMessageLimit,
  }) => _channelMessagesCol(serverId, channelId)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map(_safeParseMessage)
            .whereType<ServerChannelMessageRecord>()
            .toList(growable: false),
      );

  @override
  Stream<List<ServerInviteRecord>> watchInvites(String serverId) =>
      _invitesCol(serverId)
          .orderBy('createdAt', descending: true)
          .limit(20)
          .snapshots()
          .map(
            (snapshot) => snapshot.docs
                .map(_safeParseInvite)
                .whereType<ServerInviteRecord>()
                .toList(growable: false),
          );

  @override
  Future<List<String>> getCreatedServerIds(String uid) async {
    try {
      final snap = await _quotaDoc(uid).get();
      final data = snap.data();
      if (!snap.exists || data == null) return const <String>[];
      final raw = data['createdServerIds'];
      if (raw is! List) return const <String>[];
      return raw.whereType<String>().toSet().toList(growable: false);
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<ServerRecord> createServer({
    required String ownerUid,
    required String name,
    required String iconKey,
    required String colorKey,
    String? description,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.length < ServerLimits.minServerNameLength ||
        trimmedName.length > ServerLimits.maxServerNameLength) {
      throw const ServerOperationException(
        'Sunucu adı 2 ile 40 karakter arasında olmalıdır.',
      );
    }
    final cleanDesc = description?.trim() ?? '';
    if (cleanDesc.length > ServerLimits.maxDescriptionLength) {
      throw const ServerOperationException(
        'Açıklama en fazla 200 karakter olabilir.',
      );
    }
    final existingIds = await getCreatedServerIds(ownerUid);
    if (existingIds.length >= ServerLimits.maxCreatedServers) {
      throw const ServerOperationException(
        'En fazla 3 sunucu oluşturabilirsiniz.',
        code: 'server-quota-exceeded',
      );
    }

    try {
      final serverRef = _firestore.collection(FirestorePaths.servers).doc();
      final ownerMemberRef = _membersCol(serverRef.id).doc(ownerUid);
      final quotaRef = _quotaDoc(ownerUid);
      final updatedIds = <String>[...existingIds, serverRef.id];

      final initBatch = _firestore.batch();
      initBatch.set(serverRef, <String, Object?>{
        'ownerUid': ownerUid,
        'name': trimmedName,
        if (cleanDesc.isNotEmpty) 'description': cleanDesc,
        'iconKey': ServerIconCatalog.resolve(iconKey).key,
        'colorKey': ServerColorCatalog.resolve(colorKey).key,
        'memberCount': 1,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      initBatch.set(ownerMemberRef, <String, Object?>{
        'uid': ownerUid,
        'roleId': ServerLimits.ownerRoleId,
        'joinedAt': FieldValue.serverTimestamp(),
      });
      initBatch.set(quotaRef, <String, Object?>{
        'uid': ownerUid,
        'createdServerIds': updatedIds,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await initBatch.commit();

      // Default member role + #genel channel run right after server doc exists
      // so Firestore rules can validate isServerOwner().
      final defaultsBatch = _firestore.batch();
      defaultsBatch.set(_rolesCol(serverRef.id).doc(ServerLimits.defaultMemberRoleId), <String, Object?>{
        'name': 'Üye',
        'colorKey': 'cyan',
        'priority': 1,
        'permissions': ServerPermission.defaultMemberPermissions,
        'createdByUid': ownerUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      defaultsBatch.set(_channelsCol(serverRef.id).doc(ServerLimits.defaultChannelId), <String, Object?>{
        'name': 'genel',
        'topic': 'Genel sohbet alanı',
        'type': ServerChannelType.text.firestoreValue,
        'order': 0,
        'accessMode': ChannelAccessMode.everyone.firestoreValue,
        'allowedRoleIds': const <String>[],
        'slowmodeSeconds': 0,
        'retentionSeconds': 0,
        'createdByUid': ownerUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await defaultsBatch.commit();

      final created = await serverRef.get();
      final parsed = _safeParseServer(created);
      if (parsed != null) return parsed;
      return ServerRecord(
        id: serverRef.id,
        ownerUid: ownerUid,
        name: trimmedName,
        description: cleanDesc.isEmpty ? null : cleanDesc,
        iconKey: ServerIconCatalog.resolve(iconKey).key,
        colorKey: ServerColorCatalog.resolve(colorKey).key,
        memberCount: 1,
      );
    } on ServerOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateServer({
    required String serverId,
    required String name,
    required String iconKey,
    required String colorKey,
    String? description,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.length < ServerLimits.minServerNameLength ||
        trimmedName.length > ServerLimits.maxServerNameLength) {
      throw const ServerOperationException(
        'Sunucu adı 2 ile 40 karakter arasında olmalıdır.',
      );
    }
    final cleanDesc = description?.trim() ?? '';
    try {
      await _serverDoc(serverId).update(<String, Object?>{
        'name': trimmedName,
        'description': cleanDesc,
        'iconKey': ServerIconCatalog.resolve(iconKey).key,
        'colorKey': ServerColorCatalog.resolve(colorKey).key,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> createChannel({
    required String serverId,
    required String createdByUid,
    required String name,
    required ServerChannelType type,
    required int order,
    String topic = '',
    ChannelAccessMode accessMode = ChannelAccessMode.everyone,
    List<String> allowedRoleIds = const <String>[],
    int slowmodeSeconds = 0,
    int retentionSeconds = 0,
  }) async {
    final cleanName = type == ServerChannelType.text
        ? normalizeChannelName(name)
        : name.trim();
    if (cleanName.length < ServerLimits.minChannelNameLength ||
        cleanName.length > ServerLimits.maxChannelNameLength) {
      throw const ServerOperationException(
        'Kanal adı 2 ile 24 karakter arasında olmalıdır.',
      );
    }
    final existing = await _channelsCol(serverId).get();
    if (existing.docs.length >= ServerLimits.maxChannelsPerServer) {
      throw const ServerOperationException(
        'Bir sunucuda en fazla 10 kanal bulunabilir.',
        code: 'channel-limit-exceeded',
      );
    }
    try {
      await _channelsCol(serverId).doc().set(<String, Object?>{
        'name': cleanName,
        'topic': topic.trim().length > ServerLimits.maxTopicLength
            ? topic.trim().substring(0, ServerLimits.maxTopicLength)
            : topic.trim(),
        'type': type.firestoreValue,
        'order': order.clamp(0, 100),
        'accessMode': accessMode.firestoreValue,
        'allowedRoleIds': allowedRoleIds.take(50).toList(growable: false),
        'slowmodeSeconds': MessageSlowmodeOption.fromSeconds(slowmodeSeconds).seconds,
        'retentionSeconds': MessageRetentionOption.fromSeconds(retentionSeconds).seconds,
        'createdByUid': createdByUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateChannel({
    required String serverId,
    required ServerChannelRecord channel,
    required String name,
    required String topic,
    required ServerChannelType type,
    required int order,
    required ChannelAccessMode accessMode,
    required List<String> allowedRoleIds,
    required int slowmodeSeconds,
    required int retentionSeconds,
  }) async {
    final cleanName = type == ServerChannelType.text
        ? normalizeChannelName(name)
        : name.trim();
    if (cleanName.length < ServerLimits.minChannelNameLength ||
        cleanName.length > ServerLimits.maxChannelNameLength) {
      throw const ServerOperationException(
        'Kanal adı 2 ile 24 karakter arasında olmalıdır.',
      );
    }
    try {
      await _channelsCol(serverId).doc(channel.id).update(<String, Object?>{
        'name': cleanName,
        'topic': topic.trim().length > ServerLimits.maxTopicLength
            ? topic.trim().substring(0, ServerLimits.maxTopicLength)
            : topic.trim(),
        'type': type.firestoreValue,
        'order': order.clamp(0, 100),
        'accessMode': accessMode.firestoreValue,
        'allowedRoleIds': allowedRoleIds.take(50).toList(growable: false),
        'slowmodeSeconds': MessageSlowmodeOption.fromSeconds(slowmodeSeconds).seconds,
        'retentionSeconds': MessageRetentionOption.fromSeconds(retentionSeconds).seconds,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> reorderChannels({
    required String serverId,
    required ServerChannelRecord first,
    required ServerChannelRecord second,
  }) async {
    final firstOrder = second.order == first.order ? first.order + 1 : second.order;
    final secondOrder = first.order;
    try {
      final batch = _firestore.batch();
      batch.update(_channelsCol(serverId).doc(first.id), <String, Object?>{
        'order': firstOrder.clamp(0, 100),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.update(_channelsCol(serverId).doc(second.id), <String, Object?>{
        'order': secondOrder.clamp(0, 100),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> deleteChannel({
    required String serverId,
    required String channelId,
  }) async {
    try {
      await _channelsCol(serverId).doc(channelId).delete();
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> sendChannelMessage({
    required String serverId,
    required String channelId,
    required String senderUid,
    required String text,
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
  }) async {
    final trimmed = text.trim();
    final cleanImageUrl = imageUrl?.trim();
    final hasImage = cleanImageUrl != null && cleanImageUrl.isNotEmpty;
    if (!hasImage && trimmed.isEmpty) {
      throw const ServerOperationException('Boş mesaj gönderilemez.');
    }
    if (trimmed.length > ChatFormatting.maxMessageLength) {
      throw const ServerOperationException(
        'Mesaj en fazla 4000 karakter olabilir.',
      );
    }
    if (hasImage && !CloudinaryConfig.isValidCloudinaryUrl(cleanImageUrl)) {
      throw const ServerOperationException('Geçersiz fotoğraf bağlantısı.');
    }
    try {
      final payload = <String, Object?>{
        'senderUid': senderUid,
        'text': trimmed,
        'createdAt': FieldValue.serverTimestamp(),
        'pinned': false,
      };
      if (hasImage) {
        final effectiveImageExpiry = (imageExpiresAt ??
                DateTime.now().toUtc().add(PhotoQuotaLimits.chatPhotoLifetime))
            .toUtc();
        payload['imageUrl'] = cleanImageUrl;
        payload['imageExpiresAt'] = Timestamp.fromDate(effectiveImageExpiry);
      }
      if (retentionSeconds > 0) {
        payload['expiresAt'] = Timestamp.fromDate(
          DateTime.now().toUtc().add(Duration(seconds: retentionSeconds + 2)),
        );
      }
      await _channelMessagesCol(serverId, channelId).doc().set(payload);
      final preview = trimmed.isNotEmpty
          ? ChatFormatting.previewText(trimmed)
          : '📷 Fotoğraf';
      unawaited(
        _dispatchChannelPush(
          serverId: serverId,
          channelId: channelId,
          senderUid: senderUid,
          preview: preview,
        ),
      );
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  Future<void> _dispatchChannelPush({
    required String serverId,
    required String channelId,
    required String senderUid,
    required String preview,
  }) async {
    if (!PushDispatchService.isEnabled) return;
    try {
      final serverSnapFuture = _serverDoc(serverId).get();
      final channelSnapFuture = _channelsCol(serverId).doc(channelId).get();
      final membersSnapFuture = _membersCol(serverId).get();
      final profilesFuture = _loadProfiles(<String>{senderUid});

      final serverSnap = await serverSnapFuture;
      final channelSnap = await channelSnapFuture;
      final membersSnap = await membersSnapFuture;
      final profiles = await profilesFuture;

      final recipientUids = <String>[];
      for (final doc in membersSnap.docs) {
        final rawUid = doc.data()['uid'];
        final memberUid = (rawUid is String && rawUid.trim().isNotEmpty)
            ? rawUid.trim()
            : doc.id.trim();
        if (memberUid.isNotEmpty && memberUid != senderUid) {
          recipientUids.add(memberUid);
        }
      }
      if (recipientUids.isEmpty) return;

      final rawServerName = serverSnap.data()?['name'];
      final serverName = (rawServerName is String && rawServerName.trim().isNotEmpty)
          ? rawServerName.trim()
          : 'Sunucu';
      final rawChannelName = channelSnap.data()?['name'];
      final channelName =
          (rawChannelName is String && rawChannelName.trim().isNotEmpty)
              ? rawChannelName.trim()
              : 'kanal';
      final sender = profiles[senderUid];
      final senderName = PushDispatchService.formatProfileTitle(
        sender?.displayName,
        sender?.username,
        fallback: 'Üye',
      );

      await PushDispatchService.dispatch(
        recipientUids: recipientUids,
        type: 'server_message',
        title: '$serverName • #$channelName',
        body: '$senderName: $preview',
        additionalData: <String, dynamic>{
          'type': 'server_message',
          'serverId': serverId,
          'channelId': channelId,
          'serverName': serverName,
          'channelName': channelName,
        },
      );
    } catch (_) {
      // Push dispatch is best-effort and must never fail message sending.
    }
  }

  @override
  Future<void> editChannelMessage({
    required String serverId,
    required String channelId,
    required String messageId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const ServerOperationException('Mesaj boş olamaz.');
    }
    if (trimmed.length > ChatFormatting.maxMessageLength) {
      throw const ServerOperationException(
        'Mesaj en fazla 4000 karakter olabilir.',
      );
    }
    try {
      await _channelMessagesCol(serverId, channelId).doc(messageId).update(
        <String, Object?>{
          'text': trimmed,
          'editedAt': FieldValue.serverTimestamp(),
        },
      );
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> deleteChannelMessage({
    required String serverId,
    required String channelId,
    required String messageId,
  }) async {
    try {
      final expiresAt = DateTime.now().toUtc().add(
        ChatFormatting.deletedMessageLifetime,
      );
      await _channelMessagesCol(serverId, channelId).doc(messageId).update(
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
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> togglePinChannelMessage({
    required String serverId,
    required String channelId,
    required String actorUid,
    ServerChannelMessageRecord? message,
  }) async {
    try {
      final channelRef = _channelsCol(serverId).doc(channelId);
      final batch = _firestore.batch();
      if (message == null) {
        batch.update(channelRef, <String, Object?>{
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
        batch.update(channelRef, <String, Object?>{
          'pinnedMessageId': message.id,
          'pinnedMessageText': ChatFormatting.previewText(
            rawPinText,
            maxLength: ChatFormatting.maxPinnedPreviewLength,
          ),
          'pinnedByUid': actorUid,
          'pinnedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        batch.update(
          _channelMessagesCol(serverId, channelId).doc(message.id),
          <String, Object?>{'pinned': true},
        );
      }
      await batch.commit();
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<int> purgeExpiredChannelMessages({
    required String serverId,
    required String channelId,
  }) async {
    try {
      final snap = await _channelMessagesCol(serverId, channelId)
          .where('expiresAt', isLessThanOrEqualTo: Timestamp.now())
          .limit(ServerLimits.cleanupBatchLimit)
          .get();
      if (snap.docs.isEmpty) return 0;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      return snap.docs.length;
    } on FirebaseException {
      // Lazy cleanup is best-effort and must never disrupt reading.
      return 0;
    }
  }

  @override
  Future<ServerRoleRecord> createRole({
    required String serverId,
    required String createdByUid,
    required String name,
    required String colorKey,
    required int priority,
    required List<String> permissions,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > ServerLimits.maxRoleNameLength) {
      throw const ServerOperationException(
        'Ünvan adı 1 ile 32 karakter arasında olmalıdır.',
      );
    }
    final normalizedPerms = <String>{
      ...ServerPermission.defaultMemberPermissions,
      ...permissions,
    }.take(9).toList(growable: false);

    try {
      final ref = _rolesCol(serverId).doc();
      await ref.set(<String, Object?>{
        'name': trimmed,
        'colorKey': ServerColorCatalog.resolve(colorKey).key,
        'priority': priority.clamp(0, 999),
        'permissions': normalizedPerms,
        'createdByUid': createdByUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return ServerRoleRecord(
        id: ref.id,
        name: trimmed,
        colorKey: ServerColorCatalog.resolve(colorKey).key,
        priority: priority.clamp(0, 999),
        permissions: normalizedPerms,
        createdByUid: createdByUid,
      );
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> updateRole({
    required String serverId,
    required ServerRoleRecord role,
    required String name,
    required String colorKey,
    required int priority,
    required List<String> permissions,
  }) async {
    if (role.id == ServerLimits.ownerRoleId) {
      throw const ServerOperationException('Sahip ünvanı değiştirilemez.');
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > ServerLimits.maxRoleNameLength) {
      throw const ServerOperationException(
        'Ünvan adı 1 ile 32 karakter arasında olmalıdır.',
      );
    }
    final normalizedPerms = <String>{
      ...ServerPermission.defaultMemberPermissions,
      ...permissions,
    }.take(9).toList(growable: false);
    try {
      await _rolesCol(serverId).doc(role.id).update(<String, Object?>{
        'name': trimmed,
        'colorKey': ServerColorCatalog.resolve(colorKey).key,
        'priority': priority.clamp(0, 999),
        'permissions': normalizedPerms,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> deleteRole({
    required String serverId,
    required String roleId,
  }) async {
    if (roleId == ServerLimits.ownerRoleId ||
        roleId == ServerLimits.defaultMemberRoleId) {
      throw const ServerOperationException('Varsayılan ünvan silinemez.');
    }
    try {
      await _rolesCol(serverId).doc(roleId).delete();
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> assignMemberRole({
    required String serverId,
    required String memberUid,
    required String roleId,
  }) async {
    if (roleId == ServerLimits.ownerRoleId) {
      throw const ServerOperationException(
        'Sahip ünvanı doğrudan atanamaz.',
      );
    }
    try {
      await _membersCol(serverId).doc(memberUid).update(<String, Object?>{
        'roleId': roleId,
      });
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> kickMember({
    required String serverId,
    required String memberUid,
    required int currentMemberCount,
  }) async {
    try {
      final batch = _firestore.batch();
      batch.delete(_membersCol(serverId).doc(memberUid));
      batch.update(_serverDoc(serverId), <String, Object?>{
        'memberCount': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<ServerInviteRecord> createInvite({
    required ServerRecord server,
    required String createdByUid,
    String roleId = ServerLimits.defaultMemberRoleId,
  }) async {
    final code = _generateInviteCode();
    final codeHash = sha256.convert(utf8.encode(code)).toString();
    final expiresAt = DateTime.now().toUtc().add(ServerLimits.inviteLifetime);
    final inviteRef = _invitesCol(server.id).doc();
    final publicInviteRef = _firestore.doc(
      FirestorePaths.publicServerInvite(code),
    );
    try {
      final batch = _firestore.batch();
      batch.set(inviteRef, <String, Object?>{
        'codeHash': codeHash,
        'code': code,
        'createdByUid': createdByUid,
        'roleId': roleId,
        'expiresAt': Timestamp.fromDate(expiresAt),
        'maxUses': 100,
        'uses': 0,
        'revoked': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      batch.set(publicInviteRef, <String, Object?>{
        'code': code,
        'serverId': server.id,
        'inviteId': inviteRef.id,
        'serverName': server.name,
        'iconKey': server.iconKey,
        'colorKey': server.colorKey,
        'memberCount': server.memberCount,
        'roleId': roleId,
        'createdByUid': createdByUid,
        'expiresAt': Timestamp.fromDate(expiresAt),
        'revoked': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      return ServerInviteRecord(
        id: inviteRef.id,
        code: code,
        codeHash: codeHash,
        createdByUid: createdByUid,
        roleId: roleId,
        expiresAt: expiresAt,
      );
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> revokeInvite({
    required String serverId,
    required ServerInviteRecord invite,
  }) async {
    try {
      final batch = _firestore.batch();
      batch.update(_invitesCol(serverId).doc(invite.id), <String, Object?>{
        'revoked': true,
      });
      if (invite.code.isNotEmpty) {
        batch.update(
          _firestore.doc(FirestorePaths.publicServerInvite(invite.code)),
          <String, Object?>{'revoked': true},
        );
      }
      await batch.commit();
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<PublicServerInvitePreview> previewInvite(String rawInput) async {
    final code = parseInviteCode(rawInput);
    if (code == null) {
      throw const ServerOperationException(
        'Geçersiz davet kodu veya bağlantısı.',
        code: 'invalid-invite',
      );
    }
    try {
      final snap = await _firestore
          .doc(FirestorePaths.publicServerInvite(code))
          .get();
      final preview = PublicServerInvitePreview.fromSnapshot(snap);
      if (preview == null) {
        throw const ServerOperationException(
          'Davet bulunamadı veya iptal edildi.',
          code: 'invite-not-found',
        );
      }
      if (preview.revoked) {
        throw const ServerOperationException(
          'Bu davet bağlantısı iptal edilmiş.',
          code: 'invite-revoked',
        );
      }
      if (preview.isExpiredAt(DateTime.now())) {
        throw const ServerOperationException(
          'Bu 24 saatlik davet bağlantısının süresi dolmuş.',
          code: 'invite-expired',
        );
      }
      return preview;
    } on ServerOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<ServerRecord> joinByInvite({
    required String uid,
    required PublicServerInvitePreview preview,
  }) async {
    try {
      final memberRef = _membersCol(preview.serverId).doc(uid);
      final existingMember = await memberRef.get();
      if (!existingMember.exists) {
        final batch = _firestore.batch();
        batch.set(memberRef, <String, Object?>{
          'uid': uid,
          'roleId': preview.roleId,
          'inviteCode': preview.code,
          'joinedAt': FieldValue.serverTimestamp(),
        });
        batch.update(_serverDoc(preview.serverId), <String, Object?>{
          'memberCount': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await batch.commit();
      }
      final serverSnap = await _serverDoc(preview.serverId).get();
      final server = _safeParseServer(serverSnap);
      if (server != null) return server;
      return ServerRecord(
        id: preview.serverId,
        ownerUid: '',
        name: preview.serverName,
        iconKey: preview.iconKey,
        colorKey: preview.colorKey,
        memberCount: preview.memberCount + 1,
      );
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<bool> leaveServer({
    required ServerRecord server,
    required String currentUid,
    required List<ServerMemberRecord> members,
    required List<ServerRoleRecord> roles,
  }) async {
    final isOwner = server.ownerUid == currentUid;
    try {
      if (!isOwner) {
        final batch = _firestore.batch();
        batch.delete(_membersCol(server.id).doc(currentUid));
        batch.update(_serverDoc(server.id), <String, Object?>{
          'memberCount': FieldValue.increment(-1),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await batch.commit();
        return false;
      }

      final nextOwner = resolveNextOwner(
        members: members,
        roles: roles,
        currentOwnerUid: currentUid,
      );

      final quotaSnap = await _quotaDoc(currentUid).get();
      final quotaData = quotaSnap.data();
      final updatedCreatedIds = quotaData != null && quotaData['createdServerIds'] is List
          ? (quotaData['createdServerIds'] as List)
              .whereType<String>()
              .where((id) => id != server.id)
              .toList(growable: false)
          : null;

      if (nextOwner == null) {
        // Last member leaving: delete server doc and release quota slot.
        final batch = _firestore.batch();
        batch.delete(_membersCol(server.id).doc(currentUid));
        batch.delete(_serverDoc(server.id));
        if (updatedCreatedIds != null) {
          batch.update(_quotaDoc(currentUid), <String, Object?>{
            'uid': currentUid,
            'createdServerIds': updatedCreatedIds,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        await batch.commit();
        return true;
      }

      // Atomic ownership transfer + owner departure.
      final batch = _firestore.batch();
      batch.update(_membersCol(server.id).doc(nextOwner.uid), <String, Object?>{
        'roleId': ServerLimits.ownerRoleId,
      });
      batch.delete(_membersCol(server.id).doc(currentUid));
      batch.update(_serverDoc(server.id), <String, Object?>{
        'ownerUid': nextOwner.uid,
        'memberCount': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (updatedCreatedIds != null) {
        batch.update(_quotaDoc(currentUid), <String, Object?>{
          'uid': currentUid,
          'createdServerIds': updatedCreatedIds,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      return false;
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  @override
  Future<void> deleteServer({
    required ServerRecord server,
    required String ownerUid,
  }) async {
    if (server.ownerUid != ownerUid) {
      throw const ServerOperationException(
        'Yalnızca sunucu sahibi sunucuyu silebilir.',
        code: 'permission-denied',
      );
    }
    try {
      final channelsSnap = await _channelsCol(server.id).get();
      for (final channelDoc in channelsSnap.docs) {
        await _deleteCollectionInChunks(
          channelDoc.reference.collection('messages'),
        );
        await _deleteCollectionInChunks(
          channelDoc.reference.collection('voiceSignals'),
        );
        await _deleteCollectionInChunks(
          channelDoc.reference.collection('voiceParticipants'),
        );
        await channelDoc.reference.delete();
      }

      final invitesSnap = await _invitesCol(server.id).get();
      if (invitesSnap.docs.isNotEmpty) {
        final refs = <DocumentReference<Map<String, dynamic>>>[];
        for (final doc in invitesSnap.docs) {
          final rawCode = doc.data()['code'];
          if (rawCode is String && rawCode.trim().isNotEmpty) {
            refs.add(
              _firestore.doc(FirestorePaths.publicServerInvite(rawCode.trim())),
            );
          }
          refs.add(doc.reference);
        }
        await _deleteRefsInChunks(refs);
      }

      await _deleteCollectionInChunks(_rolesCol(server.id));
      final salonsCol = _serverDoc(server.id).collection('salons');
      final salonsSnap = await salonsCol.get();
      final salonIds = salonsSnap.docs.map((doc) => doc.id).toList(growable: false);
      await _deleteRefsInChunks(salonsSnap.docs.map((doc) => doc.reference).toList(growable: false));
      for (final salonId in salonIds) {
        unawaited(FirebaseSalonRepository.bestEffortDeleteRtdbSalon(salonId));
      }

      final membersSnap = await _membersCol(server.id).get();
      final otherMemberRefs = membersSnap.docs
          .where((doc) => doc.id != ownerUid)
          .map((doc) => doc.reference)
          .toList(growable: false);
      await _deleteRefsInChunks(otherMemberRefs);

      final quotaSnap = await _quotaDoc(ownerUid).get();
      final quotaData = quotaSnap.data();
      final updatedCreatedIds =
          quotaSnap.exists &&
              quotaData != null &&
              quotaData['createdServerIds'] is List
          ? (quotaData['createdServerIds'] as List)
                .whereType<String>()
                .where((id) => id != server.id)
                .toList(growable: false)
          : null;

      final finalBatch = _firestore.batch();
      final ownerMemberRef = _membersCol(server.id).doc(ownerUid);
      if (membersSnap.docs.any((doc) => doc.id == ownerUid)) {
        finalBatch.delete(ownerMemberRef);
      }
      finalBatch.delete(_serverDoc(server.id));
      if (updatedCreatedIds != null) {
        finalBatch.update(_quotaDoc(ownerUid), <String, Object?>{
          'uid': ownerUid,
          'createdServerIds': updatedCreatedIds,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await finalBatch.commit();
    } on ServerOperationException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ServerOperationException(_friendlyError(error), code: error.code);
    }
  }

  Future<void> _deleteCollectionInChunks(
    CollectionReference<Map<String, dynamic>> collection,
  ) async {
    while (true) {
      final snap = await collection.limit(350).get();
      if (snap.docs.isEmpty) {
        return;
      }
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snap.docs.length < 350) {
        return;
      }
    }
  }

  Future<void> _deleteRefsInChunks(
    List<DocumentReference<Map<String, dynamic>>> refs,
  ) async {
    const chunkSize = 350;
    for (var i = 0; i < refs.length; i += chunkSize) {
      final end = min(i + chunkSize, refs.length);
      final batch = _firestore.batch();
      for (var j = i; j < end; j++) {
        batch.delete(refs[j]);
      }
      await batch.commit();
    }
  }

  String _generateInviteCode() {
    final buffer = StringBuffer();
    for (var i = 0; i < 8; i++) {
      buffer.write(_inviteAlphabet[_random.nextInt(_inviteAlphabet.length)]);
    }
    return buffer.toString();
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

  ServerRecord? _safeParseServer(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ServerRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ServerRoleRecord? _safeParseRole(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ServerRoleRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ServerMemberRecord? _safeParseMember(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ServerMemberRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ServerChannelRecord? _safeParseChannel(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ServerChannelRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ServerChannelMessageRecord? _safeParseMessage(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ServerChannelMessageRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ServerInviteRecord? _safeParseInvite(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    try {
      return ServerInviteRecord.fromSnapshot(snapshot);
    } catch (_) {
      return null;
    }
  }

  ProfileRecord _fallbackProfile(String uid) =>
      ProfileRecord(uid: uid, displayName: 'Kullanıcı');

  String _friendlyError(FirebaseException error) {
    final base = switch (error.code) {
      'permission-denied' =>
        'Bu sunucu işlemi için yetkiniz bulunmuyor.',
      'failed-precondition' =>
        'Gerekli veritabanı dizini henüz hazır değil.',
      'not-found' => 'Sunucu, kanal veya kayıt bulunamadı.',
      'unavailable' ||
      'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
      _ => 'Sunucu işlemi tamamlanamadı. Lütfen tekrar deneyin.',
    };
    return '$base (Kod: ${error.code})';
  }
}
