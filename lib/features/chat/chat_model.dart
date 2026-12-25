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

  String otherUid(String currentUid) {
    for (final uid in memberUids) {
      if (uid != currentUid) return uid;
    }
    return firstUid == currentUid ? secondUid : firstUid;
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
    this.createdAt,
    this.editedAt,
  });

  final String id;
  final String senderUid;
  final String text;
  final DateTime? createdAt;
  final DateTime? editedAt;

  bool get isEdited => editedAt != null;

  static ChatMessageRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final senderUid = data['senderUid'];
    final text = data['text'];
    if (senderUid is! String || text is! String) return null;
    return ChatMessageRecord(
      id: snapshot.id,
      senderUid: senderUid,
      text: text,
      createdAt: _toDate(data['createdAt']),
      editedAt: _toDate(data['editedAt']),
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
  static const int liveMessageLimit = 30;
  static const int maxThreadsLimit = 40;
  static const Duration typingThrottle = Duration(milliseconds: 2500);
  static const Duration typingIdleClear = Duration(seconds: 4);

  static final RegExp _multiWhitespace = RegExp(r'\s+');

  static String previewText(String raw) {
    final collapsed = raw.trim().replaceAll(_multiWhitespace, ' ');
    if (collapsed.length <= maxPreviewLength) return collapsed;
    return '${collapsed.substring(0, maxPreviewLength - 1)}…';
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

  Future<void> markThreadRead({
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

DateTime? _toDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}
