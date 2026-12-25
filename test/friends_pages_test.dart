import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/friends/friends_pages.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

void main() {
  const alice = ProfileRecord(
    uid: 'alice',
    displayName: 'Alice',
    username: 'alice_dev',
  );
  const bob = ProfileRecord(
    uid: 'bob',
    displayName: 'Bob',
    username: 'bob_dev',
  );
  const cara = ProfileRecord(
    uid: 'cara',
    displayName: 'Cara',
    username: 'cara_dev',
  );
  const dave = ProfileRecord(
    uid: 'dave',
    displayName: 'Dave',
    username: 'dave_dev',
  );
  const erin = ProfileRecord(
    uid: 'erin',
    displayName: 'Erin',
    username: 'erin_dev',
  );

  testWidgets('notifications page accepts/declines incoming requests and shows empty state', (
    tester,
  ) async {
    final repo = _FakeFriendsRepository(
      incoming: const [
        FriendPerson(
          profile: bob,
          state: FriendRelationshipState.incomingPending,
        ),
        FriendPerson(
          profile: cara,
          state: FriendRelationshipState.incomingPending,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(uid: 'alice', repository: repo),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('@bob_dev'), findsOneWidget);
    expect(find.text('Cara'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification-accept-bob')));
    await tester.pumpAndSettle();
    expect(repo.acceptedUids, ['bob']);
    expect(find.text('Bob'), findsNothing);
    expect(find.text('Cara'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification-decline-cara')));
    await tester.pumpAndSettle();
    expect(repo.declinedUids, ['cara']);
    expect(find.byKey(const Key('notifications-empty-state')), findsOneWidget);
    expect(find.text('Yeni bildirim yok'), findsOneWidget);
  });

  testWidgets('friends search runs only on Ara press and renders all relationship states', (
    tester,
  ) async {
    final repo = _FakeFriendsRepository(
      searchable: const {
        'dave_dev': FriendPerson(
          profile: dave,
          state: FriendRelationshipState.none,
        ),
        'bob_dev': FriendPerson(
          profile: bob,
          state: FriendRelationshipState.outgoingPending,
        ),
        'cara_dev': FriendPerson(
          profile: cara,
          state: FriendRelationshipState.incomingPending,
        ),
        'erin_dev': FriendPerson(
          profile: erin,
          state: FriendRelationshipState.friends,
        ),
        'alice_dev': FriendPerson(
          profile: alice,
          state: FriendRelationshipState.self,
        ),
      },
      suggestions: const [
        FriendPerson(profile: dave, state: FriendRelationshipState.none),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FriendsPage(uid: 'alice', repository: repo, initialTabIndex: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const Key('suggestion-item-dave')), findsOneWidget);

    final searchField = find.byKey(const Key('friends-search-input'));
    await tester.enterText(searchField, '@Dave_Dev');
    await tester.pump();
    // Search must NOT fire per keystroke.
    expect(repo.searchCalls, isEmpty);

    await tester.tap(find.byKey(const Key('friends-search-button')));
    await tester.pumpAndSettle();
    expect(repo.searchCalls, ['dave_dev']);
    expect(find.byKey(const Key('search-result-dave')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('search-result-dave')),
        matching: find.text('Ekle'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('search-result-dave')),
        matching: find.byKey(const Key('add-friend-action-dave')),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.sentUids, ['dave']);
    expect(find.text('İstek gönderildi'), findsOneWidget);

    await tester.enterText(searchField, 'cara_dev');
    await tester.tap(find.byKey(const Key('friends-search-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('incoming-accept-cara')), findsOneWidget);
    expect(find.byKey(const Key('incoming-decline-cara')), findsOneWidget);

    await tester.enterText(searchField, 'erin_dev');
    await tester.tap(find.byKey(const Key('friends-search-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('status-friends-erin')), findsOneWidget);

    await tester.enterText(searchField, 'alice_dev');
    await tester.tap(find.byKey(const Key('friends-search-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('status-self-alice')), findsOneWidget);
  });

  testWidgets('friends tab supports confirm remove/block, unblock, and outgoing cancel', (
    tester,
  ) async {
    final repo = _FakeFriendsRepository(
      friends: const [
        FriendPerson(profile: bob, state: FriendRelationshipState.friends),
        FriendPerson(profile: cara, state: FriendRelationshipState.friends),
      ],
      outgoing: const [
        FriendPerson(
          profile: dave,
          state: FriendRelationshipState.outgoingPending,
        ),
      ],
      blocked: const [
        FriendPerson(
          profile: erin,
          state: FriendRelationshipState.blockedByMe,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FriendsPage(uid: 'alice', repository: repo, initialTabIndex: 0),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('friend-message-bob')), findsOneWidget);
    expect(find.byKey(const Key('friend-message-cara')), findsOneWidget);

    // Confirm remove friend.
    await tester.tap(find.byKey(const Key('friend-remove-bob')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-remove-friend-button')));
    await tester.pumpAndSettle();
    expect(repo.removedUids, ['bob']);
    expect(find.byKey(const Key('friend-item-bob')), findsNothing);

    // Confirm block friend.
    await tester.tap(find.byKey(const Key('friend-block-cara')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-block-user-button')));
    await tester.pumpAndSettle();
    expect(repo.blockedUids, ['cara']);
    expect(find.byKey(const Key('friend-item-cara')), findsNothing);

    // Expand blocked section and unblock Erin.
    await tester.tap(find.byKey(const Key('toggle-blocked-section')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-item-erin')), findsOneWidget);
    await tester.tap(find.byKey(const Key('unblock-button-erin')));
    await tester.pumpAndSettle();
    expect(repo.unblockedUids, ['erin']);
    expect(find.byKey(const Key('blocked-item-erin')), findsNothing);

    // Switch to Outgoing tab and cancel Dave's request.
    await tester.tap(find.byKey(const Key('friends-tab-outgoing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('outgoing-item-dave')), findsOneWidget);
    await tester.tap(find.byKey(const Key('outgoing-cancel-dave')));
    await tester.pumpAndSettle();
    expect(repo.cancelledUids, ['dave']);
    expect(find.byKey(const Key('outgoing-empty-state')), findsOneWidget);
  });

  testWidgets('search and add friend surface diagnostic error codes instead of swallowing failures', (
    tester,
  ) async {
    final repo = _FakeFriendsRepository(
      suggestions: const [
        FriendPerson(profile: bob, state: FriendRelationshipState.none),
      ],
      searchException: const FriendsOperationException(
        'Sunucu dizini veya işlem ön koşulu henüz hazır değil.',
        code: 'failed-precondition',
      ),
      sendException: const FriendsOperationException(
        'Bu işlem gerçekleştirilemiyor. Gizlilik veya engel ayarlarını kontrol edin.',
        code: 'permission-denied',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FriendsPage(uid: 'alice', repository: repo, initialTabIndex: 1),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('friends-search-input')), '@bob_dev');
    await tester.tap(find.byKey(const Key('friends-search-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('friends-search-error')), findsOneWidget);
    expect(find.textContaining('failed-precondition'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add-friend-action-bob')));
    await tester.pumpAndSettle();
    expect(find.textContaining('permission-denied'), findsOneWidget);
  });

  testWidgets('per-UID in-flight lock blocks double tap while keeping other rows interactive', (
    tester,
  ) async {
    final bobCompleter = Completer<void>();
    final repo = _FakeFriendsRepository(
      suggestions: const [
        FriendPerson(profile: bob, state: FriendRelationshipState.none),
        FriendPerson(profile: cara, state: FriendRelationshipState.none),
      ],
      sendCompleters: {'bob': bobCompleter},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FriendsPage(uid: 'alice', repository: repo, initialTabIndex: 1),
      ),
    );
    await tester.pumpAndSettle();

    final bobButton = find.byKey(const Key('add-friend-action-bob'));
    final caraButton = find.byKey(const Key('add-friend-action-cara'));

    // First tap locks Bob's row and displays an inline progress indicator.
    await tester.tap(bobButton);
    await tester.pump();
    expect(
      find.descendant(
        of: bobButton,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );

    // Double tapping Bob while in-flight must not trigger a second request.
    await tester.tap(bobButton);
    await tester.pump();
    expect(repo.sentUids, ['bob']);

    // Cara remains interactive while Bob is in-flight.
    await tester.tap(caraButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(repo.sentUids, ['bob', 'cara']);

    bobCompleter.complete();
    await tester.pumpAndSettle();
    expect(repo.loadOverviewCalls, 1);
  });

  testWidgets('cross-request conflict transitions Ekle into Kabul Et / Reddet and syncs incoming badge', (
    tester,
  ) async {
    final reportedCounts = <int>[];
    final repo = _FakeFriendsRepository(
      suggestions: const [
        FriendPerson(profile: bob, state: FriendRelationshipState.none),
      ],
      sendException: const FriendRequestConflictException(
        state: FriendRelationshipState.incomingPending,
        message: 'Bu kullanıcı size zaten istek gönderdi.',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FriendsPage(
          uid: 'alice',
          repository: repo,
          initialTabIndex: 1,
          onIncomingCountChanged: reportedCounts.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reportedCounts.last, 0);

    await tester.tap(find.byKey(const Key('add-friend-action-bob')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('incoming-accept-bob')), findsOneWidget);
    expect(find.byKey(const Key('incoming-decline-bob')), findsOneWidget);
    expect(reportedCounts.last, 1);
    expect(repo.loadOverviewCalls, 1);
  });

  testWidgets('empty and short search queries show warnings without firing Firestore search', (
    tester,
  ) async {
    final repo = _FakeFriendsRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: FriendsPage(uid: 'alice', repository: repo, initialTabIndex: 1),
      ),
    );
    await tester.pumpAndSettle();

    final searchField = find.byKey(const Key('friends-search-input'));
    final searchButton = find.byKey(const Key('friends-search-button'));

    await tester.tap(searchButton);
    await tester.pumpAndSettle();
    expect(find.text('Lütfen aramak için bir kullanıcı adı girin.'), findsOneWidget);
    expect(repo.searchCalls, isEmpty);

    await tester.enterText(searchField, '@@ab');
    await tester.tap(searchButton);
    await tester.pumpAndSettle();
    expect(find.text('Kullanıcı adı en az 3 karakter olmalıdır.'), findsOneWidget);
    expect(repo.searchCalls, isEmpty);
  });

  testWidgets('actions update local state and badge without extra loadOverview calls, and fallback profile renders safely', (
    tester,
  ) async {
    final reportedCounts = <int>[];
    final repo = _FakeFriendsRepository(
      incoming: const [
        FriendPerson(
          profile: ProfileRecord(uid: 'ghost', displayName: ''),
          state: FriendRelationshipState.incomingPending,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          uid: 'alice',
          repository: repo,
          onIncomingCountChanged: reportedCounts.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(repo.loadOverviewCalls, 1);
    expect(reportedCounts.last, 1);
    expect(find.text('Kullanıcı'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification-accept-ghost')));
    await tester.pumpAndSettle();

    expect(repo.acceptedUids, ['ghost']);
    expect(repo.loadOverviewCalls, 1);
    expect(reportedCounts.last, 0);
    expect(find.byKey(const Key('notifications-empty-state')), findsOneWidget);
  });
}

class _FakeFriendsRepository implements FriendsDataSource {
  _FakeFriendsRepository({
    List<FriendPerson>? friends,
    List<FriendPerson>? incoming,
    List<FriendPerson>? outgoing,
    List<FriendPerson>? blocked,
    List<FriendPerson>? suggestions,
    Map<String, FriendPerson>? searchable,
    this.searchException,
    this.sendException,
    Map<String, Completer<void>>? sendCompleters,
  }) : _friends = List<FriendPerson>.of(friends ?? const []),
       _incoming = List<FriendPerson>.of(incoming ?? const []),
       _outgoing = List<FriendPerson>.of(outgoing ?? const []),
       _blocked = List<FriendPerson>.of(blocked ?? const []),
       _suggestions = List<FriendPerson>.of(suggestions ?? const []),
       _searchable = Map<String, FriendPerson>.of(searchable ?? const {}),
       _sendCompleters = Map<String, Completer<void>>.of(
         sendCompleters ?? const {},
       );

  final List<FriendPerson> _friends;
  final List<FriendPerson> _incoming;
  final List<FriendPerson> _outgoing;
  final List<FriendPerson> _blocked;
  final List<FriendPerson> _suggestions;
  final Map<String, FriendPerson> _searchable;
  final Map<String, Completer<void>> _sendCompleters;
  final Object? searchException;
  final Object? sendException;

  int loadOverviewCalls = 0;
  int forceRefreshCalls = 0;
  int clearCacheCalls = 0;
  final searchCalls = <String>[];
  final sentUids = <String>[];
  final acceptedUids = <String>[];
  final declinedUids = <String>[];
  final cancelledUids = <String>[];
  final removedUids = <String>[];
  final blockedUids = <String>[];
  final unblockedUids = <String>[];

  @override
  void clearCache() {
    clearCacheCalls += 1;
  }

  @override
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  }) async {
    loadOverviewCalls += 1;
    if (forceRefresh) forceRefreshCalls += 1;
    return FriendsSnapshot(
      friends: List<FriendPerson>.unmodifiable(_friends),
      incoming: List<FriendPerson>.unmodifiable(_incoming),
      outgoing: List<FriendPerson>.unmodifiable(_outgoing),
      blocked: List<FriendPerson>.unmodifiable(_blocked),
      suggestions: List<FriendPerson>.unmodifiable(_suggestions),
    );
  }

  @override
  Future<int> loadIncomingCount(String uid) async => _incoming.length;

  @override
  Future<FriendPerson?> searchByUsername({
    required String currentUid,
    required String rawTag,
  }) async {
    final normalized = FriendsRules.normalizeSearchTag(rawTag);
    searchCalls.add(normalized);
    if (searchException != null) throw searchException!;
    return _searchable[normalized];
  }

  @override
  Future<void> sendRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    if (sendException != null) throw sendException!;
    sentUids.add(targetUid);
    final pending = _sendCompleters[targetUid];
    if (pending != null) {
      await pending.future;
    }
    final match = _suggestions.where((p) => p.uid == targetUid).toList();
    if (match.isNotEmpty) {
      _suggestions.removeWhere((p) => p.uid == targetUid);
      _outgoing.add(
        match.first.copyWith(state: FriendRelationshipState.outgoingPending),
      );
    }
    _searchable.updateAll((key, value) {
      if (value.uid == targetUid) {
        return value.copyWith(state: FriendRelationshipState.outgoingPending);
      }
      return value;
    });
  }

  @override
  Future<void> acceptRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    acceptedUids.add(targetUid);
    final item = _incoming.where((p) => p.uid == targetUid).toList();
    _incoming.removeWhere((p) => p.uid == targetUid);
    if (item.isNotEmpty) {
      _friends.add(item.first.copyWith(state: FriendRelationshipState.friends));
    }
  }

  @override
  Future<void> declineRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    declinedUids.add(targetUid);
    _incoming.removeWhere((p) => p.uid == targetUid);
  }

  @override
  Future<void> cancelRequest({
    required String currentUid,
    required String targetUid,
  }) async {
    cancelledUids.add(targetUid);
    _outgoing.removeWhere((p) => p.uid == targetUid);
  }

  @override
  Future<void> removeFriend({
    required String currentUid,
    required String targetUid,
  }) async {
    removedUids.add(targetUid);
    _friends.removeWhere((p) => p.uid == targetUid);
  }

  @override
  Future<void> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    blockedUids.add(targetUid);
    final item = _friends.where((p) => p.uid == targetUid).toList();
    _friends.removeWhere((p) => p.uid == targetUid);
    _incoming.removeWhere((p) => p.uid == targetUid);
    _outgoing.removeWhere((p) => p.uid == targetUid);
    if (item.isNotEmpty) {
      _blocked.add(
        item.first.copyWith(state: FriendRelationshipState.blockedByMe),
      );
    }
  }

  @override
  Future<void> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    unblockedUids.add(targetUid);
    _blocked.removeWhere((p) => p.uid == targetUid);
  }
}
