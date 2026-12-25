import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/chat/chat_model.dart';
import 'package:uygulama_projesi/features/chat/chat_page.dart';
import 'package:uygulama_projesi/features/chat/chat_widgets.dart';
import 'package:uygulama_projesi/features/chat/new_chat_sheet.dart';
import 'package:uygulama_projesi/features/chat/presence_model.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/profile/user_profile_page.dart';

void main() {
  final baseNow = DateTime(2026, 5, 10, 14, 30);
  const bob = ProfileRecord(
    uid: 'bob',
    displayName: 'Bob',
    username: 'bob_dev',
  );

  test('PresenceEvaluator enforces 2-minute online window and Turkish last-seen format', () {
    expect(PresenceEvaluator.isEffectivelyOnline(null, now: baseNow), isFalse);
    expect(PresenceEvaluator.formatStatus(null, now: baseNow), isNull);

    final online = PresenceRecord(
      uid: 'bob',
      isOnline: true,
      lastSeenAt: baseNow.subtract(const Duration(seconds: 90)),
    );
    expect(PresenceEvaluator.isEffectivelyOnline(online, now: baseNow), isTrue);
    expect(PresenceEvaluator.formatStatus(online, now: baseNow), 'Çevrimiçi');

    // Stale isOnline flag (>2 min) must render offline + last seen.
    final staleOnline = PresenceRecord(
      uid: 'bob',
      isOnline: true,
      lastSeenAt: baseNow.subtract(const Duration(minutes: 3)),
    );
    expect(
      PresenceEvaluator.isEffectivelyOnline(staleOnline, now: baseNow),
      isFalse,
    );
    expect(
      PresenceEvaluator.formatStatus(staleOnline, now: baseNow),
      'Son görülme: 14:27',
    );

    final yesterday = PresenceRecord(
      uid: 'bob',
      isOnline: false,
      lastSeenAt: DateTime(2026, 5, 9, 21, 5),
    );
    expect(
      PresenceEvaluator.formatStatus(yesterday, now: baseNow),
      'Son görülme: Dün 21:05',
    );

    final older = PresenceRecord(
      uid: 'bob',
      isOnline: false,
      lastSeenAt: DateTime(2026, 5, 2, 8, 12),
    );
    expect(
      PresenceEvaluator.formatStatus(older, now: baseNow),
      'Son görülme: 02.05 08:12',
    );
  });

  test('ChatThreadRecord.hasUnreadFor and ChatTypingRecord.isActive behave accurately', () {
    final unreadThread = ChatThreadRecord(
      path: 'directConversations/alice/threads/bob',
      firstUid: 'alice',
      secondUid: 'bob',
      memberUids: const ['alice', 'bob'],
      createdByUid: 'alice',
      lastMessageSenderUid: 'bob',
      lastMessageAt: baseNow,
      lastReadAt: {'alice': baseNow.subtract(const Duration(minutes: 1))},
    );
    expect(unreadThread.hasUnreadFor('alice'), isTrue);
    expect(unreadThread.hasUnreadFor('bob'), isFalse);

    final freshTyping = ChatTypingRecord(
      isTyping: true,
      updatedAt: baseNow.subtract(const Duration(seconds: 2)),
    );
    final staleTyping = ChatTypingRecord(
      isTyping: true,
      updatedAt: baseNow.subtract(const Duration(seconds: 10)),
    );
    expect(freshTyping.isActive(now: baseNow), isTrue);
    expect(staleTyping.isActive(now: baseNow), isFalse);
  });

  testWidgets('TypingIndicatorDots animates only while active is true', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TypingIndicatorDots(active: false))),
    );
    final inactiveState = tester.state<TypingIndicatorDotsState>(
      find.byType(TypingIndicatorDots),
    );
    expect(inactiveState.isAnimating, isFalse);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TypingIndicatorDots(active: true))),
    );
    final activeState = tester.state<TypingIndicatorDotsState>(
      find.byType(TypingIndicatorDots),
    );
    expect(activeState.isAnimating, isTrue);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TypingIndicatorDots(active: false))),
    );
    expect(activeState.isAnimating, isFalse);
  });

  testWidgets('ChatPage shows live presence/typing, enforces double-send lock, and supports edit/delete', (
    tester,
  ) async {
    final chatRepo = _FakeChatRepository();
    final presenceRepo = _FakePresenceRepository(
      initial: PresenceRecord(
        uid: 'bob',
        isOnline: true,
        lastSeenAt: baseNow.subtract(const Duration(seconds: 20)),
      ),
    );
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          currentUid: 'alice',
          peer: bob,
          chatRepository: chatRepo,
          presenceRepository: presenceRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Çevrimiçi'), findsOneWidget);
    expect(find.byKey(const Key('chat-empty-state')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    // Peer typing shows live subtitle and active dots.
    chatRepo.emitTyping(
      ChatTypingRecord(
        isTyping: true,
        updatedAt: baseNow.subtract(const Duration(seconds: 1)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('yazıyor...'), findsOneWidget);
    expect(find.byKey(const Key('chat-typing-indicator')), findsOneWidget);

    // Clear peer typing so pumpAndSettle won't wait on infinite indicator dots.
    chatRepo.emitTyping(const ChatTypingRecord(isTyping: false));
    await tester.pumpAndSettle();
    expect(find.text('Çevrimiçi'), findsOneWidget);

    // Send message with in-flight double-send lock.
    final sendCompleter = Completer<void>();
    chatRepo.nextSendCompleter = sendCompleter;
    await tester.enterText(
      find.byKey(const Key('chat-message-input')),
      'Merhaba Bob',
    );
    await tester.tap(find.byKey(const Key('chat-send-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send-button')));
    await tester.pump();
    expect(chatRepo.sentTexts, ['Merhaba Bob']);

    sendCompleter.complete();
    await tester.pumpAndSettle();
    expect(find.text('Merhaba Bob'), findsOneWidget);

    // Long press own message shows Copy, Edit, Delete actions.
    await tester.longPress(find.text('Merhaba Bob'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('message-action-copy')), findsOneWidget);
    expect(find.byKey(const Key('message-action-edit')), findsOneWidget);
    expect(find.byKey(const Key('message-action-delete')), findsOneWidget);
  });

  testWidgets('NewChatFriendPickerSheet lists only accepted friends and shows empty state', (
    tester,
  ) async {
    final emptyFriends = _FakeFriendsPickerSource(friends: const []);
    final chatRepo = _FakeChatRepository();
    final presenceRepo = _FakePresenceRepository();
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NewChatFriendPickerSheet(
            currentUid: 'alice',
            friendsRepository: emptyFriends,
            chatRepository: chatRepo,
            presenceRepository: presenceRepo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-chat-empty-friends')), findsOneWidget);

    final withFriends = _FakeFriendsPickerSource(
      friends: const [
        FriendPerson(profile: bob, state: FriendRelationshipState.friends),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NewChatFriendPickerSheet(
            currentUid: 'alice',
            friendsRepository: withFriends,
            chatRepository: chatRepo,
            presenceRepository: presenceRepo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-chat-empty-friends')), findsNothing);
    expect(find.byKey(const Key('new-chat-select-bob')), findsOneWidget);
  });

  testWidgets('ChatPage AppBar fits 360px, call buttons show upcoming notice, and header opens UserProfilePage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final chatRepo = _FakeChatRepository();
    final presenceRepo = _FakePresenceRepository(
      initial: PresenceRecord(
        uid: 'bob',
        isOnline: true,
        lastSeenAt: baseNow.subtract(const Duration(seconds: 25)),
      ),
    );
    final friendsRepo = _FakeFriendsPickerSource(
      friends: const [
        FriendPerson(profile: bob, state: FriendRelationshipState.friends),
      ],
    );
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);

    const longNamePeer = ProfileRecord(
      uid: 'bob',
      displayName: 'Çok Uzun İsimli Kullanıcı',
      username: 'bob_dev',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          currentUid: 'alice',
          peer: longNamePeer,
          chatRepository: chatRepo,
          presenceRepository: presenceRepo,
          friendsRepository: friendsRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('chat-voice-call-button')), findsOneWidget);
    expect(find.byKey(const Key('chat-video-call-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat-voice-call-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Sesli arama bir sonraki güncellemede aktif olacak.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('chat-video-call-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Görüntülü arama bir sonraki güncellemede aktif olacak.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('chat-peer-profile-button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(UserProfilePage), findsOneWidget);
    expect(find.byKey(const Key('profile-report-button')), findsOneWidget);
  });
}

class _FakePresenceRepository implements PresenceDataSource {
  _FakePresenceRepository({PresenceRecord? initial}) : _current = initial;

  final PresenceRecord? _current;
  final _controller = StreamController<PresenceRecord?>.broadcast();

  Future<void> dispose() => _controller.close();

  @override
  Stream<PresenceRecord?> watchPresence(String uid) async* {
    yield _current;
    yield* _controller.stream;
  }

  @override
  Future<void> setOnline(String uid) async {}

  @override
  Future<void> setOffline(String uid) async {}
}

class _FakeChatRepository implements ChatDataSource {
  final _messagesController =
      StreamController<List<ChatMessageRecord>>.broadcast();
  final _typingController = StreamController<ChatTypingRecord?>.broadcast();
  final List<ChatMessageRecord> _messages = <ChatMessageRecord>[];
  final List<String> sentTexts = <String>[];
  Completer<void>? nextSendCompleter;

  void emitTyping(ChatTypingRecord record) => _typingController.add(record);

  Future<void> dispose() async {
    await _messagesController.close();
    await _typingController.close();
  }

  @override
  void clearCache() {}

  @override
  Stream<List<ChatThreadPreview>> watchThreads(String uid) =>
      Stream<List<ChatThreadPreview>>.value(const <ChatThreadPreview>[]);

  @override
  Future<void> verifyCanMessage({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Future<ChatThreadRecord> getOrCreateThread({
    required String currentUid,
    required String peerUid,
  }) async => ChatThreadRecord(
    path: 'directConversations/$currentUid/threads/$peerUid',
    firstUid: currentUid,
    secondUid: peerUid,
    memberUids: [currentUid, peerUid],
    createdByUid: currentUid,
  );

  @override
  Stream<List<ChatMessageRecord>> watchMessages({
    required String currentUid,
    required String peerUid,
    int limit = ChatFormatting.liveMessageLimit,
  }) async* {
    yield List<ChatMessageRecord>.unmodifiable(_messages);
    yield* _messagesController.stream;
  }

  @override
  Future<List<ChatMessageRecord>> loadOlderMessages({
    required String currentUid,
    required String peerUid,
    required ChatMessageRecord before,
    int limit = ChatFormatting.liveMessageLimit,
  }) async => const <ChatMessageRecord>[];

  @override
  Future<void> sendMessage({
    required String currentUid,
    required String peerUid,
    required String text,
  }) async {
    sentTexts.add(text);
    final pending = nextSendCompleter;
    nextSendCompleter = null;
    if (pending != null) {
      await pending.future;
    }
    _messages.insert(
      0,
      ChatMessageRecord(
        id: 'm-${_messages.length + 1}',
        senderUid: currentUid,
        text: text,
        createdAt: DateTime(2026, 5, 10, 14, 30),
      ),
    );
    _messagesController.add(List<ChatMessageRecord>.unmodifiable(_messages));
  }

  @override
  Future<void> editMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
    required String text,
  }) async {}

  @override
  Future<void> deleteMessage({
    required String currentUid,
    required String peerUid,
    required String messageId,
  }) async {}

  @override
  Future<void> markThreadRead({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Stream<ChatTypingRecord?> watchTyping({
    required String currentUid,
    required String peerUid,
  }) => _typingController.stream;

  @override
  Future<void> setTyping({
    required String currentUid,
    required String peerUid,
    required bool isTyping,
  }) async {}
}

class _FakeFriendsPickerSource implements FriendsDataSource {
  _FakeFriendsPickerSource({required this.friends});

  final List<FriendPerson> friends;

  @override
  void clearCache() {}

  @override
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  }) async => FriendsSnapshot(friends: friends);

  @override
  Future<int> loadIncomingCount(String uid) async => 0;

  @override
  Future<FriendPerson?> searchByUsername({
    required String currentUid,
    required String rawTag,
  }) async => null;

  @override
  Future<void> sendRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> acceptRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> declineRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> cancelRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> removeFriend({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {}
}
