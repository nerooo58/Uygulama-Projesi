import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../chat/chat_model.dart';
import '../profile/profile_model.dart';

class ServerOperationException implements Exception {
  const ServerOperationException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final trimmedCode = code?.trim();
    if (trimmedCode == null || trimmedCode.isEmpty) {
      return message;
    }
    if (message.contains('(Kod:')) {
      return message;
    }
    return '$message (Kod: $trimmedCode)';
  }

  @override
  String toString() => diagnosticMessage;
}

abstract final class ServerLimits {
  static const int maxCreatedServers = 3;
  static const int maxChannelsPerServer = 10;
  static const int minServerNameLength = 2;
  static const int maxServerNameLength = 40;
  static const int minChannelNameLength = 2;
  static const int maxChannelNameLength = 24;
  static const int maxTopicLength = 160;
  static const int maxRoleNameLength = 32;
  static const int maxDescriptionLength = 200;
  static const int liveMessageLimit = 30;
  static const int cleanupBatchLimit = 20;
  static const Duration inviteLifetime = Duration(hours: 24);
  static const String defaultMemberRoleId = 'member';
  static const String defaultChannelId = 'genel';
  static const String ownerRoleId = 'owner';
  static const String inviteSchemePrefix = 'enano://invite/';
}

class ServerIconOption {
  const ServerIconOption({
    required this.key,
    required this.label,
    required this.icon,
  });

  final String key;
  final String label;
  final IconData icon;
}

abstract final class ServerIconCatalog {
  static const String defaultKey = 'controller';

  static const List<ServerIconOption> options = <ServerIconOption>[
    ServerIconOption(
      key: 'controller',
      label: 'Oyun',
      icon: Icons.sports_esports_rounded,
    ),
    ServerIconOption(
      key: 'rocket',
      label: 'Roket',
      icon: Icons.rocket_launch_rounded,
    ),
    ServerIconOption(
      key: 'sword',
      label: 'Kılıç',
      icon: Icons.bolt_rounded,
    ),
    ServerIconOption(
      key: 'crown',
      label: 'Taç',
      icon: Icons.workspace_premium_rounded,
    ),
    ServerIconOption(
      key: 'shield',
      label: 'Kalkan',
      icon: Icons.shield_rounded,
    ),
    ServerIconOption(
      key: 'atom',
      label: 'Atom',
      icon: Icons.hub_rounded,
    ),
  ];

  static ServerIconOption resolve(String? key) {
    for (final option in options) {
      if (option.key == key) return option;
    }
    return options.first;
  }
}

class ServerColorOption {
  const ServerColorOption({
    required this.key,
    required this.label,
    required this.primary,
    required this.secondary,
  });

  final String key;
  final String label;
  final Color primary;
  final Color secondary;
}

abstract final class ServerColorCatalog {
  static const String defaultKey = 'cyan';

  static const List<ServerColorOption> options = <ServerColorOption>[
    ServerColorOption(
      key: 'cyan',
      label: 'Turkuaz',
      primary: Color(0xFF55E6E0),
      secondary: Color(0xFF1A6C7D),
    ),
    ServerColorOption(
      key: 'violet',
      label: 'Mor',
      primary: Color(0xFFA77BFF),
      secondary: Color(0xFF4D2E9B),
    ),
    ServerColorOption(
      key: 'pink',
      label: 'Pembe',
      primary: Color(0xFFFF59C7),
      secondary: Color(0xFF7D2268),
    ),
    ServerColorOption(
      key: 'emerald',
      label: 'Zümrüt',
      primary: Color(0xFF34D399),
      secondary: Color(0xFF13684F),
    ),
    ServerColorOption(
      key: 'amber',
      label: 'Kehribar',
      primary: Color(0xFFFBBF24),
      secondary: Color(0xFF8C5A12),
    ),
    ServerColorOption(
      key: 'ocean',
      label: 'Okyanus',
      primary: Color(0xFF38BDF8),
      secondary: Color(0xFF1D4E89),
    ),
  ];

  static ServerColorOption resolve(String? key) {
    for (final option in options) {
      if (option.key == key) return option;
    }
    return options.first;
  }
}

