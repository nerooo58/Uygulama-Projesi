import 'package:cloud_firestore/cloud_firestore.dart';

import '../profile/profile_model.dart';

class ChatOperationException implements Exception {
  const ChatOperationException(this.message, {this.code});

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

enum MessageSlowmodeOption {
  off(0, 'Kapalı'),
  s5(5, '5 sn'),
  s15(15, '15 sn'),
  s30(30, '30 sn'),
  s60(60, '60 sn');

  const MessageSlowmodeOption(this.seconds, this.label);

  final int seconds;
  final String label;

  static MessageSlowmodeOption fromSeconds(int? raw) {
    for (final option in values) {
      if (option.seconds == raw) return option;
    }
    return MessageSlowmodeOption.off;
  }
}

enum MessageRetentionOption {
  off(0, 'Kapalı'),
  hour1(3600, '1 saat'),
  hour24(86400, '24 saat'),
  day7(604800, '7 gün'),
  day30(2592000, '30 gün');

  const MessageRetentionOption(this.seconds, this.label);

  final int seconds;
  final String label;

  static MessageRetentionOption fromSeconds(int? raw) {
    for (final option in values) {
      if (option.seconds == raw) return option;
    }
    return MessageRetentionOption.off;
  }
}

class ChatThreadRecord {
  const ChatThreadRecord({
    required this.path,
    required this.firstUid,
    required this.secondUid,
    required this.memberUids,
    required this.createdByUid,
    this.createdAt,
    this.updatedAt,
    this.lastMessageText,
    this.lastMessageSenderUid,
    this.lastMessageAt,
    this.lastReadAt = const <String, DateTime>{},
    this.hiddenAt = const <String, DateTime>{},
    this.slowmodeSeconds = 0,
    this.retentionSeconds = 0,
    this.pinnedMessageId,
    this.pinnedMessageText,
    this.pinnedByUid,
    this.pinnedAt,
  });

  final String path;
  final String firstUid;
  final String secondUid;
  final List<String> memberUids;
  final String createdByUid;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? lastMessageText;
  final String? lastMessageSenderUid;
  final DateTime? lastMessageAt;
  final Map<String, DateTime> lastReadAt;
  final Map<String, DateTime> hiddenAt;
  final int slowmodeSeconds;
  final int retentionSeconds;
  final String? pinnedMessageId;
  final String? pinnedMessageText;
  final String? pinnedByUid;
  final DateTime? pinnedAt;

  bool get hasPinnedMessage =>
      pinnedMessageId != null && pinnedMessageId!.isNotEmpty;

  MessageSlowmodeOption get slowmodeOption =>
      MessageSlowmodeOption.fromSeconds(slowmodeSeconds);

  MessageRetentionOption get retentionOption =>
      MessageRetentionOption.fromSeconds(retentionSeconds);

  String otherUid(String currentUid) {
    for (final uid in memberUids) {
      if (uid != currentUid) return uid;
    }
    return firstUid == currentUid ? secondUid : firstUid;
  }

  bool isHiddenFor(String currentUid) {
    final hiddenTime = hiddenAt[currentUid];
    if (hiddenTime == null) return false;
    final latestAt = lastMessageAt;
    if (latestAt == null) return true;
    return !latestAt.isAfter(hiddenTime);
  }

  bool hasUnreadFor(String currentUid) {
    final latestAt = lastMessageAt;
    if (latestAt == null) return false;
    if (lastMessageSenderUid == null || lastMessageSenderUid == currentUid) {
      return false;
    }
    final myRead = lastReadAt[currentUid];
    if (myRead == null) return true;
    return latestAt.isAfter(myRead);
  }

  ChatThreadRecord copyWith({
    int? slowmodeSeconds,
    int? retentionSeconds,
    Object? pinnedMessageId = _sentinel,
    Object? pinnedMessageText = _sentinel,
    Object? pinnedByUid = _sentinel,
    Object? pinnedAt = _sentinel,
    Map<String, DateTime>? hiddenAt,
    DateTime? updatedAt,
  }) => ChatThreadRecord(
    path: path,
    firstUid: firstUid,
    secondUid: secondUid,
    memberUids: memberUids,
    createdByUid: createdByUid,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    lastMessageText: lastMessageText,
    lastMessageSenderUid: lastMessageSenderUid,
    lastMessageAt: lastMessageAt,
    lastReadAt: lastReadAt,
    hiddenAt: hiddenAt ?? this.hiddenAt,
    slowmodeSeconds: slowmodeSeconds ?? this.slowmodeSeconds,
    retentionSeconds: retentionSeconds ?? this.retentionSeconds,
    pinnedMessageId: identical(pinnedMessageId, _sentinel)
        ? this.pinnedMessageId
        : pinnedMessageId as String?,
    pinnedMessageText: identical(pinnedMessageText, _sentinel)
        ? this.pinnedMessageText
        : pinnedMessageText as String?,
    pinnedByUid: identical(pinnedByUid, _sentinel)
        ? this.pinnedByUid
        : pinnedByUid as String?,
    pinnedAt: identical(pinnedAt, _sentinel)
        ? this.pinnedAt
        : pinnedAt as DateTime?,
  );

