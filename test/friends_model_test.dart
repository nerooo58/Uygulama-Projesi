import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';

void main() {
  FriendshipRecord makeRelationship({
    required String requesterUid,
    required String recipientUid,
    required RelationshipStatus status,
  }) {
    final pair = [requesterUid, recipientUid]..sort();
    return FriendshipRecord(
      id: pair[1],
      path: 'friendships/${pair[0]}/relationships/${pair[1]}',
      memberUids: pair,
      requesterUid: requesterUid,
      recipientUid: recipientUid,
      status: status,
    );
  }

  test('normalizeSearchTag strips leading @, trims, and lowercases', () {
    expect(FriendsRules.normalizeSearchTag('  @Ada_Dev  '), 'ada_dev');
    expect(FriendsRules.normalizeSearchTag('@NEroo.9'), 'neroo.9');
    expect(FriendsRules.normalizeSearchTag('   '), '');
  });

  test('relationshipStateFor maps self, blocked, pending, accepted, and inactive states', () {
    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'alice',
        relationship: null,
        blockedByMe: false,
      ),
      FriendRelationshipState.self,
    );

    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'alice',
          recipientUid: 'bob',
          status: RelationshipStatus.accepted,
        ),
        blockedByMe: true,
      ),
      FriendRelationshipState.blockedByMe,
    );

    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: null,
        blockedByMe: false,
        blockedByOther: true,
      ),
      FriendRelationshipState.blockedByOther,
    );

    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: null,
        blockedByMe: false,
      ),
      FriendRelationshipState.none,
    );

    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'alice',
          recipientUid: 'bob',
          status: RelationshipStatus.pending,
        ),
        blockedByMe: false,
      ),
      FriendRelationshipState.outgoingPending,
    );

    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'bob',
          recipientUid: 'alice',
          status: RelationshipStatus.pending,
        ),
        blockedByMe: false,
      ),
      FriendRelationshipState.incomingPending,
    );

    expect(
      FriendsRules.relationshipStateFor(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'bob',
          recipientUid: 'alice',
          status: RelationshipStatus.accepted,
        ),
        blockedByMe: false,
      ),
      FriendRelationshipState.friends,
    );

    for (final status in [
      RelationshipStatus.declined,
      RelationshipStatus.cancelled,
      RelationshipStatus.removed,
    ]) {
      expect(
        FriendsRules.relationshipStateFor(
          currentUid: 'alice',
          targetUid: 'bob',
          relationship: makeRelationship(
            requesterUid: 'alice',
            recipientUid: 'bob',
            status: status,
          ),
          blockedByMe: false,
        ),
        FriendRelationshipState.none,
      );
    }
  });

  test('canSendRequest prevents self, duplicate, existing friend, and blocked requests', () {
    expect(
      FriendsRules.canSendRequest(
        currentUid: 'alice',
        targetUid: 'alice',
        relationship: null,
        blockedByMe: false,
      ),
      isFalse,
    );

    expect(
      FriendsRules.canSendRequest(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'alice',
          recipientUid: 'bob',
          status: RelationshipStatus.pending,
        ),
        blockedByMe: false,
      ),
      isFalse,
    );

    expect(
      FriendsRules.canSendRequest(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'bob',
          recipientUid: 'alice',
          status: RelationshipStatus.pending,
        ),
        blockedByMe: false,
      ),
      isFalse,
    );

    expect(
      FriendsRules.canSendRequest(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'alice',
          recipientUid: 'bob',
          status: RelationshipStatus.accepted,
        ),
        blockedByMe: false,
      ),
      isFalse,
    );

    expect(
      FriendsRules.canSendRequest(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: null,
        blockedByMe: true,
      ),
      isFalse,
    );

    expect(
      FriendsRules.canSendRequest(
        currentUid: 'alice',
        targetUid: 'bob',
        relationship: makeRelationship(
          requesterUid: 'alice',
          recipientUid: 'bob',
          status: RelationshipStatus.removed,
        ),
        blockedByMe: false,
      ),
      isTrue,
    );
  });
}