/// Core permissions mapped strictly to existing `firestore.rules` keys.
enum ServerPermission {
  sunucuAyarlari(
    firestoreKey: 'manageServer',
    label: 'Sunucu ayarları',
    description: 'Sunucu adını, ikonunu ve rengini düzenler.',
  ),
  kanalYonet(
    firestoreKey: 'manageChannels',
    label: 'Kanalları yönet',
    description: 'Kanal oluşturur, sıralar, düzenler ve siler.',
  ),
  unvanYonet(
    firestoreKey: 'manageRoles',
    label: 'Ünvanları yönet',
    description: 'Özel ünvan oluşturur, düzenler ve üyelere atar.',
  ),
  davetOlustur(
    firestoreKey: 'manageInvites',
    label: 'Davet oluştur',
    description: '24 saatlik davet bağlantısı oluşturur ve iptal eder.',
  ),
  uyeAt(
    firestoreKey: 'manageMembers',
    label: 'Üye at',
    description: 'Sahip dışındaki üyeleri sunucudan çıkarır.',
  ),
  mesajSil(
    firestoreKey: 'manageMessages',
    label: 'Mesaj sil / düzenle',
    description: 'Kanaldaki diğer üyelerin mesajlarını yönetir.',
  ),
  sabitle(
    firestoreKey: 'pinMessages',
    label: 'Mesaj sabitle',
    description: 'Kanalda önemli mesajları üstte sabitler.',
  );

  const ServerPermission({
    required this.firestoreKey,
    required this.label,
    required this.description,
  });

  final String firestoreKey;
  final String label;
  final String description;

  static const List<String> defaultMemberPermissions = <String>[
    'viewChannels',
    'sendMessages',
  ];
}

enum ServerChannelType {
  text('text', 'Sohbet'),
  voice('voice', 'Ses');

  const ServerChannelType(this.firestoreValue, this.label);

  final String firestoreValue;
  final String label;

  static ServerChannelType fromValue(String? raw) {
    if (raw == 'voice') return ServerChannelType.voice;
    return ServerChannelType.text;
  }
}

enum ChannelAccessMode {
  everyone('everyone', 'Herkes yazabilir'),
  readonly('readonly', 'Salt okunur'),
  roles('roles', 'Sadece seçili ünvanlar');

  const ChannelAccessMode(this.firestoreValue, this.label);

  final String firestoreValue;
  final String label;

  static ChannelAccessMode fromValue(String? raw) {
    for (final mode in values) {
      if (mode.firestoreValue == raw) return mode;
    }
    return ChannelAccessMode.everyone;
  }
}

class ServerRecord {
  const ServerRecord({
    required this.id,
    required this.ownerUid,
    required this.name,
    this.description,
    this.iconKey = ServerIconCatalog.defaultKey,
    this.colorKey = ServerColorCatalog.defaultKey,
    this.memberCount = 1,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String ownerUid;
  final String name;
  final String? description;
  final String iconKey;
  final String colorKey;
  final int memberCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ServerIconOption get iconOption => ServerIconCatalog.resolve(iconKey);
  ServerColorOption get colorOption => ServerColorCatalog.resolve(colorKey);

  static ServerRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final ownerUid = data['ownerUid'];
    final name = data['name'];
    if (ownerUid is! String || name is! String) return null;
    final rawDesc = data['description'];
    final rawIcon = data['iconKey'];
    final rawColor = data['colorKey'];
    final rawCount = data['memberCount'];
    return ServerRecord(
      id: snapshot.id,
      ownerUid: ownerUid,
      name: name,
      description: rawDesc is String && rawDesc.trim().isNotEmpty
          ? rawDesc.trim()
          : null,
      iconKey: rawIcon is String ? rawIcon : ServerIconCatalog.defaultKey,
      colorKey: rawColor is String ? rawColor : ServerColorCatalog.defaultKey,
      memberCount: rawCount is int && rawCount >= 0 ? rawCount : 1,
      createdAt: _toDate(data['createdAt']),
      updatedAt: _toDate(data['updatedAt']),
    );
  }
}

class ServerRoleRecord {
  const ServerRoleRecord({
    required this.id,
    required this.name,
    required this.permissions,
    this.colorKey = ServerColorCatalog.defaultKey,
    this.priority = 0,
    this.createdByUid = '',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final List<String> permissions;
  final String colorKey;
  final int priority;
  final String createdByUid;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ServerColorOption get colorOption => ServerColorCatalog.resolve(colorKey);

  bool hasPermission(ServerPermission permission) =>
      permissions.contains(permission.firestoreKey);

  static const ServerRoleRecord ownerBadgeRole = ServerRoleRecord(
    id: ServerLimits.ownerRoleId,
    name: 'Admin',
    colorKey: 'cyan',
    priority: 1000,
    permissions: <String>[
      'viewChannels',
      'sendMessages',
      'manageServer',
      'manageChannels',
      'manageRoles',
      'manageInvites',
      'manageMembers',
      'manageMessages',
      'pinMessages',
    ],
  );

  static ServerRoleRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final name = data['name'];
    if (name is! String) return null;
    final rawPerms = data['permissions'];
    final perms = rawPerms is List
        ? rawPerms.whereType<String>().toList(growable: false)
        : const <String>[];
    final rawColor = data['colorKey'];
    final rawPriority = data['priority'];
    final rawCreator = data['createdByUid'];
    return ServerRoleRecord(
      id: snapshot.id,
      name: name,
      permissions: perms,
      colorKey: rawColor is String ? rawColor : ServerColorCatalog.defaultKey,
      priority: rawPriority is int ? rawPriority : 0,
      createdByUid: rawCreator is String ? rawCreator : '',
      createdAt: _toDate(data['createdAt']),
      updatedAt: _toDate(data['updatedAt']),
    );
  }
}

class ServerMemberRecord {
  const ServerMemberRecord({
    required this.uid,
    required this.roleId,
    this.joinedAt,
    this.inviteCode,
    this.profile,
  });