  static ChatThreadRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final rawMembers = data['memberUids'];
    if (rawMembers is! List || rawMembers.length != 2) return null;
    final memberUids = rawMembers.whereType<String>().toList(growable: false);
    if (memberUids.length != 2) return null;

    final rawCreatedBy = data['createdByUid'];
    final rawPreview = data['lastMessageText'];
    final rawSender = data['lastMessageSenderUid'];
    final rawReadMap = data['lastReadAt'];
    final readMap = <String, DateTime>{};
    if (rawReadMap is Map) {
      rawReadMap.forEach((key, value) {
        if (key is String && value is Timestamp) {
          readMap[key] = value.toDate();
        }
      });
    }

    final rawHiddenMap = data['hiddenAt'];
    final hiddenMap = <String, DateTime>{};
    if (rawHiddenMap is Map) {
      rawHiddenMap.forEach((key, value) {
        final parsedDate = _toDate(value);
        if (key is String && parsedDate != null) {
          hiddenMap[key] = parsedDate;
        }
      });
    }

    final rawSlowmode = data['slowmodeSeconds'];
    final rawRetention = data['retentionSeconds'];
    final rawPinnedId = data['pinnedMessageId'];
    final rawPinnedText = data['pinnedMessageText'];
    final rawPinnedBy = data['pinnedByUid'];

    return ChatThreadRecord(
      path: snapshot.reference.path,
      firstUid: memberUids[0],
      secondUid: memberUids[1],
      memberUids: memberUids,
      createdByUid: rawCreatedBy is String ? rawCreatedBy : memberUids[0],
      createdAt: _toDate(data['createdAt']),
      updatedAt: _toDate(data['updatedAt']),
      lastMessageText: rawPreview is String ? rawPreview : null,
      lastMessageSenderUid: rawSender is String ? rawSender : null,
      lastMessageAt: _toDate(data['lastMessageAt']),
      lastReadAt: Map<String, DateTime>.unmodifiable(readMap),
      hiddenAt: Map<String, DateTime>.unmodifiable(hiddenMap),
      slowmodeSeconds: rawSlowmode is int ? rawSlowmode : 0,
      retentionSeconds: rawRetention is int ? rawRetention : 0,
      pinnedMessageId: rawPinnedId is String && rawPinnedId.isNotEmpty
          ? rawPinnedId
          : null,
      pinnedMessageText: rawPinnedText is String ? rawPinnedText : null,
      pinnedByUid: rawPinnedBy is String ? rawPinnedBy : null,
      pinnedAt: _toDate(data['pinnedAt']),
    );
  }
}

class ChatThreadPreview {
  const ChatThreadPreview({
    required this.thread,
    required this.peer,
  });

  final ChatThreadRecord thread;
  final ProfileRecord peer;

  String get peerUid => peer.uid;
}

