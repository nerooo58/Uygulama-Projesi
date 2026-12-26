import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/chat/chat_model.dart';
import 'package:uygulama_projesi/features/chat/presence_model.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/home/home_page.dart';
import 'package:uygulama_projesi/features/profile/profile_image.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/servers/server_model.dart';

void main() {
  Widget buildHome({
    required _FakeProfileDataSource repository,
    required Future<void> Function() onSignOut,
    _FakeFriendsDataSource? friendsRepository,
    _FakeChatDataSource? chatRepository,
    _FakePresenceDataSource? presenceRepository,
    _FakeServerDataSource? serverRepository,
    Future<String> Function()? versionLoader,
    DateTime Function()? nowProvider,
    Size size = const Size(412, 915),
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: HomePage(
        uid: 'user-1',
        version: '0.1.0',
        email: 'user@example.com',
        onSignOut: onSignOut,
        repository: repository,
        friendsRepository: friendsRepository ?? _FakeFriendsDataSource(),
        chatRepository: chatRepository ?? _FakeChatDataSource(),
        presenceRepository: presenceRepository ?? _FakePresenceDataSource(),
        serverRepository: serverRepository ?? _FakeServerDataSource(),
        versionLoader: versionLoader ?? () async => '1.2.3',
        nowProvider: nowProvider,
      ),
    ),
  );

  testWidgets('home top bar renders ENANO, circle actions, and no blur', (
    tester,
  ) async {
    final repository = _FakeProfileDataSource();
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      buildHome(repository: repository, onSignOut: () async {}),
    );
    await tester.pumpAndSettle();

    expect(find.text('ENANO'), findsOneWidget);
    expect(find.byKey(const Key('home-menu-button')), findsOneWidget);
    expect(find.byKey(const Key('home-new-chat-button')), findsOneWidget);
    expect(find.byKey(const Key('home-notifications-button')), findsOneWidget);
    expect(find.byKey(const Key('home-notifications-badge')), findsNothing);
    expect(find.byKey(const Key('home-add-friend-button')), findsOneWidget);
    expect(find.byKey(const Key('home-create-server-button')), findsOneWidget);
    expect(find.byKey(const Key('home-settings-button')), findsOneWidget);
    expect(find.byKey(const Key('home-chats-empty-state')), findsOneWidget);
    expect(find.text('Henüz sohbet yok'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.byKey(const Key('home-create-server-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-server-name-input')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('create-server-name-input')))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home-add-friend-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('friends-tab-add')), findsOneWidget);
  });

  testWidgets('notification bell badge reflects incoming count and opens NotificationsPage', (
    tester,
  ) async {
    final profileRepo = _FakeProfileDataSource();
    final friendsRepo = _FakeFriendsDataSource(incomingCount: 3);
    addTearDown(profileRepo.dispose);

    await tester.pumpWidget(
      buildHome(
        repository: profileRepo,
        friendsRepository: friendsRepo,
        onSignOut: () async {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-notifications-badge')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(friendsRepo.loadIncomingCountCalls, 1);

    await tester.tap(find.byKey(const Key('home-notifications-button')));
    await tester.pumpAndSettle();
    expect(find.text('Bildirimler'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification-accept-bob')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(friendsRepo.loadIncomingCountCalls, 1);
  });

  testWidgets('narrow 360px phone top bar fits menu, ENANO, and all 4 right buttons cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final profileRepo = _FakeProfileDataSource();
    addTearDown(profileRepo.dispose);

    await tester.pumpWidget(
      buildHome(
        repository: profileRepo,
        friendsRepository: _FakeFriendsDataSource(incomingCount: 1),
        onSignOut: () async {},
        size: const Size(360, 800),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('home-menu-button')), findsOneWidget);
    expect(find.byKey(const Key('home-new-chat-button')), findsOneWidget);
    expect(find.byKey(const Key('home-notifications-button')), findsOneWidget);
    expect(find.byKey(const Key('home-add-friend-button')), findsOneWidget);
    expect(find.byKey(const Key('home-create-server-button')), findsOneWidget);
    expect(find.text('ENANO'), findsOneWidget);
  });

  testWidgets('home renders WhatsApp-style DM list with real presence dot and unread badge', (
    tester,
  ) async {
    final now = DateTime(2026, 5, 10, 14, 30);
    final profileRepo = _FakeProfileDataSource();
    final chatRepo = _FakeChatDataSource(
      threads: [
        ChatThreadPreview(
          thread: ChatThreadRecord(
            path: 'directConversations/bob/threads/user-1',
            firstUid: 'bob',
            secondUid: 'user-1',
            memberUids: const ['bob', 'user-1'],
            createdByUid: 'bob',
            lastMessageText: 'Selam, nasılsın?',
            lastMessageSenderUid: 'bob',
            lastMessageAt: now.subtract(const Duration(minutes: 2)),
            updatedAt: now.subtract(const Duration(minutes: 2)),
          ),
          peer: const ProfileRecord(
            uid: 'bob',
            displayName: 'Bob',
            username: 'bob_dev',
          ),
        ),
      ],
    );
    final presenceRepo = _FakePresenceDataSource(
      byUid: {
        'bob': PresenceRecord(
          uid: 'bob',
          isOnline: true,
          lastSeenAt: now.subtract(const Duration(seconds: 30)),
        ),
      },
    );
    addTearDown(profileRepo.dispose);

    await tester.pumpWidget(
      buildHome(
        repository: profileRepo,
        chatRepository: chatRepo,
        presenceRepository: presenceRepo,
        nowProvider: () => now,
        onSignOut: () async {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-chats-list')), findsOneWidget);
    expect(find.byKey(const Key('chat-thread-bob')), findsOneWidget);
    expect(find.text('Selam, nasılsın?'), findsOneWidget);
    expect(find.byKey(const Key('chat-unread-badge-bob')), findsOneWidget);
    expect(find.byKey(const Key('presence-dot-online-bob')), findsOneWidget);
  });

  testWidgets(
    'drawer displays empty state, dynamic version, real profile, Yakında snackbars, and sign out',
    (tester) async {
      final repository = _FakeProfileDataSource(
        initialProfile: const ProfileRecord(
          uid: 'user-1',
          displayName: 'Kaan',
          username: 'kaan_gg',
          avatarCharacter: 'fox',
          avatarBackground: 'ocean',
          avatarPattern: 'rings',
          profileBadge: 'none',
        ),
      );
      final friendsRepo = _FakeFriendsDataSource();
      final chatRepo = _FakeChatDataSource();
      final presenceRepo = _FakePresenceDataSource();
      addTearDown(repository.dispose);
      var signOutCount = 0;
      await tester.pumpWidget(
        buildHome(
          repository: repository,
          friendsRepository: friendsRepo,
          chatRepository: chatRepo,
          presenceRepository: presenceRepo,
          onSignOut: () async => signOutCount += 1,
          versionLoader: () async => '2.4.0',
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-menu-button')));
      await tester.pumpAndSettle();

      expect(find.text('GEZİNTİ'), findsOneWidget);
      expect(find.text('Sohbetler'), findsOneWidget);
      expect(find.text('SUNUCULAR VE GRUPLAR'), findsOneWidget);
      expect(find.text('Henüz sunucu veya grup yok'), findsOneWidget);
      expect(find.text('PROFİL'), findsOneWidget);
      expect(find.text('Kaan'), findsOneWidget);
      expect(find.text('@kaan_gg'), findsOneWidget);
      expect(find.text('Profili düzenle'), findsOneWidget);
      expect(find.text('Sürüm 2.4.0'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      final avatar = tester.widget<ProfileAvatar>(
        find.byKey(const Key('drawer-profile-avatar')),
      );
      expect(avatar.character, 'fox');
      expect(avatar.circular, isTrue);

      await tester.tap(find.byKey(const Key('drawer-chats-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-chats-empty-state')), findsOneWidget);

      await tester.tap(find.byKey(const Key('home-menu-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer-sign-out-button')));
      await tester.pumpAndSettle();
      expect(signOutCount, 1);
      expect(friendsRepo.clearCacheCalls, 1);
      expect(chatRepo.clearCacheCalls, 1);
      expect(presenceRepo.offlineCalls, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'editing profile from drawer opens ProfileEditPage and refreshes immediately on return',
    (tester) async {
      final repository = _FakeProfileDataSource(
        initialProfile: const ProfileRecord(
          uid: 'user-1',
          displayName: 'Eski İsim',
          username: 'kaan_gg',
          avatarCharacter: 'astronaut',
          avatarBackground: 'violet',
          avatarPattern: 'solid',
          profileBadge: 'none',
        ),
      );
      addTearDown(repository.dispose);
      await tester.pumpWidget(
        buildHome(repository: repository, onSignOut: () async {}),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-menu-button')));
      await tester.pumpAndSettle();
      final editProfile = find.byKey(const Key('drawer-edit-profile-button'));
      await tester.ensureVisible(editProfile);
      await tester.tap(editProfile);
      await tester.pumpAndSettle();

      expect(find.text('Profili Düzenle'), findsOneWidget);
      final displayName = find.byKey(const Key('profile-display-name'));
      await tester.ensureVisible(displayName);
      await tester.enterText(displayName, 'Yeni İsim');
      await tester.pump();
      final save = find.byKey(const Key('profile-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(find.text('Değişiklikler başarıyla kaydedildi.'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-menu-button')));
      await tester.pumpAndSettle();
      expect(find.text('Yeni İsim'), findsOneWidget);
    },
  );

  testWidgets('tablet layout docks drawer beside workspace without menu button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakeProfileDataSource();
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      buildHome(
        repository: repository,
        onSignOut: () async {},
        size: const Size(1024, 768),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-menu-button')), findsNothing);
    expect(find.text('ENANO'), findsOneWidget);
    expect(find.text('Henüz sunucu veya grup yok'), findsOneWidget);
  });

  testWidgets('drawer displays server query error code with retry button and recovers when retried', (
    tester,
  ) async {
    final repository = _FakeProfileDataSource();
    final serverRepo = _FakeServerDataSource(
      failNextUserServersError: const ServerOperationException(
        'Sunucu listesi sorgusu için gerekli Firestore dizini henüz hazır değil.',
        code: 'failed-precondition',
      ),
      servers: const [
        ServerRecord(
          id: 'srv-alpha',
          ownerUid: 'user-1',
          name: 'Alpha Sunucusu',
          iconKey: 'controller',
          colorKey: 'cyan',
          memberCount: 2,
        ),
      ],
    );
    addTearDown(repository.dispose);
    addTearDown(serverRepo.dispose);

    await tester.pumpWidget(
      buildHome(
        repository: repository,
        serverRepository: serverRepo,
        onSignOut: () async {},
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home-menu-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('drawer-servers-error')), findsOneWidget);
    expect(find.textContaining('Kod: failed-precondition'), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawer-servers-retry-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('drawer-servers-error')), findsNothing);
    expect(find.text('Alpha Sunucusu'), findsOneWidget);
  });

  testWidgets('DM list supports per-user Sohbeti benden sil, restores on new message, and shows live yazıyor... indicator', (
    tester,
  ) async {
    final now = DateTime(2026, 6, 1, 12, 0, 0);
    final repository = _FakeProfileDataSource();
    final chatRepo = _FakeChatDataSource(
      threads: [
        ChatThreadPreview(
          thread: ChatThreadRecord(
            path: 'directConversations/bob/threads/user-1',
            firstUid: 'bob',
            secondUid: 'user-1',
            memberUids: const ['bob', 'user-1'],
            createdByUid: 'bob',
            lastMessageText: 'Son mesaj burada',
            lastMessageSenderUid: 'bob',
            lastMessageAt: now.subtract(const Duration(minutes: 2)),
          ),
          peer: const ProfileRecord(
            uid: 'bob',
            displayName: 'Bob',
            username: 'bob_dev',
          ),
        ),
      ],
    );
    addTearDown(repository.dispose);
    addTearDown(chatRepo.dispose);

    await tester.pumpWidget(
      buildHome(
        repository: repository,
        chatRepository: chatRepo,
        nowProvider: () => now,
        onSignOut: () async {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat-thread-bob')), findsOneWidget);
    expect(find.text('Son mesaj burada'), findsOneWidget);

    // Emit live typing for bob.
    chatRepo.emitTyping(
      'bob',
      ChatTypingRecord(
        isTyping: true,
        updatedAt: now.subtract(const Duration(seconds: 1)),
      ),
    );
    // Broadcast stream events are delivered asynchronously; a single pump
    // may run before the listener fires, so settle first.
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-thread-typing-bob')), findsOneWidget);
    expect(find.text('yazıyor...'), findsOneWidget);

    // Long press -> Sohbeti benden sil confirmation hides thread locally.
    await tester.longPress(find.byKey(const Key('chat-thread-bob')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hide-thread-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-hide-thread-button')));
    await tester.pumpAndSettle();

    expect(chatRepo.hiddenPeerUids, contains('bob'));
    expect(find.byKey(const Key('chat-thread-bob')), findsNothing);

    // New message after hiddenAt makes the DM reappear.
    chatRepo.emitThreads([
      ChatThreadPreview(
        thread: ChatThreadRecord(
          path: 'directConversations/bob/threads/user-1',
          firstUid: 'bob',
          secondUid: 'user-1',
          memberUids: const ['bob', 'user-1'],
          createdByUid: 'bob',
          lastMessageText: 'Yeni mesaj geldi',
          lastMessageSenderUid: 'bob',
          lastMessageAt: now.add(const Duration(seconds: 5)),
          hiddenAt: <String, DateTime>{'user-1': now},
        ),
        peer: const ProfileRecord(
          uid: 'bob',
          displayName: 'Bob',
          username: 'bob_dev',
        ),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-thread-bob')), findsOneWidget);
    expect(find.text('Yeni mesaj geldi'), findsOneWidget);
  });
}

class _FakeProfileDataSource implements ProfileDataSource {
  _FakeProfileDataSource({ProfileRecord? initialProfile})
    : _profile = initialProfile;

  final _controller = StreamController<ProfileRecord?>.broadcast();
  ProfileRecord? _profile;

  Future<void> dispose() => _controller.close();

  @override
  Stream<ProfileRecord?> watchProfile(String uid) async* {
    yield _profile;
    yield* _controller.stream;
  }

  @override
  Future<ProfileRecord?> getProfile(String uid) async => _profile;

  @override
  Future<ProfileSaveResult> saveProfile({
    required String uid,
    required String displayName,
    required String bio,
    required String? username,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
    String? photoUrl,
    String? bannerUrl,
    bool clearPhotoUrl = false,
    bool clearBannerUrl = false,
  }) async {
    final nextProfile = ProfileRecord(
      uid: uid,
      displayName: displayName.trim(),
      username: ProfileUsernamePolicy.normalize(username),
      bio: bio.trim(),
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: clearPhotoUrl ? null : (photoUrl ?? _profile?.photoUrl),
      bannerUrl: clearBannerUrl ? null : (bannerUrl ?? _profile?.bannerUrl),
      usernameChangedAt: _profile?.usernameChangedAt,
    );
    _profile = nextProfile;
    _controller.add(nextProfile);
    return ProfileSaveResult(
      profileSaved: true,
      usernameUpdated: false,
      savedProfile: nextProfile,
    );
  }

  @override
  Future<PrivateProfileSettings> getOrCreatePrivateSettings({
    required String uid,
    required String email,
  }) async => PrivateProfileSettings(email: email, isPublic: false);

  @override
  Future<void> setProfileVisibility({
    required String uid,
    required String email,
    required bool isPublic,
  }) async {}
}

class _FakeFriendsDataSource implements FriendsDataSource {
  _FakeFriendsDataSource({this.incomingCount = 0});

  final int incomingCount;
  int loadIncomingCountCalls = 0;
  int clearCacheCalls = 0;
  final List<bool> forceRefreshFlags = <bool>[];

  @override
  void clearCache() {
    clearCacheCalls += 1;
  }

  @override
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  }) async {
    forceRefreshFlags.add(forceRefresh);
    if (incomingCount == 3) {
      return const FriendsSnapshot(
        incoming: [
          FriendPerson(
            profile: ProfileRecord(
              uid: 'bob',
              displayName: 'Bob',
              username: 'bob_dev',
            ),
            state: FriendRelationshipState.incomingPending,
          ),
          FriendPerson(
            profile: ProfileRecord(
              uid: 'cara',
              displayName: 'Cara',
              username: 'cara_dev',
            ),
            state: FriendRelationshipState.incomingPending,
          ),
        ],
      );
    }
    return const FriendsSnapshot();
  }

  @override
  Future<int> loadIncomingCount(String uid) async {
    loadIncomingCountCalls += 1;
    return incomingCount;
  }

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

class _FakePresenceDataSource implements PresenceDataSource {
  _FakePresenceDataSource({Map<String, PresenceRecord>? byUid})
    : _byUid = byUid ?? const <String, PresenceRecord>{};

  final Map<String, PresenceRecord> _byUid;
  int onlineCalls = 0;
  int offlineCalls = 0;

  @override
  Stream<PresenceRecord?> watchPresence(String uid) =>
      Stream<PresenceRecord?>.value(_byUid[uid]);

  @override
  Future<void> setOnline(String uid) async {
    onlineCalls += 1;
  }

  @override
  Future<void> setOffline(String uid) async {
    offlineCalls += 1;
  }
}

class _FakeChatDataSource implements ChatDataSource {
  _FakeChatDataSource({List<ChatThreadPreview>? threads})
    : _threads = List<ChatThreadPreview>.of(
        threads ?? const <ChatThreadPreview>[],
      );

  final List<ChatThreadPreview> _threads;
  final _threadsController =
      StreamController<List<ChatThreadPreview>>.broadcast();
  final Map<String, StreamController<ChatTypingRecord?>> _typingControllers =
      <String, StreamController<ChatTypingRecord?>>{};
  final List<String> hiddenPeerUids = <String>[];
  int clearCacheCalls = 0;

  void emitThreads(List<ChatThreadPreview> next) {
    _threads
      ..clear()
      ..addAll(next);
    _threadsController.add(List<ChatThreadPreview>.unmodifiable(_threads));
  }

  void emitTyping(String peerUid, ChatTypingRecord? record) {
    _typingControllers
        .putIfAbsent(
          peerUid,
          () => StreamController<ChatTypingRecord?>.broadcast(),
        )
        .add(record);
  }

  Future<void> dispose() async {
    await _threadsController.close();
    for (final controller in _typingControllers.values) {
      await controller.close();
    }
  }

  @override
  void clearCache() {
    clearCacheCalls += 1;
  }

  @override
  Stream<List<ChatThreadPreview>> watchThreads(String uid) async* {
    yield List<ChatThreadPreview>.unmodifiable(_threads);
    yield* _threadsController.stream;
  }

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
  }) => Stream<List<ChatMessageRecord>>.value(const <ChatMessageRecord>[]);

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
  }) async {}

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
  }) async {
    hiddenPeerUids.add(peerUid);
  }

  @override
  Future<void> markThreadRead({
    required String currentUid,
    required String peerUid,
  }) async {}

  @override
  Future<void> updateThreadSettings({
    required String currentUid,
    required String peerUid,
    required int slowmodeSeconds,
    required int retentionSeconds,
  }) async {}

  @override
  Future<void> togglePinMessage({
    required String currentUid,
    required String peerUid,
    ChatMessageRecord? message,
  }) async {}

  @override
  Future<int> purgeExpiredMessages({
    required String currentUid,
    required String peerUid,
  }) async => 0;

  @override
  Stream<ChatTypingRecord?> watchTyping({
    required String currentUid,
    required String peerUid,
  }) => _typingControllers
      .putIfAbsent(
        peerUid,
        () => StreamController<ChatTypingRecord?>.broadcast(),
      )
      .stream;

  @override
  Future<void> setTyping({
    required String currentUid,
    required String peerUid,
    required bool isTyping,
  }) async {}
}

class _FakeServerDataSource implements ServerDataSource {
  _FakeServerDataSource({
    this.failNextUserServersError,
    List<ServerRecord>? servers,
  }) : _servers = servers ?? const <ServerRecord>[];

  Object? failNextUserServersError;
  final List<ServerRecord> _servers;

  Future<void> dispose() async {}

  @override
  void clearCache() {}

  @override
  Stream<List<ServerRecord>> watchUserServers(String uid) {
    final err = failNextUserServersError;
    if (err != null) {
      failNextUserServersError = null;
      return Stream<List<ServerRecord>>.error(err);
    }
    return Stream<List<ServerRecord>>.value(_servers);
  }

  @override
  Stream<ServerRecord?> watchServer(String serverId) =>
      Stream<ServerRecord?>.value(null);

  @override
  Stream<List<ServerRoleRecord>> watchRoles(String serverId) =>
      Stream<List<ServerRoleRecord>>.value(const <ServerRoleRecord>[]);

  @override
  Stream<List<ServerMemberRecord>> watchMembers(String serverId) =>
      Stream<List<ServerMemberRecord>>.value(const <ServerMemberRecord>[]);

  @override
  Stream<List<ServerChannelRecord>> watchChannels(String serverId) =>
      Stream<List<ServerChannelRecord>>.value(const <ServerChannelRecord>[]);

  @override
  Stream<List<ServerChannelMessageRecord>> watchChannelMessages({
    required String serverId,
    required String channelId,
    int limit = ServerLimits.liveMessageLimit,
  }) => Stream<List<ServerChannelMessageRecord>>.value(
    const <ServerChannelMessageRecord>[],
  );

  @override
  Stream<List<ServerInviteRecord>> watchInvites(String serverId) =>
      Stream<List<ServerInviteRecord>>.value(const <ServerInviteRecord>[]);

  @override
  Future<List<String>> getCreatedServerIds(String uid) async => const <String>[];

  @override
  Future<ServerRecord> createServer({
    required String ownerUid,
    required String name,
    required String iconKey,
    required String colorKey,
    String? description,
  }) async => ServerRecord(
    id: 'srv-new',
    ownerUid: ownerUid,
    name: name,
    iconKey: iconKey,
    colorKey: colorKey,
    memberCount: 1,
  );

  @override
  Future<void> updateServer({
    required String serverId,
    required String name,
    required String iconKey,
    required String colorKey,
    String? description,
  }) async {}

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
  }) async {}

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
  }) async {}

  @override
  Future<void> reorderChannels({
    required String serverId,
    required ServerChannelRecord first,
    required ServerChannelRecord second,
  }) async {}

  @override
  Future<void> deleteChannel({
    required String serverId,
    required String channelId,
  }) async {}

  @override
  Future<void> sendChannelMessage({
    required String serverId,
    required String channelId,
    required String senderUid,
    required String text,
    int retentionSeconds = 0,
    String? imageUrl,
    DateTime? imageExpiresAt,
  }) async {}

  @override
  Future<void> editChannelMessage({
    required String serverId,
    required String channelId,
    required String messageId,
    required String text,
  }) async {}

  @override
  Future<void> deleteChannelMessage({
    required String serverId,
    required String channelId,
    required String messageId,
  }) async {}

  @override
  Future<void> togglePinChannelMessage({
    required String serverId,
    required String channelId,
    required String actorUid,
    ServerChannelMessageRecord? message,
  }) async {}

  @override
  Future<int> purgeExpiredChannelMessages({
    required String serverId,
    required String channelId,
  }) async => 0;

  @override
  Future<ServerRoleRecord> createRole({
    required String serverId,
    required String createdByUid,
    required String name,
    required String colorKey,
    required int priority,
    required List<String> permissions,
  }) async => ServerRoleRecord(
    id: 'r-new',
    name: name,
    colorKey: colorKey,
    priority: priority,
    permissions: permissions,
  );

  @override
  Future<void> updateRole({
    required String serverId,
    required ServerRoleRecord role,
    required String name,
    required String colorKey,
    required int priority,
    required List<String> permissions,
  }) async {}

  @override
  Future<void> deleteRole({
    required String serverId,
    required String roleId,
  }) async {}

  @override
  Future<void> assignMemberRole({
    required String serverId,
    required String memberUid,
    required String roleId,
  }) async {}

  @override
  Future<void> kickMember({
    required String serverId,
    required String memberUid,
    required int currentMemberCount,
  }) async {}

  @override
  Future<ServerInviteRecord> createInvite({
    required ServerRecord server,
    required String createdByUid,
    String roleId = ServerLimits.defaultMemberRoleId,
  }) async => ServerInviteRecord(
    id: 'inv-1',
    code: 'TESTCODE',
    codeHash: 'hash',
    createdByUid: createdByUid,
    roleId: roleId,
    expiresAt: DateTime.now().add(const Duration(hours: 24)),
  );

  @override
  Future<void> revokeInvite({
    required String serverId,
    required ServerInviteRecord invite,
  }) async {}

  @override
  Future<PublicServerInvitePreview> previewInvite(String rawInput) async =>
      PublicServerInvitePreview(
        code: 'TESTCODE',
        serverId: 'srv-1',
        inviteId: 'inv-1',
        serverName: 'Test',
        iconKey: 'controller',
        colorKey: 'cyan',
        memberCount: 1,
        roleId: ServerLimits.defaultMemberRoleId,
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
      );

  @override
  Future<ServerRecord> joinByInvite({
    required String uid,
    required PublicServerInvitePreview preview,
  }) async => ServerRecord(
    id: preview.serverId,
    ownerUid: 'owner',
    name: preview.serverName,
    iconKey: preview.iconKey,
    colorKey: preview.colorKey,
    memberCount: preview.memberCount + 1,
  );

  @override
  Future<bool> leaveServer({
    required ServerRecord server,
    required String currentUid,
    required List<ServerMemberRecord> members,
    required List<ServerRoleRecord> roles,
  }) async => false;

  @override
  Future<void> deleteServer({
    required ServerRecord server,
    required String ownerUid,
  }) async {}
}