  final String uid;
  final String roleId;
  final DateTime? joinedAt;
  final String? inviteCode;
  final ProfileRecord? profile;

  bool get isOwner => roleId == ServerLimits.ownerRoleId;

  String get displayName {
    final name = profile?.displayName.trim() ?? '';
    if (name.isNotEmpty) return name;
    final tag = profile?.username?.trim() ?? '';
    if (tag.isNotEmpty) return '@$tag';
    return 'Kullanıcı';
  }

  ServerMemberRecord copyWith({ProfileRecord? profile, String? roleId}) =>
      ServerMemberRecord(
        uid: uid,
        roleId: roleId ?? this.roleId,
        joinedAt: joinedAt,
        inviteCode: inviteCode,
        profile: profile ?? this.profile,
      );

  static ServerMemberRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final uid = data['uid'];
    final roleId = data['roleId'];
    if (uid is! String || roleId is! String) return null;
    final rawInvite = data['inviteCode'];
    return ServerMemberRecord(
      uid: uid,
      roleId: roleId,
      joinedAt: _toDate(data['joinedAt']),
      inviteCode: rawInvite is String ? rawInvite : null,
    );
  }
}

class ServerChannelRecord {
  const ServerChannelRecord({
    required this.id,
    required this.name,
    this.topic = '',
    this.type = ServerChannelType.text,
    this.order = 0,
    this.accessMode = ChannelAccessMode.everyone,
    this.allowedRoleIds = const <String>[],
    this.slowmodeSeconds = 0,
    this.retentionSeconds = 0,
    this.pinnedMessageId,
    this.pinnedMessageText,
    this.pinnedByUid,
    this.pinnedAt,
    this.createdByUid = '',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String topic;
  final ServerChannelType type;
  final int order;
  final ChannelAccessMode accessMode;
  final List<String> allowedRoleIds;
  final int slowmodeSeconds;
  final int retentionSeconds;
  final String? pinnedMessageId;
  final String? pinnedMessageText;
  final String? pinnedByUid;
  final DateTime? pinnedAt;
  final String createdByUid;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isText => type == ServerChannelType.text;
  bool get isVoice => type == ServerChannelType.voice;
  bool get hasPinnedMessage =>
      pinnedMessageId != null && pinnedMessageId!.isNotEmpty;

  MessageSlowmodeOption get slowmodeOption =>
      MessageSlowmodeOption.fromSeconds(slowmodeSeconds);

  MessageRetentionOption get retentionOption =>
      MessageRetentionOption.fromSeconds(retentionSeconds);

  bool canPost({
    required bool isOwner,
    required bool canManageChannels,
    required String? roleId,
  }) {
    if (isVoice) return false;
    if (isOwner) return true;
    switch (accessMode) {
      case ChannelAccessMode.everyone:
        return true;
      case ChannelAccessMode.readonly:
        return canManageChannels;
      case ChannelAccessMode.roles:
        if (roleId == null || roleId.isEmpty) return false;
        return allowedRoleIds.contains(roleId);
    }
  }

  bool canJoinVoice({
    required bool isOwner,
    required bool canManageChannels,
    required String? roleId,
  }) {
    if (!isVoice) return false;
    if (isOwner) return true;
    switch (accessMode) {
      case ChannelAccessMode.everyone:
        return true;
      case ChannelAccessMode.readonly:
        return canManageChannels;
      case ChannelAccessMode.roles:
        if (roleId == null || roleId.isEmpty) return false;
        return allowedRoleIds.contains(roleId);
    }
  }

  static ServerChannelRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final name = data['name'];
    if (name is! String) return null;
    final rawTopic = data['topic'];
    final rawType = data['type'];
    final rawOrder = data['order'];
    final rawMode = data['accessMode'];
    final rawAllowed = data['allowedRoleIds'];
    final rawSlowmode = data['slowmodeSeconds'];
    final rawRetention = data['retentionSeconds'];
    final rawPinnedId = data['pinnedMessageId'];
    final rawPinnedText = data['pinnedMessageText'];
    final rawPinnedBy = data['pinnedByUid'];
    final rawCreator = data['createdByUid'];
    return ServerChannelRecord(
      id: snapshot.id,
      name: name,
      topic: rawTopic is String ? rawTopic : '',
      type: ServerChannelType.fromValue(rawType is String ? rawType : null),
      order: rawOrder is int ? rawOrder : 0,
      accessMode: ChannelAccessMode.fromValue(
        rawMode is String ? rawMode : null,
      ),
      allowedRoleIds: rawAllowed is List
          ? rawAllowed.whereType<String>().toList(growable: false)
          : const <String>[],
      slowmodeSeconds: rawSlowmode is int ? rawSlowmode : 0,
      retentionSeconds: rawRetention is int ? rawRetention : 0,
      pinnedMessageId: rawPinnedId is String && rawPinnedId.isNotEmpty
          ? rawPinnedId
          : null,
      pinnedMessageText: rawPinnedText is String ? rawPinnedText : null,
      pinnedByUid: rawPinnedBy is String ? rawPinnedBy : null,
      pinnedAt: _toDate(data['pinnedAt']),
      createdByUid: rawCreator is String ? rawCreator : '',
      createdAt: _toDate(data['createdAt']),
      updatedAt: _toDate(data['updatedAt']),
    );
  }
}

class ServerChannelMessageRecord {
  const ServerChannelMessageRecord({
    required this.id,
    required this.senderUid,
    required this.text,
    this.imageUrl,
    this.imageExpiresAt,
    this.createdAt,
    this.editedAt,
    this.expiresAt,
    this.pinned = false,
    this.isDeleted = false,
    this.deletedAt,
  });