class ChatMessageRecord {
  const ChatMessageRecord({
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

  static ChatMessageRecord? fromSnapshot(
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
    return ChatMessageRecord(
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

class ChatTypingRecord {
  const ChatTypingRecord({
    required this.isTyping,
    this.updatedAt,
  });

  final bool isTyping;
  final DateTime? updatedAt;

  static const Duration staleAfter = Duration(seconds: 6);

  bool isActive({DateTime? now}) {
    if (!isTyping || updatedAt == null) return false;
    final reference = now ?? DateTime.now();
    final diff = reference.difference(updatedAt!);
    if (diff < const Duration(seconds: -30)) return false;
    return diff <= staleAfter;
  }

  static ChatTypingRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final isTyping = data['isTyping'];
    if (isTyping is! bool) return null;
    return ChatTypingRecord(
      isTyping: isTyping,
      updatedAt: _toDate(data['updatedAt']),
    );
  }
}

abstract final class ChatFormatting {
  static const int maxMessageLength = 4000;
  static const int maxPreviewLength = 160;
  static const int maxPinnedPreviewLength = 240;
  static const int liveMessageLimit = 30;
  static const int maxThreadsLimit = 40;
  static const String deletedMessageText = 'Bu mesaj silindi';
  static const Duration deletedMessageLifetime = Duration(hours: 1);
  static const Duration typingThrottle = Duration(milliseconds: 2500);
  static const Duration typingIdleClear = Duration(seconds: 4);
  static const Duration messageGroupWindow = Duration(minutes: 5);

  static final RegExp _multiWhitespace = RegExp(r'\s+');

  /// Returns true when two chronologically adjacent messages (from the same
  /// sender, same local calendar day, within [maxGap]) should render stacked
  /// inside one unified message bubble.
  static bool canGroupConsecutiveMessages({
    required String earlierSenderUid,
    required DateTime? earlierCreatedAt,
    required bool earlierIsDeleted,
    required String laterSenderUid,
    required DateTime? laterCreatedAt,
    required bool laterIsDeleted,
    DateTime? now,
    Duration maxGap = messageGroupWindow,
  }) {
    if (earlierIsDeleted || laterIsDeleted) return false;
    if (earlierSenderUid.isEmpty || earlierSenderUid != laterSenderUid) {
      return false;
    }
    if (earlierCreatedAt == null && laterCreatedAt == null) {
      return true;
    }
    final ref = now ?? DateTime.now();
    final a = (earlierCreatedAt ?? ref).toLocal();
    final b = (laterCreatedAt ?? ref).toLocal();
    if (a.year != b.year || a.month != b.month || a.day != b.day) {
      return false;
    }
    return b.difference(a).abs() <= maxGap;
  }

  /// Groups a newest-first list of messages into newest-first clusters.
  /// Each cluster is ordered chronologically (oldest first, newest last).
  static List<List<T>> groupMessagesNewestFirst<T>({
    required List<T> messagesNewestFirst,
    required String Function(T item) senderUidOf,
    required DateTime? Function(T item) createdAtOf,
    required bool Function(T item) isDeletedOf,
    DateTime? now,
    Duration maxGap = messageGroupWindow,
  }) {
    if (messagesNewestFirst.isEmpty) return <List<T>>[];
    final groups = <List<T>>[];
    var currentNewestFirst = <T>[messagesNewestFirst.first];
    for (var i = 1; i < messagesNewestFirst.length; i++) {
      final later = currentNewestFirst.last;
      final earlier = messagesNewestFirst[i];
      final merge = canGroupConsecutiveMessages(
        earlierSenderUid: senderUidOf(earlier),
        earlierCreatedAt: createdAtOf(earlier),
        earlierIsDeleted: isDeletedOf(earlier),
        laterSenderUid: senderUidOf(later),
        laterCreatedAt: createdAtOf(later),
        laterIsDeleted: isDeletedOf(later),
        now: now,
        maxGap: maxGap,
      );
      if (merge) {
        currentNewestFirst.add(earlier);
      } else {
        groups.add(currentNewestFirst.reversed.toList(growable: false));
        currentNewestFirst = <T>[earlier];
      }
    }
    groups.add(currentNewestFirst.reversed.toList(growable: false));
    return groups;
  }

  static String previewText(String raw, {int maxLength = maxPreviewLength}) {
    final collapsed = raw.trim().replaceAll(_multiWhitespace, ' ');
    if (collapsed.length <= maxLength) return collapsed;
    return '${collapsed.substring(0, maxLength - 1)}…';
  }

  static String formatMessageTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  static String formatThreadTimestamp(DateTime? dt, {DateTime? now}) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final ref = (now ?? DateTime.now()).toLocal();
    final date = DateTime(local.year, local.month, local.day);
    final today = DateTime(ref.year, ref.month, ref.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (date == today) {
      return formatMessageTime(local);
    }
    if (date == yesterday) {
      return 'Dün';
    }
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day.$month';
  }
}

abstract interface class ChatDataSource {
  Stream<List<ChatThreadPreview>> watchThreads(String uid);

  Future<void> verifyCanMessage({
    required String currentUid,
    required String peerUid,
  });

  Future<ChatThreadRecord> getOrCreateThread({
    required String currentUid,
    required String peerUid,
  });

  Stream<List<ChatMessageRecord>> watchMessages({
    required String currentUid,
    required String peerUid,
    int limit = ChatFormatting.liveMessageLimit,
  });

  Future<List<ChatMessageRecord>> loadOlderMessages({
    required String currentUid,
    required String peerUid,
    required ChatMessageRecord before,
    int limit = ChatFormatting.liveMessageLimit,
  });

  Future<void> sendMessage({
    required String currentUid,
    required String peerUid,
    required String text,
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
  });

  Future<void> editMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
    required String text,
  });

  Future<void> deleteMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
  });

  Future<void> hideThread({
    required String currentUid,
    required String peerUid,
  });

  Future<void> markThreadRead({
    required String currentUid,
    required String peerUid,
  });

  Future<void> updateThreadSettings({
    required String currentUid,
    required String peerUid,
    required int slowmodeSeconds,
    required int retentionSeconds,
  });

  Future<void> togglePinMessage({
    required String currentUid,
    required String peerUid,
    ChatMessageRecord? message,
  });

  Future<int> purgeExpiredMessages({
    required String currentUid,
    required String peerUid,
  });

  Stream<ChatTypingRecord?> watchTyping({
    required String currentUid,
    required String peerUid,
  });

  Future<void> setTyping({
    required String currentUid,
    required String peerUid,
    required bool isTyping,
  });

  void clearCache();
}

const Object _sentinel = Object();

DateTime? _toDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}
