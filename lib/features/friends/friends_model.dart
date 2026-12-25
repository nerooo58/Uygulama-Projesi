import 'package:cloud_firestore/cloud_firestore.dart';

import '../profile/profile_model.dart';

enum RelationshipStatus {
  pending('pending'),
  accepted('accepted'),
  declined('declined'),
  cancelled('cancelled'),
  removed('removed');

  const RelationshipStatus(this.value);

  final String value;

  static RelationshipStatus fromString(String? raw) {
    for (final status in values) {
      if (status.value == raw) return status;
    }
    return RelationshipStatus.removed;
  }
}

enum FriendRelationshipState {
  none,
  outgoingPending,
  incomingPending,
  friends,
  self,
  blockedByMe,
  blockedByOther,
}

class FriendshipRecord {
  const FriendshipRecord({
    required this.id,
    required this.path,
    required this.memberUids,
    required this.requesterUid,
    required this.recipientUid,
    required this.status,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String path;
  final List<String> memberUids;
  final String requesterUid;
  final String recipientUid;
  final RelationshipStatus status;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String otherUid(String currentUid) {
    for (final member in memberUids) {
      if (member != currentUid) return member;
    }
    return requesterUid == currentUid ? recipientUid : requesterUid;
  }

  static FriendshipRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    if (!snapshot.exists) return null;
    final data = snapshot.data();
    if (data == null) return null;
    return fromData(snapshot.id, snapshot.reference.path, data);
  }

  static FriendshipRecord fromData(
    String id,
    String path,
    Map<String, dynamic> data,
  ) {
    final rawMembers = data['memberUids'];
    final members = rawMembers is List
        ? rawMembers.whereType<String>().toList(growable: false)
        : const <String>[];

    return FriendshipRecord(
      id: id,
      path: path,
      memberUids: members,
      requesterUid: data['requesterUid'] as String? ?? '',
      recipientUid: data['recipientUid'] as String? ?? '',
      status: RelationshipStatus.fromString(data['status'] as String?),
      createdAt: _dateTimeFrom(data['createdAt']),
      updatedAt: _dateTimeFrom(data['updatedAt']),
    );
  }

  static DateTime? _dateTimeFrom(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}

class FriendPerson {
  const FriendPerson({
    required this.profile,
    required this.state,
    this.relationship,
  });

  final ProfileRecord profile;
  final FriendRelationshipState state;
  final FriendshipRecord? relationship;

  String get uid => profile.uid;

  FriendPerson copyWith({
    ProfileRecord? profile,
    FriendRelationshipState? state,
    FriendshipRecord? relationship,
    bool clearRelationship = false,
  }) => FriendPerson(
    profile: profile ?? this.profile,
    state: state ?? this.state,
    relationship: clearRelationship
        ? null
        : (relationship ?? this.relationship),
  );
}

class FriendsSnapshot {
  const FriendsSnapshot({
    this.friends = const <FriendPerson>[],
    this.incoming = const <FriendPerson>[],
    this.outgoing = const <FriendPerson>[],
    this.blocked = const <FriendPerson>[],
    this.suggestions = const <FriendPerson>[],
  });

  final List<FriendPerson> friends;
  final List<FriendPerson> incoming;
  final List<FriendPerson> outgoing;
  final List<FriendPerson> blocked;
  final List<FriendPerson> suggestions;
}

class FriendsRules {
  const FriendsRules._();

  static const int maxSuggestions = 8;
  static const int maxSearchQueryLimit = 1;
  static const int maxPendingCountLimit = 50;

  static final RegExp _leadingAtAndWhitespace = RegExp(r'^[\s@]+');

  /// Normalizes user input for exact `@tag` search (strips leading `@`/spaces, trims, and lowercases).
  static String normalizeSearchTag(String raw) => raw
      .trim()
      .replaceFirst(_leadingAtAndWhitespace, '')
      .trim()
      .toLowerCase();

  /// Maps an optional canonical relationship and block flags to a UI/action state.
  static FriendRelationshipState relationshipStateFor({
    required String currentUid,
    required String targetUid,
    required FriendshipRecord? relationship,
    required bool blockedByMe,
    bool blockedByOther = false,
  }) {
    if (currentUid == targetUid) return FriendRelationshipState.self;
    if (blockedByMe) return FriendRelationshipState.blockedByMe;
    if (blockedByOther) return FriendRelationshipState.blockedByOther;
    if (relationship == null) return FriendRelationshipState.none;

    switch (relationship.status) {
      case RelationshipStatus.accepted:
        return FriendRelationshipState.friends;
      case RelationshipStatus.pending:
        return relationship.requesterUid == currentUid
            ? FriendRelationshipState.outgoingPending
            : FriendRelationshipState.incomingPending;
      case RelationshipStatus.declined:
      case RelationshipStatus.cancelled:
      case RelationshipStatus.removed:
        return FriendRelationshipState.none;
    }
  }

  /// Returns true only when a new friend request is allowed from [currentUid] to [targetUid].
  static bool canSendRequest({
    required String currentUid,
    required String targetUid,
    required FriendshipRecord? relationship,
    required bool blockedByMe,
    bool blockedByOther = false,
  }) {
    if (currentUid.isEmpty || targetUid.isEmpty) return false;
    return relationshipStateFor(
          currentUid: currentUid,
          targetUid: targetUid,
          relationship: relationship,
          blockedByMe: blockedByMe,
          blockedByOther: blockedByOther,
        ) ==
        FriendRelationshipState.none;
  }

  static String actionErrorMessage(FriendRelationshipState state) =>
      switch (state) {
        FriendRelationshipState.self => 'Kendinize istek gönderemezsiniz.',
        FriendRelationshipState.friends => 'Bu kişi zaten arkadaş listenizde.',
        FriendRelationshipState.outgoingPending =>
          'Bu kişiye zaten istek gönderildi.',
        FriendRelationshipState.incomingPending =>
          'Bu kişiden gelen isteği kabul veya reddedin.',
        FriendRelationshipState.blockedByMe =>
          'İstek göndermek için önce engeli kaldırın.',
        FriendRelationshipState.blockedByOther =>
          'Bu kişiye şu anda istek gönderilemiyor.',
        FriendRelationshipState.none => '',
      };
}

class FriendsOperationException implements Exception {
  const FriendsOperationException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final normalizedCode = code?.trim();
    if (normalizedCode == null ||
        normalizedCode.isEmpty ||
        message.contains(normalizedCode)) {
      return message;
    }
    return '$message (Kod: $normalizedCode)';
  }

  @override
  String toString() => diagnosticMessage;
}

/// Thrown when `sendRequest` discovers a conflicting relationship state
/// (most notably a cross-request where the target user already requested us).
class FriendRequestConflictException extends FriendsOperationException {
  const FriendRequestConflictException({
    required this.state,
    required String message,
    this.relationship,
    super.code,
  }) : super(message);

  final FriendRelationshipState state;
  final FriendshipRecord? relationship;
}

abstract interface class FriendsDataSource {
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  });
  Future<int> loadIncomingCount(String uid);
  Future<FriendPerson?> searchByUsername({
    required String currentUid,
    required String rawTag,
  });
  Future<void> sendRequest({
    required String currentUid,
    required String targetUid,
  });
  Future<void> acceptRequest({
    required String currentUid,
    required String targetUid,
  });
  Future<void> declineRequest({
    required String currentUid,
    required String targetUid,
  });
  Future<void> cancelRequest({
    required String currentUid,
    required String targetUid,
  });
  Future<void> removeFriend({
    required String currentUid,
    required String targetUid,
  });
  Future<void> blockUser({
    required String currentUid,
    required String targetUid,
  });
  Future<void> unblockUser({
    required String currentUid,
    required String targetUid,
  });
  void clearCache();
}