  final String id;
  final String senderUid;
  final String text;
  final String? imageUrl;
  final DateTime? imageExpiresAt;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final DateTime? expiresAt;
  final bool pinned;
  final bool isDeleted;
  final DateTime? deletedAt;

  bool get isEdited => !isDeleted && editedAt != null;
  bool get hasImage =>
      !isDeleted && imageUrl != null && imageUrl!.trim().isNotEmpty;

  bool isImageExpiredAt(DateTime now) {
    if (!hasImage) return false;
    final expiry = imageExpiresAt;
    if (expiry == null) return true;
    return !expiry.isAfter(now);
  }

  bool isExpiredAt(DateTime now) {
    final expiry = expiresAt;
    if (expiry == null) return false;
    return !expiry.isAfter(now);
  }

  static ServerChannelMessageRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final senderUid = data['senderUid'];
    final text = data['text'];
    if (senderUid is! String || text is! String) return null;
    final rawPinned = data['pinned'];
    final rawDeleted = data['isDeleted'] == true;
    final rawImageUrl = data['imageUrl'];
    final cleanImageUrl = !rawDeleted &&
            rawImageUrl is String &&
            rawImageUrl.trim().isNotEmpty
        ? rawImageUrl.trim()
        : null;
    return ServerChannelMessageRecord(
      id: snapshot.id,
      senderUid: senderUid,
      text: rawDeleted ? ChatFormatting.deletedMessageText : text,
      imageUrl: cleanImageUrl,
      imageExpiresAt: rawDeleted ? null : _toDate(data['imageExpiresAt']),
      createdAt: _toDate(data['createdAt']),
      editedAt: rawDeleted ? null : _toDate(data['editedAt']),
      expiresAt: _toDate(data['expiresAt']),
      pinned: !rawDeleted && (rawPinned is bool ? rawPinned : false),
      isDeleted: rawDeleted,
      deletedAt: _toDate(data['deletedAt']),
    );
  }
}

class ServerInviteRecord {
  const ServerInviteRecord({
    required this.id,
    required this.code,
    required this.codeHash,
    required this.createdByUid,
    required this.roleId,
    required this.expiresAt,
    this.maxUses = 100,
    this.uses = 0,
    this.revoked = false,
    this.createdAt,
  });

