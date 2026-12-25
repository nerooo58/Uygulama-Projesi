import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/friends/friends_repository.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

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

  test('normalizeSearchTag strips multiple leading @, whitespace, and lowercases', () {
    expect(FriendsRules.normalizeSearchTag('  @Ada_Dev  '), 'ada_dev');
    expect(FriendsRules.normalizeSearchTag('@@Babus  '), 'babus');
    expect(FriendsRules.normalizeSearchTag('  @  @Ada_Dev  '), 'ada_dev');
    expect(FriendsRules.normalizeSearchTag('@NEroo.9'), 'neroo.9');
    expect(FriendsRules.normalizeSearchTag('   '), '');
    expect(FriendsRules.normalizeSearchTag('@@@  '), '');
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

  test('FriendsOperationException formats diagnostic code without duplication', () {
    const plain = FriendsOperationException('Hata');
    expect(plain.diagnosticMessage, 'Hata');

    const withCode = FriendsOperationException(
      'Yetki reddedildi.',
      code: 'permission-denied',
    );
    expect(withCode.diagnosticMessage, 'Yetki reddedildi. (Kod: permission-denied)');

    const alreadyHasCode = FriendsOperationException(
      'Sunucu dizini hazır değil (Kod: failed-precondition)',
      code: 'failed-precondition',
    );
    expect(
      alreadyHasCode.diagnosticMessage,
      'Sunucu dizini hazır değil (Kod: failed-precondition)',
    );
  });

  test('FriendRequestConflictException preserves conflict state and message', () {
    final relationship = makeRelationship(
      requesterUid: 'bob',
      recipientUid: 'alice',
      status: RelationshipStatus.pending,
    );
    final conflict = FriendRequestConflictException(
      state: FriendRelationshipState.incomingPending,
      message: 'Bu kullanıcı size zaten istek gönderdi.',
      relationship: relationship,
    );
    expect(conflict.state, FriendRelationshipState.incomingPending);
    expect(conflict.relationship, relationship);
    expect(conflict.diagnosticMessage, 'Bu kullanıcı size zaten istek gönderdi.');
  });

  test('FriendsProfileCache enforces TTL, deduplicates in-flight loads, and clears cleanly', () async {
    var now = DateTime.utc(2026, 1, 1, 12, 0, 0);
    final cache = FriendsProfileCache(
      ttl: const Duration(seconds: 60),
      clock: () => now,
    );
    const alice = ProfileRecord(
      uid: 'alice',
      displayName: 'Alice',
      username: 'alice_dev',
    );
    const aliceUpdated = ProfileRecord(
      uid: 'alice',
      displayName: 'Alice New',
      username: 'alice_dev',
    );

    var loads = 0;
    final completer = Completer<ProfileRecord?>();
    final first = cache.getOrLoad('alice', () {
      loads += 1;
      return completer.future;
    });
    final second = cache.getOrLoad('alice', () async {
      loads += 1;
      return aliceUpdated;
    });
    expect(loads, 1);

    completer.complete(alice);
    expect((await first)?.displayName, 'Alice');
    expect((await second)?.displayName, 'Alice');

    // Within TTL: returns cached value without invoking loader.
    now = now.add(const Duration(seconds: 59));
    final cached = await cache.getOrLoad('alice', () async {
      loads += 1;
      return aliceUpdated;
    });
    expect(cached?.displayName, 'Alice');
    expect(loads, 1);

    // At TTL boundary: expires and fetches fresh profile.
    now = now.add(const Duration(seconds: 1));
    final refreshed = await cache.getOrLoad('alice', () async {
      loads += 1;
      return aliceUpdated;
    });
    expect(refreshed?.displayName, 'Alice New');
    expect(loads, 2);

    // forceRefresh bypasses fresh entry and removes stale entry if null returns.
    final clearedByNull = await cache.getOrLoad(
      'alice',
      () async {
        loads += 1;
        return null;
      },
      forceRefresh: true,
    );
    expect(clearedByNull, isNull);
    expect(cache.getFresh('alice'), isNull);
    expect(loads, 3);

    // Errors are not cached and clean up in-flight state for retry.
    await expectLater(
      cache.getOrLoad('bob', () async => throw StateError('boom')),
      throwsStateError,
    );
    final bob = await cache.getOrLoad(
      'bob',
      () async => const ProfileRecord(uid: 'bob', displayName: 'Bob'),
    );
    expect(bob?.displayName, 'Bob');

    // Explicit clear removes all entries.
    cache.clear();
    expect(cache.getFresh('bob'), isNull);
  });
}
