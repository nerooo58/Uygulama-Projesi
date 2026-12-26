import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:uygulama_projesi/core/theme/premium_theme.dart';
import 'package:uygulama_projesi/features/calls/call_model.dart';
import 'package:uygulama_projesi/features/chat/chat_model.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/servers/server_model.dart';
import 'package:uygulama_projesi/features/servers/server_page.dart';
import 'package:uygulama_projesi/features/servers/server_sheets.dart';
import 'package:uygulama_projesi/features/voice/voice_room_controller.dart';
import 'package:uygulama_projesi/features/voice/voice_room_model.dart';
import 'package:uygulama_projesi/features/voice/voice_room_overlay.dart';

void main() {
  group('Server helpers and limits', () {
    test('parseInviteCode accepts enano://invite/ scheme and plain codes', () {
      expect(parseInviteCode('enano://invite/ab12cd34'), 'AB12CD34');
      expect(parseInviteCode('  ab12cd34  '), 'AB12CD34');
      expect(parseInviteCode('enano://invite/XYZ99?ref=dm'), 'XYZ99');
      expect(parseInviteCode('ab'), isNull);
      expect(parseInviteCode('invalid code!!'), isNull);
    });

    test('normalizeChannelName converts Turkish chars and spaces cleanly', () {
      expect(normalizeChannelName('Genel Sohbet!'), 'genel-sohbet');
      expect(normalizeChannelName('Turnuva Özet'), 'turnuva-ozet');
      expect(normalizeChannelName('__Takım_1__'), 'takim-1');
    });

    test('resolveNextOwner prefers highest priority, then permissions, then oldest join', () {
      const modRole = ServerRoleRecord(
        id: 'mod',
        name: 'Mod',
        priority: 20,
        permissions: ['viewChannels', 'sendMessages'],
      );
      const helperRole = ServerRoleRecord(
        id: 'helper',
        name: 'Helper',
        priority: 10,
        permissions: ['viewChannels', 'sendMessages', 'pinMessages'],
      );
      final members = [
        ServerMemberRecord(
          uid: 'owner',
          roleId: 'owner',
          joinedAt: DateTime(2026, 1, 1),
        ),
        ServerMemberRecord(
          uid: 'u-helper',
          roleId: 'helper',
          joinedAt: DateTime(2026, 1, 2),
        ),
        ServerMemberRecord(
          uid: 'u-mod',
          roleId: 'mod',
          joinedAt: DateTime(2026, 2, 1),
        ),
      ];
      final picked = resolveNextOwner(
        members: members,
        roles: const [modRole, helperRole],
        currentOwnerUid: 'owner',
      );
      expect(picked?.uid, 'u-mod');

      // Tie on priority -> more permissions wins.
      const helperLow = ServerRoleRecord(
        id: 'h1',
        name: 'H1',
        priority: 5,
        permissions: ['viewChannels'],
      );
      const helperHigh = ServerRoleRecord(
        id: 'h2',
        name: 'H2',
        priority: 5,
        permissions: ['viewChannels', 'pinMessages'],
      );
      final pickedByPerms = resolveNextOwner(
        members: [
          ServerMemberRecord(uid: 'a', roleId: 'h1', joinedAt: DateTime(2026, 1, 1)),
          ServerMemberRecord(uid: 'b', roleId: 'h2', joinedAt: DateTime(2026, 3, 1)),
        ],
        roles: const [helperLow, helperHigh],
        currentOwnerUid: 'owner',
      );
      expect(pickedByPerms?.uid, 'b');

      // Tie on priority & permissions -> earliest joinedAt wins.
      final pickedByDate = resolveNextOwner(
        members: [
          ServerMemberRecord(uid: 'late', roleId: 'h1', joinedAt: DateTime(2026, 5, 1)),
          ServerMemberRecord(uid: 'early', roleId: 'h1', joinedAt: DateTime(2026, 1, 10)),
        ],
        roles: const [helperLow],
        currentOwnerUid: 'owner',
      );
      expect(pickedByDate?.uid, 'early');
    });

    test('ServerChannelRecord access mode rules match expected posting rights', () {
      const readonlyCh = ServerChannelRecord(
        id: 'duyuru',
        name: 'duyuru',
        accessMode: ChannelAccessMode.readonly,
      );
      expect(
        readonlyCh.canPost(isOwner: false, canManageChannels: false, roleId: 'member'),
        isFalse,
      );
      expect(
        readonlyCh.canPost(isOwner: false, canManageChannels: true, roleId: 'mod'),
        isTrue,
      );
      expect(
        readonlyCh.canPost(isOwner: true, canManageChannels: false, roleId: 'owner'),
        isTrue,
      );

      const roleRestricted = ServerChannelRecord(
        id: 'ekip',
        name: 'ekip',
        accessMode: ChannelAccessMode.roles,
        allowedRoleIds: ['mod'],
      );
      expect(
        roleRestricted.canPost(isOwner: false, canManageChannels: false, roleId: 'member'),
        isFalse,
      );
      expect(
        roleRestricted.canPost(isOwner: false, canManageChannels: false, roleId: 'mod'),
        isTrue,
      );

      const voiceRoleRestricted = ServerChannelRecord(
        id: 'voice-mod',
        name: 'Mod Odası',
        type: ServerChannelType.voice,
        accessMode: ChannelAccessMode.roles,
        allowedRoleIds: ['mod'],
      );
      expect(
        voiceRoleRestricted.canJoinVoice(isOwner: false, canManageChannels: false, roleId: 'member'),
        isFalse,
      );
      expect(
        voiceRoleRestricted.canJoinVoice(isOwner: false, canManageChannels: false, roleId: 'mod'),
        isTrue,
      );
    });

    test('limits and option catalogs match Aşama 15A spec', () {
      expect(ServerLimits.maxCreatedServers, 3);
      expect(ServerLimits.maxChannelsPerServer, 10);
      expect(ServerIconCatalog.options.length, 6);
      expect(ServerColorCatalog.options.length, 6);
      expect(ServerPermission.values.length, 7);
      expect(MessageSlowmodeOption.values.map((e) => e.seconds).toList(), [0, 5, 15, 30, 60]);
      expect(
        MessageRetentionOption.values.map((e) => e.seconds).toList(),
        [0, 3600, 86400, 604800, 2592000],
      );
    });
  });

  group('Server widgets', () {
    testWidgets('CreateServerSheet shows quota and creates server with gaming icon', (tester) async {
      final repo = _FakeServerRepository(createdIds: const ['s1', 's2']);
      addTearDown(repo.dispose);

      ServerRecord? created;
      await tester.pumpWidget(
        MaterialApp(
          theme: PremiumTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  created = await showCreateServerSheet(
                    context: context,
                    ownerUid: 'alice',
                    repository: repo,
                  );
                },
                child: const Text('Aç'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();

      expect(find.text('Oluşturulan sunucu hakkı: 2/3'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('create-server-name-input')),
        'Gece Takımı',
      );
      await tester.tap(find.byKey(const Key('server-icon-rocket')));
      await tester.tap(find.byKey(const Key('server-color-violet')));
      await tester.pump();
      await tester.tap(find.text('Sunucu Oluştur (#genel ile başla)'));
      await tester.pumpAndSettle();

      expect(created?.name, 'Gece Takımı');
      expect(created?.iconKey, 'rocket');
      expect(created?.colorKey, 'violet');
    });

    testWidgets('JoinServerSheet previews valid invite and joins', (tester) async {
      final repo = _FakeServerRepository();
      addTearDown(repo.dispose);

      ServerRecord? joined;
      await tester.pumpWidget(
        MaterialApp(
          theme: PremiumTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  joined = await showJoinServerSheet(
                    context: context,
                    currentUid: 'bob',
                    repository: repo,
                  );
                },
                child: const Text('Katıl Aç'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Katıl Aç'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('join-server-code-input')),
        'enano://invite/ABC12345',
      );
      await tester.tap(find.byKey(const Key('join-server-preview-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('join-server-preview-card')), findsOneWidget);
      expect(find.text('Gece Takımı'), findsOneWidget);

      await tester.tap(find.text('Katıl'));
      await tester.pumpAndSettle();
      expect(joined?.id, 'srv-1');
    });

    testWidgets('ServerWorkspacePage fits phone 360px drawer and tablet 1024px sidebar and joins real voice room', (tester) async {
      final fixedNow = DateTime(2026, 6, 1, 12, 0);
      final repo = _FakeServerRepository(
        messages: [
          ServerChannelMessageRecord(
            id: 'expired',
            senderUid: 'mert',
            text: 'Süresi dolmuş mesaj',
            createdAt: fixedNow.subtract(const Duration(hours: 2)),
            expiresAt: fixedNow.subtract(const Duration(minutes: 1)),
          ),
          ServerChannelMessageRecord(
            id: 'active',
            senderUid: 'mert',
            text: 'Akşam maça giriyor muyuz?',
            createdAt: fixedNow.subtract(const Duration(minutes: 2)),
          ),
        ],
      );
      final voiceRepo = _FakeServerVoiceRepository();
      final voiceController = VoiceRoomController(
        repository: voiceRepo,
        permissions: const _FakeServerVoicePermissions(),
        mediaEngineFactory: _FakeServerVoiceEngine.new,
        clock: () => fixedNow,
      )..bindUser('alice');
      addTearDown(repo.dispose);
      addTearDown(voiceRepo.dispose);
      addTearDown(voiceController.dispose);

      // Phone layout (360x800)
      // Use tester.view so MediaQuery matches the layout surface;
      // setSurfaceSize does not update MediaQuery, which squeezed the
      // tablet layout into the 360px phone surface and overflowed.
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        VoiceRoomScope(
          controller: voiceController,
          child: MaterialApp(
            theme: PremiumTheme.darkTheme,
            builder: (context, child) => VoiceRoomOverlayHost(
              controller: voiceController,
              child: child ?? const SizedBox.shrink(),
            ),
            home: ServerWorkspacePage(
              currentUid: 'alice',
              initialServer: repo.server,
              serverRepository: repo,
              voiceRepository: voiceRepo,
              currentProfile: const ProfileRecord(uid: 'alice', displayName: 'Kaan', username: 'kaan'),
              nowProvider: () => fixedNow,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Akşam maça giriyor muyuz?'), findsOneWidget);
      expect(find.text('Süresi dolmuş mesaj'), findsNothing);
      expect(find.byKey(const Key('server-pinned-banner')), findsOneWidget);
      expect(find.text('Mod'), findsOneWidget);
      // Empty voice room must show zero fake participant chips before joining.
      expect(find.byKey(const Key('server-voice-participants-voice-1')), findsNothing);

      // Open drawer and tap voice channel -> enters real VoiceRoomScreen
      await tester.tap(find.byKey(const Key('server-menu-button')));
      await tester.pumpAndSettle();
      expect(find.text('SOHBET KANALLARI'), findsOneWidget);
      expect(find.text('SES KANALLARI'), findsOneWidget);
      await tester.tap(find.byKey(const Key('server-channel-tile-voice-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-room-screen')), findsOneWidget);
      expect(find.text('Takım Odası 1'), findsOneWidget);

      // Minimize voice room -> shows top green bar + sidebar participant count & quick mute controls
      await tester.tap(find.byKey(const Key('voice-minimize-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('active-voice-mini-bar')), findsOneWidget);

      // Tablet layout (1024x768) shows docked sidebar with occupied badge + quick mute/deafen controls
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('server-sidebar-home-button')), findsOneWidget);
      expect(find.byKey(const Key('server-header-invite-button')), findsOneWidget);
      expect(find.byKey(const Key('server-voice-count-voice-1')), findsOneWidget);
      expect(find.text('1/6'), findsOneWidget);
      expect(find.byKey(const Key('sidebar-voice-mute-button')), findsOneWidget);
      expect(find.byKey(const Key('sidebar-voice-deafen-button')), findsOneWidget);

      await voiceController.leaveRoom();
      await tester.pumpAndSettle();
    });

    testWidgets('phone drawer Ana Sayfa closes drawer and pops back to Home route', (
      tester,
    ) async {
      final repo = _FakeServerRepository();
      addTearDown(repo.dispose);

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: PremiumTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ServerWorkspacePage(
                        currentUid: 'alice',
                        initialServer: repo.server,
                        serverRepository: repo,
                      ),
                    ),
                  ),
                  child: const Text('Sunucuyu aç'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Sunucuyu aç'));
      await tester.pumpAndSettle();
      // Header shows the active channel name ('genel'); the server name is
      // only rendered in the sidebar, which is collapsed into the drawer on
      // phone widths, so open the drawer first.
      await tester.tap(find.byKey(const Key('server-menu-button')));
      await tester.pumpAndSettle();
      expect(find.text('Gece Takımı'), findsOneWidget);

      await tester.tap(find.byKey(const Key('server-sidebar-home-button')));
      await tester.pumpAndSettle();

      expect(find.text('Sunucuyu aç'), findsOneWidget);
      expect(find.text('Gece Takımı'), findsNothing);
    });

    testWidgets('owner can delete server from settings, Shift+Enter inserts newline, Enter sends with focus retained, links & soft-delete render', (
      tester,
    ) async {
      final fixedNow = DateTime(2026, 5, 10, 14, 30);
      final repo = _FakeServerRepository(
        messages: [
          ServerChannelMessageRecord(
            id: 'm-link',
            senderUid: 'alice',
            text: 'Site: https://enano.app adresini açın',
            createdAt: fixedNow.subtract(const Duration(minutes: 4)),
          ),
          ServerChannelMessageRecord(
            id: 'm-del',
            senderUid: 'mert',
            text: 'Bu mesaj silindi',
            isDeleted: true,
            deletedAt: fixedNow.subtract(const Duration(minutes: 2)),
            expiresAt: fixedNow.add(const Duration(minutes: 58)),
            createdAt: fixedNow.subtract(const Duration(minutes: 5)),
          ),
        ],
      );
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: PremiumTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ServerWorkspacePage(
                        currentUid: 'alice',
                        initialServer: repo.server,
                        serverRepository: repo,
                        nowProvider: () => fixedNow,
                      ),
                    ),
                  ),
                  child: const Text('Ana Sayfa'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ana Sayfa'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('server-msg-deleted-m-del')), findsOneWidget);
      expect(find.text('Bu mesaj silindi'), findsOneWidget);
      expect(find.textContaining('https://enano.app'), findsOneWidget);

      // Physical keyboard Shift+Enter inserts newline; Enter sends and keeps focus.
      await tester.tap(find.byKey(const Key('server-message-input')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('server-message-input')),
        'Satır 1',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(repo.sentChannelTexts, isEmpty);

      await tester.enterText(
        find.byKey(const Key('server-message-input')),
        'Enter kanal mesajı',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(repo.sentChannelTexts, contains('Enter kanal mesajı'));
      final textField = tester.widget<TextField>(
        find.byKey(const Key('server-message-input')),
      );
      expect(textField.focusNode?.hasFocus, isTrue);

      // Owner opens ServerSettingsSheet -> deletes server -> pops to Ana Sayfa.
      await tester.tap(find.byKey(const Key('server-header-settings-button')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('server-delete-button')));
      await tester.tap(find.byKey(const Key('server-delete-button')));
      await tester.pumpAndSettle();
      // Confirmation is a separate AlertDialog route with a unique key.
      await tester.tap(find.byKey(const Key('server-delete-confirm-button')));
      await tester.pumpAndSettle();

      expect(repo.deletedServerIds, contains('srv-1'));
      expect(find.text('Ana Sayfa'), findsOneWidget);
    });
  });
}

class _FakeServerRepository implements ServerDataSource {
  _FakeServerRepository({
    List<String>? createdIds,
    List<ServerChannelMessageRecord>? messages,
  }) : _createdIds = List<String>.of(createdIds ?? const <String>[]),
       _messages = List<ServerChannelMessageRecord>.of(
         messages ?? const <ServerChannelMessageRecord>[],
       );

  final List<String> _createdIds;
  final List<ServerChannelMessageRecord> _messages;
  final List<String> sentChannelTexts = <String>[];
  final List<String> deletedServerIds = <String>[];
  final _messagesController =
      StreamController<List<ServerChannelMessageRecord>>.broadcast();

  final ServerRecord server = const ServerRecord(
    id: 'srv-1',
    ownerUid: 'alice',
    name: 'Gece Takımı',
    iconKey: 'controller',
    colorKey: 'cyan',
    memberCount: 2,
  );

  Future<void> dispose() async {
    await _messagesController.close();
  }

  @override
  void clearCache() {}

  @override
  Stream<List<ServerRecord>> watchUserServers(String uid) =>
      Stream<List<ServerRecord>>.value([server]);

  @override
  Stream<ServerRecord?> watchServer(String serverId) =>
      Stream<ServerRecord?>.value(server);

  @override
  Stream<List<ServerRoleRecord>> watchRoles(String serverId) =>
      Stream<List<ServerRoleRecord>>.value(const [
        ServerRoleRecord(
          id: 'mod',
          name: 'Mod',
          colorKey: 'violet',
          priority: 20,
          permissions: ['viewChannels', 'sendMessages', 'pinMessages'],
        ),
        ServerRoleRecord(
          id: 'member',
          name: 'Üye',
          colorKey: 'cyan',
          priority: 1,
          permissions: ['viewChannels', 'sendMessages'],
        ),
      ]);

  @override
  Stream<List<ServerMemberRecord>> watchMembers(String serverId) =>
      Stream<List<ServerMemberRecord>>.value(const [
        ServerMemberRecord(
          uid: 'alice',
          roleId: 'owner',
          profile: ProfileRecord(uid: 'alice', displayName: 'Kaan', username: 'kaan'),
        ),
        ServerMemberRecord(
          uid: 'mert',
          roleId: 'mod',
          profile: ProfileRecord(uid: 'mert', displayName: 'Mert', username: 'mert'),
        ),
      ]);

  @override
  Stream<List<ServerChannelRecord>> watchChannels(String serverId) =>
      Stream<List<ServerChannelRecord>>.value(const [
        ServerChannelRecord(
          id: 'genel',
          name: 'genel',
          topic: 'Maç ve sohbet alanı',
          type: ServerChannelType.text,
          order: 0,
          pinnedMessageId: 'active',
          pinnedMessageText: 'Akşam 22:30 turnuva',
        ),
        ServerChannelRecord(
          id: 'voice-1',
          name: 'Takım Odası 1',
          type: ServerChannelType.voice,
          order: 1,
        ),
      ]);

  @override
  Stream<List<ServerChannelMessageRecord>> watchChannelMessages({
    required String serverId,
    required String channelId,
    int limit = ServerLimits.liveMessageLimit,
  }) async* {
    yield List<ServerChannelMessageRecord>.unmodifiable(_messages);
    yield* _messagesController.stream;
  }

  @override
  Stream<List<ServerInviteRecord>> watchInvites(String serverId) =>
      Stream<List<ServerInviteRecord>>.value(const <ServerInviteRecord>[]);

  @override
  Future<List<String>> getCreatedServerIds(String uid) async => _createdIds;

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
  }) async {
    sentChannelTexts.add(text);
  }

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
    code: 'ABC12345',
    codeHash: 'a' * 64,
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
        code: parseInviteCode(rawInput) ?? 'ABC12345',
        serverId: server.id,
        inviteId: 'inv-1',
        serverName: server.name,
        roleId: 'member',
        iconKey: server.iconKey,
        colorKey: server.colorKey,
        memberCount: server.memberCount,
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
      );

  @override
  Future<ServerRecord> joinByInvite({
    required String uid,
    required PublicServerInvitePreview preview,
  }) async => server;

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
  }) async {
    deletedServerIds.add(server.id);
  }
}

class _FakeServerVoicePermissions implements CallPermissionService {
  const _FakeServerVoicePermissions();

  @override
  Future<CallPermissionResult> ensureMicrophone() async =>
      const CallPermissionResult.ok();

  @override
  Future<CallPermissionResult> ensureCamera() async =>
      const CallPermissionResult.ok();
}

class _FakeServerVoiceRepository implements VoiceRoomSignalingDataSource {
  final _participantsController =
      StreamController<List<VoiceParticipantRecord>>.broadcast();
  final _signalsController =
      StreamController<List<VoiceSignalRecord>>.broadcast();
  final List<VoiceParticipantRecord> _participants = <VoiceParticipantRecord>[];

  Future<void> dispose() async {
    await _participantsController.close();
    await _signalsController.close();
  }

  @override
  Stream<List<VoiceParticipantRecord>> watchParticipants({
    required String serverId,
    required String channelId,
  }) async* {
    yield List<VoiceParticipantRecord>.unmodifiable(_participants);
    yield* _participantsController.stream;
  }

  @override
  Future<List<VoiceParticipantRecord>> getParticipants({
    required String serverId,
    required String channelId,
  }) async => List<VoiceParticipantRecord>.unmodifiable(_participants);

  @override
  Future<void> upsertParticipant({
    required String serverId,
    required String channelId,
    required VoiceParticipantRecord participant,
    required bool isCreate,
  }) async {
    _participants.removeWhere((p) => p.uid == participant.uid);
    _participants.add(participant);
    if (!_participantsController.isClosed) {
      _participantsController.add(
        List<VoiceParticipantRecord>.unmodifiable(_participants),
      );
    }
  }

  @override
  Future<void> removeParticipant({
    required String serverId,
    required String channelId,
    required String uid,
  }) async {
    _participants.removeWhere((p) => p.uid == uid);
    if (!_participantsController.isClosed) {
      _participantsController.add(
        List<VoiceParticipantRecord>.unmodifiable(_participants),
      );
    }
  }

  @override
  Future<void> sendSignal({
    required String serverId,
    required String channelId,
    required String fromUid,
    required String toUid,
    required VoiceSignalType type,
    CallSessionDescription? sdp,
    CallIceCandidateData? iceCandidate,
  }) async {}

  @override
  Stream<List<VoiceSignalRecord>> watchIncomingSignals({
    required String serverId,
    required String channelId,
    required String toUid,
  }) => _signalsController.stream;

  @override
  Future<void> deleteSignal({
    required String serverId,
    required String channelId,
    required String signalId,
  }) async {}

  @override
  Future<void> cleanupSignalsFromUser({
    required String serverId,
    required String channelId,
    required String uid,
  }) async {}
}

class _FakeServerVoiceEngine implements VoiceMeshMediaEngine {
  @override
  bool get hasLocalVideo => false;

  @override
  Future<void> Function(String toUid, CallSessionDescription offer)?
  onLocalOffer;

  @override
  Future<void> Function(String toUid, CallSessionDescription answer)?
  onLocalAnswer;

  @override
  Future<void> Function(String toUid, CallIceCandidateData candidate)?
  onLocalIceCandidate;

  @override
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;

  @override
  ValueChanged<bool>? onLocalSpeakingChanged;

  @override
  ValueChanged<Set<String>>? onRemoteSpeakingUidsChanged;

  @override
  VoidCallback? onMediaChanged;

  @override
  Future<void> initialize({required String localUid}) async {}

  @override
  Future<void> syncPeers(Set<String> activePeerUids) async {}

  @override
  Future<void> handleRemoteSignal(VoiceSignalRecord signal) async {}

  @override
  Future<void> setMicrophoneMuted(bool muted) async {}

  @override
  Future<void> setDeafened(bool deafened) async {}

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
  Future<void> sampleAudioLevels() async {}

  @override
  Widget? buildLocalVideoView({bool mirror = true}) => null;

  @override
  Widget? buildRemoteVideoView(String peerUid) => null;

  @override
  bool hasRemoteVideoFor(String peerUid) => false;

  @override
  Future<void> dispose() async {}
}
