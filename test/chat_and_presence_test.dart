import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/calls/call_controller.dart';
import 'package:uygulama_projesi/features/calls/call_model.dart';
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
    expect(find.byKey(const Key('chat-back-button')), findsOneWidget);
    expect(find.byKey(const Key('chat-attach-button')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(Opacity), findsNothing);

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

  testWidgets('MessageBubble and ChatPage render real single/double receipt ticks without fake state', (
    tester,
  ) async {
    final sentAt = DateTime(2026, 5, 10, 14, 28);
    final peerMsgAt = DateTime(2026, 5, 10, 14, 27);
    final readController = StreamController<DateTime?>.broadcast();
    final chatRepo = _FakeChatRepository(
      initialMessages: [
        ChatMessageRecord(
          id: 'm-mine',
          senderUid: 'alice',
          text: 'Hazır mısın?',
          createdAt: sentAt,
        ),
        ChatMessageRecord(
          id: 'm-peer',
          senderUid: 'bob',
          text: 'Selam!',
          createdAt: peerMsgAt,
        ),
      ],
    );
    final presenceRepo = _FakePresenceRepository();
    addTearDown(readController.close);
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          currentUid: 'alice',
          peer: bob,
          chatRepository: chatRepo,
          presenceRepository: presenceRepo,
          peerLastReadAtStream: readController.stream,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Unread outgoing message -> single grey tick, incoming -> no ticks.
    expect(find.byKey(const Key('msg-sent-receipt-m-mine')), findsOneWidget);
    expect(find.byKey(const Key('msg-read-receipt-m-mine')), findsNothing);
    expect(find.byKey(const Key('msg-sent-receipt-m-peer')), findsNothing);
    expect(find.byKey(const Key('msg-read-receipt-m-peer')), findsNothing);

    // Peer read timestamp BEFORE message createdAt must stay single tick.
    readController.add(sentAt.subtract(const Duration(seconds: 5)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('msg-sent-receipt-m-mine')), findsOneWidget);
    expect(find.byKey(const Key('msg-read-receipt-m-mine')), findsNothing);

    // Peer read timestamp >= message createdAt upgrades to cyan double tick.
    readController.add(sentAt);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('msg-sent-receipt-m-mine')), findsNothing);
    expect(find.byKey(const Key('msg-read-receipt-m-mine')), findsOneWidget);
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

  testWidgets('ChatPage AppBar fits 360px, call buttons start audio/video calls, and header opens UserProfilePage', (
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
    final callSignaling = _ChatTestCallSignaling();
    final callController = CallController(
      signaling: callSignaling,
      permissions: const _ChatTestCallPermissions(),
      mediaEngineFactory: _ChatTestCallEngine.new,
      clock: () => baseNow,
    )..bindUser('alice');
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);
    addTearDown(callController.dispose);
    addTearDown(callSignaling.dispose);

    const longNamePeer = ProfileRecord(
      uid: 'bob',
      displayName: 'Çok Uzun İsimli Kullanıcı',
      username: 'bob_dev',
    );

    await tester.pumpWidget(
      CallScope(
        controller: callController,
        child: MaterialApp(
          home: ChatPage(
            currentUid: 'alice',
            peer: longNamePeer,
            chatRepository: chatRepo,
            presenceRepository: presenceRepo,
            friendsRepository: friendsRepo,
            nowProvider: () => baseNow,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('chat-back-button')), findsOneWidget);
    expect(find.byKey(const Key('chat-voice-call-button')), findsOneWidget);
    expect(find.byKey(const Key('chat-video-call-button')), findsOneWidget);
    expect(find.byKey(const Key('chat-attach-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat-attach-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('photo-composer-sheet')), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const Key('photo-composer-sheet'))),
    ).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chat-voice-call-button')));
    // Bounded pumps: an outgoing call keeps 1s timers alive, so
    // pumpAndSettle would never settle here.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(callSignaling.createdTypes, [CallType.audio]);
    expect(callController.phase, CallPhase.outgoing);
    await callController.endCall();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const Key('chat-video-call-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(callSignaling.createdTypes, [CallType.audio, CallType.video]);
    expect(callController.phase, CallPhase.outgoing);
    await callController.endCall();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const Key('chat-peer-profile-button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(UserProfilePage), findsOneWidget);
    expect(find.byKey(const Key('profile-report-button')), findsOneWidget);
  });

  testWidgets('ChatPage tablet layout aligns profile next to back button and fits without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final chatRepo = _FakeChatRepository(
      initialMessages: [
        ChatMessageRecord(
          id: 'm1',
          senderUid: 'bob',
          text: 'Bu akşam maça giriyor muyuz?',
          createdAt: baseNow.subtract(const Duration(minutes: 4)),
        ),
        ChatMessageRecord(
          id: 'm2',
          senderUid: 'alice',
          text: 'Evet, 15 dakikaya hazırım.',
          createdAt: baseNow.subtract(const Duration(minutes: 3)),
        ),
      ],
    );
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

    expect(tester.takeException(), isNull);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(Opacity), findsNothing);

    final backRect = tester.getRect(find.byKey(const Key('chat-back-button')));
    final profileRect = tester.getRect(
      find.byKey(const Key('chat-peer-profile-button')),
    );
    final voiceRect = tester.getRect(
      find.byKey(const Key('chat-voice-call-button')),
    );

    // On tablet, profile header sits immediately beside back button (left-aligned).
    expect(profileRect.left - backRect.right, lessThan(40));
    expect(voiceRect.left - profileRect.right, greaterThan(200));

    // Composer pill stays centered with generous horizontal margins (maxWidth: 860).
    final inputRect = tester.getRect(
      find.byKey(const Key('chat-message-input')),
    );
    expect(inputRect.width, lessThan(860));
  });

  testWidgets('ChatPage supports DM retention/slowmode settings, pinning banner, and hides expired messages', (tester) async {
    final baseNow = DateTime(2026, 6, 1, 12, 0);
    final chatRepo = _FakeChatRepository(
      initialMessages: [
        ChatMessageRecord(
          id: 'expired-dm',
          senderUid: 'bob',
          text: 'Süresi dolmuş DM',
          createdAt: baseNow.subtract(const Duration(hours: 2)),
          expiresAt: baseNow.subtract(const Duration(minutes: 5)),
        ),
        ChatMessageRecord(
          id: 'active-dm',
          senderUid: 'bob',
          text: 'Kalıcı test mesajı',
          createdAt: baseNow.subtract(const Duration(minutes: 1)),
        ),
      ],
    );
    final presenceRepo = _FakePresenceRepository();
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          currentUid: 'alice',
          peer: const ProfileRecord(uid: 'bob', displayName: 'Bob'),
          chatRepository: chatRepo,
          presenceRepository: presenceRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kalıcı test mesajı'), findsOneWidget);
    expect(find.text('Süresi dolmuş DM'), findsNothing);

    // Open DM settings sheet and save 24h retention + 15s slowmode.
    await tester.tap(find.byKey(const Key('chat-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dm-retention-86400')));
    await tester.tap(find.byKey(const Key('dm-slowmode-15')));
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(chatRepo.lastRetentionSeconds, 86400);
    expect(chatRepo.lastSlowmodeSeconds, 15);

    // Long-press active message and pin it -> pinned banner appears.
    await tester.longPress(find.text('Kalıcı test mesajı'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('message-action-pin')));
    await tester.pumpAndSettle();
    expect(chatRepo.lastPinnedMessageId, 'active-dm');
    expect(find.byKey(const Key('chat-pinned-banner')), findsOneWidget);
  });

  testWidgets('ChatPage linkifies only http/https URLs, supports Shift+Enter/Enter with focus retained, and renders soft-deleted placeholder', (
    tester,
  ) async {
    final baseNow = DateTime(2026, 6, 1, 12, 0);
    final chatRepo = _FakeChatRepository(
      initialMessages: [
        ChatMessageRecord(
          id: 'link-msg',
          senderUid: 'alice',
          text: 'Aç: https://enano.app ama javascript:alert(1) link değil',
          createdAt: baseNow.subtract(const Duration(minutes: 3)),
        ),
        ChatMessageRecord(
          id: 'del-msg',
          senderUid: 'bob',
          text: 'Bu mesaj silindi',
          isDeleted: true,
          deletedAt: baseNow.subtract(const Duration(minutes: 2)),
          expiresAt: baseNow.add(const Duration(minutes: 58)),
          createdAt: baseNow.subtract(const Duration(minutes: 4)),
        ),
      ],
    );
    final presenceRepo = _FakePresenceRepository();
    addTearDown(chatRepo.dispose);
    addTearDown(presenceRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          currentUid: 'alice',
          peer: const ProfileRecord(uid: 'bob', displayName: 'Bob'),
          chatRepository: chatRepo,
          presenceRepository: presenceRepo,
          nowProvider: () => baseNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('msg-deleted-del-msg')), findsOneWidget);
    expect(find.text('Bu mesaj silindi'), findsOneWidget);
    expect(find.textContaining('https://enano.app'), findsOneWidget);

    // Long pressing deleted message does not open edit/pin/delete sheet.
    await tester.longPress(find.byKey(const Key('msg-deleted-del-msg')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('message-action-edit')), findsNothing);
    expect(find.byKey(const Key('message-action-delete')), findsNothing);

    // Shift+Enter inserts newline without sending; Enter sends and preserves focus.
    final inputFinder = find.byKey(const Key('chat-message-input'));
    await tester.tap(inputFinder);
    await tester.pump();
    await tester.enterText(inputFinder, 'Merhaba');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(chatRepo.sentTexts, isEmpty);

    await tester.enterText(inputFinder, 'Klavye Enter testi');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(chatRepo.sentTexts, contains('Klavye Enter testi'));
    final field = tester.widget<TextField>(inputFinder);
    expect(field.focusNode?.hasFocus, isTrue);
  });

  test('ChatFormatting.groupMessagesNewestFirst merges consecutive same-sender messages within 5 minutes', () {
    final day1 = DateTime(2026, 5, 10, 23, 58);
    final day2 = DateTime(2026, 5, 11, 0, 1);
    final m1 = ChatMessageRecord(
      id: 'm1',
      senderUid: 'alice',
      text: 'İlk',
      createdAt: DateTime(2026, 5, 10, 14, 0),
    );
    final m2 = ChatMessageRecord(
      id: 'm2',
      senderUid: 'alice',
      text: 'İkinci',
      createdAt: DateTime(2026, 5, 10, 14, 3),
    );
    final m3Deleted = ChatMessageRecord(
      id: 'm3',
      senderUid: 'alice',
      text: '',
      createdAt: DateTime(2026, 5, 10, 14, 4),
      isDeleted: true,
    );
    final m4 = ChatMessageRecord(
      id: 'm4',
      senderUid: 'alice',
      text: 'Silinenden sonra',
      createdAt: DateTime(2026, 5, 10, 14, 5),
    );
    final m5Peer = ChatMessageRecord(
      id: 'm5',
      senderUid: 'bob',
      text: 'Selam',
      createdAt: DateTime(2026, 5, 10, 14, 6),
    );
    final m6Later = ChatMessageRecord(
      id: 'm6',
      senderUid: 'bob',
      text: 'Geç mesaj',
      createdAt: DateTime(2026, 5, 10, 14, 15),
    );
    final m7Day1 = ChatMessageRecord(
      id: 'm7',
      senderUid: 'alice',
      text: 'Gece öncesi',
      createdAt: day1,
    );
    final m8Day2 = ChatMessageRecord(
      id: 'm8',
      senderUid: 'alice',
      text: 'Gece sonrası',
      createdAt: day2,
    );

    final newestFirst = <ChatMessageRecord>[
      m8Day2,
      m7Day1,
      m6Later,
      m5Peer,
      m4,
      m3Deleted,
      m2,
      m1,
    ];
    final groups = ChatFormatting.groupMessagesNewestFirst<ChatMessageRecord>(
      messagesNewestFirst: newestFirst,
      senderUidOf: (m) => m.senderUid,
      createdAtOf: (m) => m.createdAt,
      isDeletedOf: (m) => m.isDeleted,
      now: day2,
    );

    expect(groups.length, 7);
    expect(groups[0].map((m) => m.id).toList(), ['m8']);
    expect(groups[1].map((m) => m.id).toList(), ['m7']);
    expect(groups[2].map((m) => m.id).toList(), ['m6']);
    expect(groups[3].map((m) => m.id).toList(), ['m5']);
    expect(groups[4].map((m) => m.id).toList(), ['m4']);
    expect(groups[5].map((m) => m.id).toList(), ['m3']);
    // Chronological order inside merged group: oldest first, newest last.
    expect(groups[6].map((m) => m.id).toList(), ['m1', 'm2']);

    // Pending message merges with a recent message, not an old one.
    final nowRef = DateTime(2026, 5, 10, 14, 20);
    final recent = ChatMessageRecord(
      id: 'r1',
      senderUid: 'alice',
      text: 'Az önce',
      createdAt: nowRef.subtract(const Duration(seconds: 20)),
    );
    final pending = ChatMessageRecord(
      id: 'p1',
      senderUid: 'alice',
      text: 'Gönderiliyor',
    );
    final old = ChatMessageRecord(
      id: 'o1',
      senderUid: 'alice',
      text: 'Çok eski',
      createdAt: nowRef.subtract(const Duration(hours: 2)),
    );

    final recentGroups =
        ChatFormatting.groupMessagesNewestFirst<ChatMessageRecord>(
          messagesNewestFirst: [pending, recent, old],
          senderUidOf: (m) => m.senderUid,
          createdAtOf: (m) => m.createdAt,
          isDeletedOf: (m) => m.isDeleted,
          now: nowRef,
        );
    expect(recentGroups.length, 2);
    expect(recentGroups[0].map((m) => m.id).toList(), ['r1', 'p1']);
    expect(recentGroups[1].map((m) => m.id).toList(), ['o1']);
  });

  testWidgets('ChatPage stacks consecutive same-sender messages in one bubble and keeps separate times apart', (
    tester,
  ) async {
    final chatRepo = _FakeChatRepository(
      initialMessages: [
        ChatMessageRecord(
          id: 'g-old',
          senderUid: 'alice',
          text: 'Eski mesaj',
          createdAt: DateTime(2026, 5, 10, 14, 0),
        ),
        ChatMessageRecord(
          id: 'g-1',
          senderUid: 'alice',
          text: 'Üst satır',
          createdAt: DateTime(2026, 5, 10, 14, 20),
        ),
        ChatMessageRecord(
          id: 'g-2',
          senderUid: 'alice',
          text: 'Alt satır',
          createdAt: DateTime(2026, 5, 10, 14, 21),
        ),
      ].reversed.toList(),
    );
    final presenceRepo = _FakePresenceRepository();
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

    expect(find.byType(MessageBubble), findsNWidgets(2));
    expect(find.text('Eski mesaj'), findsOneWidget);
    expect(find.text('Üst satır'), findsOneWidget);
    expect(find.text('Alt satır'), findsOneWidget);

    await tester.longPress(find.text('Üst satır'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('message-action-edit')), findsOneWidget);
    expect(find.byKey(const Key('message-action-delete')), findsOneWidget);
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
  _FakeChatRepository({List<ChatMessageRecord>? initialMessages})
    : _messages = List<ChatMessageRecord>.of(
        initialMessages ?? const <ChatMessageRecord>[],
      );

  final _messagesController =
      StreamController<List<ChatMessageRecord>>.broadcast();
  final _typingController = StreamController<ChatTypingRecord?>.broadcast();
  final List<ChatMessageRecord> _messages;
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
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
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
        imageUrl: imageUrl,
        imageExpiresAt: imageExpiresAt,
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
  Future<void> hideThread({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Future<void> markThreadRead({
    required String currentUid,
    required String peerUid,
  }) async {}

  int lastSlowmodeSeconds = 0;
  int lastRetentionSeconds = 0;
  String? lastPinnedMessageId;

  @override
  Future<void> updateThreadSettings({
    required String currentUid,
    required String peerUid,
    required int slowmodeSeconds,
    required int retentionSeconds,
  }) async {
    lastSlowmodeSeconds = slowmodeSeconds;
    lastRetentionSeconds = retentionSeconds;
  }

  @override
  Future<void> togglePinMessage({
    required String currentUid,
    required String peerUid,
    ChatMessageRecord? message,
  }) async {
    lastPinnedMessageId = message?.id;
  }

  @override
  Future<int> purgeExpiredMessages({
    required String currentUid,
    required String peerUid,
  }) async => 0;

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

class _ChatTestCallPermissions implements CallPermissionService {
  const _ChatTestCallPermissions();

  @override
  Future<CallPermissionResult> ensureMicrophone() async =>
      const CallPermissionResult.ok();

  @override
  Future<CallPermissionResult> ensureCamera() async =>
      const CallPermissionResult.ok();
}

class _ChatTestCallSignaling implements CallSignalingDataSource {
  final List<CallType> createdTypes = <CallType>[];
  final _incomingController = StreamController<List<CallRecord>>.broadcast();
  final _callController = StreamController<CallRecord?>.broadcast();
  final _iceController =
      StreamController<List<CallIceCandidateData>>.broadcast();

  Future<void> dispose() async {
    await _incomingController.close();
    await _callController.close();
    await _iceController.close();
  }

  @override
  Stream<List<CallRecord>> watchIncomingCalls(String uid) =>
      _incomingController.stream;

  @override
  Stream<CallRecord?> watchCall(String callId) => _callController.stream;

  @override
  Future<CallRecord> createCall({
    required String callerUid,
    required String calleeUid,
    required CallType callType,
    required CallSessionDescription offer,
  }) async {
    createdTypes.add(callType);
    final members = <String>[callerUid, calleeUid]..sort();
    return CallRecord(
      id: 'call-${createdTypes.length}',
      memberUids: members,
      callerUid: callerUid,
      calleeUid: calleeUid,
      callType: callType,
      status: CallStatus.ringing,
      offer: offer,
    );
  }

  @override
  Future<void> updateStatus({
    required String callId,
    required CallStatus status,
    CallSessionDescription? answer,
  }) async {}

  @override
  Future<void> updateOffer({
    required String callId,
    required CallSessionDescription offer,
  }) async {}

  @override
  Future<void> updateRenegotiationOffer({
    required String callId,
    required CallSessionDescription offer,
    required int offerSeq,
    required String offerByUid,
  }) async {}

  @override
  Future<void> updateRenegotiationAnswer({
    required String callId,
    required CallSessionDescription answer,
    required int answerSeq,
    required String answerByUid,
  }) async {}

  @override
  Future<void> addIceCandidate({
    required String callId,
    required List<String> memberUids,
    required String senderUid,
    required bool isCaller,
    required CallIceCandidateData candidate,
  }) async {}

  @override
  Stream<List<CallIceCandidateData>> watchIceCandidates({
    required String callId,
    required String currentUid,
    required bool fromCaller,
  }) => _iceController.stream;

  @override
  Future<ProfileRecord> loadProfile(String uid) async =>
      ProfileRecord(uid: uid, displayName: 'Bob');
}

class _ChatTestCallEngine implements CallMediaEngine {
  @override
  bool get hasLocalVideo => false;

  @override
  bool get hasRemoteVideo => false;

  @override
  ValueChanged<CallIceCandidateData>? onLocalIceCandidate;

  @override
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;

  @override
  VoidCallback? onConnected;

  @override
  VoidCallback? onLocalMediaChanged;

  @override
  VoidCallback? onRemoteMediaChanged;

  @override
  VoidCallback? onDisconnected;

  @override
  Future<void> initialize({required bool enableVideo}) async {}

  @override
  Future<CallSessionDescription> createOffer() async =>
      const CallSessionDescription(type: 'offer', sdp: 'v=0\r\nfake-offer');

  @override
  Future<CallSessionDescription> acceptOfferAndCreateAnswer(
    CallSessionDescription offer,
  ) async =>
      const CallSessionDescription(type: 'answer', sdp: 'v=0\r\nfake-answer');

  @override
  Future<void> applyRemoteAnswer(CallSessionDescription answer) async {}

  @override
  Future<void> addRemoteIceCandidate(CallIceCandidateData candidate) async {}

  @override
  Future<void> setMicrophoneMuted(bool muted) async {}

  @override
  Future<void> setSpeakerphoneOn(bool speakerOn) async {}

  @override
  Future<bool> setCameraEnabled(bool enabled) async => enabled;

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> startScreenShare() async {}

  @override
  Future<void> stopScreenShare() async {}

  @override
  Future<CallConnectionQuality> sampleConnectionQuality() async =>
      CallConnectionQuality.good;

  @override
  Widget? buildLocalVideoView({bool mirror = true}) => null;

  @override
  Widget? buildRemoteVideoView() => null;

  @override
  Future<void> dispose() async {}
}