  final String id;
  final String code;
  final String codeHash;
  final String createdByUid;
  final String roleId;
  final DateTime expiresAt;
  final int maxUses;
  final int uses;
  final bool revoked;
  final DateTime? createdAt;

  String get inviteLink => '${ServerLimits.inviteSchemePrefix}$code';

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);
  bool isActiveAt(DateTime now) => !revoked && !isExpiredAt(now);

  static ServerInviteRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final codeHash = data['codeHash'];
    final createdByUid = data['createdByUid'];
    final roleId = data['roleId'];
    final expiresAt = _toDate(data['expiresAt']);
    if (codeHash is! String ||
        createdByUid is! String ||
        roleId is! String ||
        expiresAt == null) {
      return null;
    }
    final rawCode = data['code'];
    final rawMaxUses = data['maxUses'];
    final rawUses = data['uses'];
    final rawRevoked = data['revoked'];
    return ServerInviteRecord(
      id: snapshot.id,
      code: rawCode is String ? rawCode : '',
      codeHash: codeHash,
      createdByUid: createdByUid,
      roleId: roleId,
      expiresAt: expiresAt,
      maxUses: rawMaxUses is int ? rawMaxUses : 100,
      uses: rawUses is int ? rawUses : 0,
      revoked: rawRevoked is bool ? rawRevoked : false,
      createdAt: _toDate(data['createdAt']),
    );
  }
}

class PublicServerInvitePreview {
  const PublicServerInvitePreview({
    required this.code,
    required this.serverId,
    required this.inviteId,
    required this.serverName,
    required this.roleId,
    required this.expiresAt,
    this.iconKey = ServerIconCatalog.defaultKey,
    this.colorKey = ServerColorCatalog.defaultKey,
    this.memberCount = 1,
    this.revoked = false,
  });

  final String code;
  final String serverId;
  final String inviteId;
  final String serverName;
  final String roleId;
  final DateTime expiresAt;
  final String iconKey;
  final String colorKey;
  final int memberCount;
  final bool revoked;

  ServerIconOption get iconOption => ServerIconCatalog.resolve(iconKey);
  ServerColorOption get colorOption => ServerColorCatalog.resolve(colorKey);

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);
  bool isUsableAt(DateTime now) => !revoked && !isExpiredAt(now);

  static PublicServerInvitePreview? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final code = data['code'];
    final serverId = data['serverId'];
    final inviteId = data['inviteId'];
    final serverName = data['serverName'];
    final roleId = data['roleId'];
    final expiresAt = _toDate(data['expiresAt']);
    if (code is! String ||
        serverId is! String ||
        inviteId is! String ||
        serverName is! String ||
        roleId is! String ||
        expiresAt == null) {
      return null;
    }
    final rawIcon = data['iconKey'];
    final rawColor = data['colorKey'];
    final rawCount = data['memberCount'];
    final rawRevoked = data['revoked'];
    return PublicServerInvitePreview(
      code: code,
      serverId: serverId,
      inviteId: inviteId,
      serverName: serverName,
      roleId: roleId,
      expiresAt: expiresAt,
      iconKey: rawIcon is String ? rawIcon : ServerIconCatalog.defaultKey,
      colorKey: rawColor is String ? rawColor : ServerColorCatalog.defaultKey,
      memberCount: rawCount is int && rawCount >= 0 ? rawCount : 1,
      revoked: rawRevoked is bool ? rawRevoked : false,
    );
  }
}

class ServerPermissionSet {
  const ServerPermissionSet({
    required this.isOwner,
    required this.permissions,
    this.role,
  });

  final bool isOwner;
  final Set<String> permissions;
  final ServerRoleRecord? role;

  bool has(ServerPermission permission) =>
      isOwner || permissions.contains(permission.firestoreKey);

  bool get canManageServer => has(ServerPermission.sunucuAyarlari);
  bool get canManageChannels => has(ServerPermission.kanalYonet);
  bool get canManageRoles => has(ServerPermission.unvanYonet);
  bool get canManageInvites => has(ServerPermission.davetOlustur);
  bool get canManageMembers => has(ServerPermission.uyeAt);
  bool get canManageMessages => has(ServerPermission.mesajSil);
  bool get canPinMessages => has(ServerPermission.sabitle);

  static ServerPermissionSet resolve({
    required String currentUid,
    required ServerRecord? server,
    required ServerMemberRecord? member,
    required List<ServerRoleRecord> roles,
  }) {
    final owner = server != null && server.ownerUid == currentUid;
    if (owner) {
      return const ServerPermissionSet(
        isOwner: true,
        permissions: <String>{
          'viewChannels',
          'sendMessages',
          'manageServer',
          'manageChannels',
          'manageRoles',
          'manageInvites',
          'manageMembers',
          'manageMessages',
          'pinMessages',
        },
        role: ServerRoleRecord.ownerBadgeRole,
      );
    }
    if (member == null) {
      return const ServerPermissionSet(
        isOwner: false,
        permissions: <String>{},
      );
    }
    ServerRoleRecord? matched;
    for (final role in roles) {
      if (role.id == member.roleId) {
        matched = role;
        break;
      }
    }
    return ServerPermissionSet(
      isOwner: false,
      permissions: matched?.permissions.toSet() ?? const <String>{},
      role: matched,
    );
  }
}

/// Parses raw invite input (`enano://invite/KOD`, URL, or plain code).
String? parseInviteCode(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return null;
  final lower = value.toLowerCase();
  const schemePrefix = 'enano://invite/';
  if (lower.startsWith(schemePrefix)) {
    value = value.substring(schemePrefix.length);
  }
  final queryIdx = value.indexOf('?');
  if (queryIdx >= 0) {
    value = value.substring(0, queryIdx);
  }
  final hashIdx = value.indexOf('#');
  if (hashIdx >= 0) {
    value = value.substring(0, hashIdx);
  }
  value = value.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  if (!RegExp(r'^[A-Z0-9]{4,16}$').hasMatch(value)) {
    return null;
  }
  return value;
}

String normalizeChannelName(String raw) {
  var normalized = raw.trim().toLowerCase();
  normalized = normalized
      .replaceAll('ğ', 'g')
      .replaceAll('ü', 'u')
      .replaceAll('ş', 's')
      .replaceAll('ı', 'i')
      .replaceAll('ö', 'o')
      .replaceAll('ç', 'c');
  normalized = normalized.replaceAll(RegExp(r'[\s_]+'), '-');
  normalized = normalized.replaceAll(RegExp(r'[^a-z0-9-]'), '');
  normalized = normalized.replaceAll(RegExp(r'-+'), '-');
  normalized = normalized.replaceAll(RegExp(r'^-+|-+$'), '');
  return normalized;
}

/// Deterministic ownership transfer rule when the current owner leaves:
/// 1) Highest role priority, 2) Most role permissions, 3) Earliest join date, 4) UID tie-breaker.
ServerMemberRecord? resolveNextOwner({
  required List<ServerMemberRecord> members,
  required List<ServerRoleRecord> roles,
  required String currentOwnerUid,
}) {
  final roleById = <String, ServerRoleRecord>{};
  for (final role in roles) {
    roleById[role.id] = role;
  }
  final candidates = members
      .where((m) => m.uid != currentOwnerUid)
      .toList(growable: false);
  if (candidates.isEmpty) return null;

  final sorted = List<ServerMemberRecord>.from(candidates)
    ..sort((a, b) {
      final roleA = roleById[a.roleId];
      final roleB = roleById[b.roleId];
      final prioA = roleA?.priority ?? 0;
      final prioB = roleB?.priority ?? 0;
      if (prioA != prioB) return prioB.compareTo(prioA);

      final permCountA = roleA?.permissions.length ?? 0;
      final permCountB = roleB?.permissions.length ?? 0;
      if (permCountA != permCountB) return permCountB.compareTo(permCountA);

      final joinedA = a.joinedAt ?? DateTime.fromMillisecondsSinceEpoch(9999999999999);
      final joinedB = b.joinedAt ?? DateTime.fromMillisecondsSinceEpoch(9999999999999);
      final dateCmp = joinedA.compareTo(joinedB);
      if (dateCmp != 0) return dateCmp;

      return a.uid.compareTo(b.uid);
    });
  return sorted.first;
}

String formatRemainingDuration(Duration remaining) {
  if (remaining.isNegative || remaining.inSeconds <= 0) {
    return 'Süresi doldu';
  }
  final hours = remaining.inHours;
  final minutes = remaining.inMinutes.remainder(60);
  if (hours > 0) {
    return '${hours}sa ${minutes}dk kaldı';
  }
  if (minutes > 0) {
    return '${minutes}dk kaldı';
  }
  return '${remaining.inSeconds}sn kaldı';
}

abstract interface class ServerDataSource {
  Stream<List<ServerRecord>> watchUserServers(String uid);

  Stream<ServerRecord?> watchServer(String serverId);

  Stream<List<ServerRoleRecord>> watchRoles(String serverId);

  Stream<List<ServerMemberRecord>> watchMembers(String serverId);

  Stream<List<ServerChannelRecord>> watchChannels(String serverId);

  Stream<List<ServerChannelMessageRecord>> watchChannelMessages({
    required String serverId,
    required String channelId,
    int limit = ServerLimits.liveMessageLimit,
  });

  Stream<List<ServerInviteRecord>> watchInvites(String serverId);

  Future<List<String>> getCreatedServerIds(String uid);

  Future<ServerRecord> createServer({
    required String ownerUid,
    required String name,
    required String iconKey,
    required String colorKey,
    String? description,
  });

  Future<void> updateServer({
    required String serverId,
    required String name,
    required String iconKey,
    required String colorKey,
    String? description,
  });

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
  });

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
  });

  Future<void> reorderChannels({
    required String serverId,
    required ServerChannelRecord first,
    required ServerChannelRecord second,
  });

  Future<void> deleteChannel({
    required String serverId,
    required String channelId,
  });

  Future<void> sendChannelMessage({
    required String serverId,
    required String channelId,
    required String senderUid,
    required String text,
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
  });

  Future<void> editChannelMessage({
    required String serverId,
    required String channelId,
    required String messageId,
    required String text,
  });

  Future<void> deleteChannelMessage({
    required String serverId,
    required String channelId,
    required String messageId,
  });

  Future<void> togglePinChannelMessage({
    required String serverId,
    required String channelId,
    required String actorUid,
    ServerChannelMessageRecord? message,
  });

  Future<int> purgeExpiredChannelMessages({
    required String serverId,
    required String channelId,
  });

  Future<ServerRoleRecord> createRole({
    required String serverId,
    required String createdByUid,
    required String name,
    required String colorKey,
    required int priority,
    required List<String> permissions,
  });

  Future<void> updateRole({
    required String serverId,
    required ServerRoleRecord role,
    required String name,
    required String colorKey,
    required int priority,
    required List<String> permissions,
  });

  Future<void> deleteRole({
    required String serverId,
    required String roleId,
  });

  Future<void> assignMemberRole({
    required String serverId,
    required String memberUid,
    required String roleId,
  });

  Future<void> kickMember({
    required String serverId,
    required String memberUid,
    required int currentMemberCount,
  });

  Future<ServerInviteRecord> createInvite({
    required ServerRecord server,
    required String createdByUid,
    String roleId = ServerLimits.defaultMemberRoleId,
  });

  Future<void> revokeInvite({
    required String serverId,
    required ServerInviteRecord invite,
  });

  Future<PublicServerInvitePreview> previewInvite(String rawInput);

  Future<ServerRecord> joinByInvite({
    required String uid,
    required PublicServerInvitePreview preview,
  });

  /// Returns `true` if the server itself was deleted (last member left).
  Future<bool> leaveServer({
    required ServerRecord server,
    required String currentUid,
    required List<ServerMemberRecord> members,
    required List<ServerRoleRecord> roles,
  });

  /// Permanently closes and deletes the server (owner only).
  Future<void> deleteServer({
    required ServerRecord server,
    required String ownerUid,
  });

  void clearCache();
}

DateTime? _toDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}
