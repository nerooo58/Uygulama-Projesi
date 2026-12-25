import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/theme/premium_theme.dart';
import 'package:uygulama_projesi/core/update/update_manifest.dart';
import 'package:uygulama_projesi/core/update/update_service.dart';
import 'package:uygulama_projesi/features/chat/presence_model.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/profile/app_settings_store.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/profile/profile_pages.dart';
import 'package:uygulama_projesi/features/profile/report_user_sheet.dart';
import 'package:uygulama_projesi/features/update/update_gate_page.dart';

void main() {
  test('AppSettingsStore persists and restores JSON preferences from disk', () async {
    final tempDir = await Directory.systemTemp.createTemp('enano_settings_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final store = AppSettingsStore(directoryProvider: () async => tempDir);
    await store.load();
    expect(store.showOnlineStatus, isTrue);
    expect(store.hapticEnabled, isTrue);
    expect(store.inAppNotificationsEnabled, isTrue);

    await store.setShowOnlineStatus(false);
    await store.setHapticEnabled(false);
    await store.setInAppNotificationsEnabled(false);

    final settingsFile = File(
      '${tempDir.path}${Platform.pathSeparator}${AppSettingsStore.fileName}',
    );
    expect(await settingsFile.exists(), isTrue);

    final reloaded = AppSettingsStore(directoryProvider: () async => tempDir);
    await reloaded.load();
    expect(reloaded.showOnlineStatus, isFalse);
    expect(reloaded.hapticEnabled, isFalse);
    expect(reloaded.inAppNotificationsEnabled, isFalse);
  });

  test('AppSettingsStore falls back safely when JSON file is malformed', () async {
    final tempDir = await Directory.systemTemp.createTemp('enano_settings_bad_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final file = File(
      '${tempDir.path}${Platform.pathSeparator}${AppSettingsStore.fileName}',
    );
    await file.writeAsString('{not-valid-json');

    final store = AppSettingsStore(directoryProvider: () async => tempDir);
    await store.load();
    expect(store.showOnlineStatus, isTrue);
    expect(store.hapticEnabled, isTrue);
    expect(store.inAppNotificationsEnabled, isTrue);
  });

  test('PresenceHeartbeatController suppresses online writes when disabled', () async {
    final repo = _FakePresenceDataSource();
    var showOnline = false;
    final controller = PresenceHeartbeatController(
      repository: repo,
      interval: const Duration(milliseconds: 20),
      isOnlineVisibilityEnabled: () => showOnline,
    );

    controller.start('user-1');
    controller.handleLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 55));
    expect(repo.onlineCalls, 0);

    showOnline = true;
    controller.setOnlineVisibility(true);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(repo.onlineCalls, greaterThanOrEqualTo(1));

    final callsBeforeDisable = repo.onlineCalls;
    showOnline = false;
    controller.setOnlineVisibility(false);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(repo.offlineCalls, greaterThanOrEqualTo(1));
    expect(repo.onlineCalls, callsBeforeDisable);

    controller.dispose();
  });

  testWidgets('EnanoPressable respects AppSettingsStore.shared.hapticEnabled', (
    tester,
  ) async {
    final hapticCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            hapticCalls.add(call);
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      AppSettingsStore.shared.resetForTest();
    });

    AppSettingsStore.shared.resetForTest(
      const AppSettingsData(hapticEnabled: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: EnanoPressable(
              key: const Key('haptic-test-button'),
              child: ElevatedButton(
                onPressed: () {},
                child: const Text('Dokun'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('haptic-test-button')));
    await tester.pumpAndSettle();
    expect(hapticCalls.length, 1);

    AppSettingsStore.shared.resetForTest(
      const AppSettingsData(hapticEnabled: false),
    );
    await tester.tap(find.byKey(const Key('haptic-test-button')));
    await tester.pumpAndSettle();
    expect(hapticCalls.length, 1);
  });

  testWidgets(
    'ProfileSettingsPage handles privacy toggles, 60s password reset cooldown, and phone width without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Real IO never completes inside the fake-async test zone, so the
      // temp directory must be created via runAsync (as in
      // update_gate_page_test.dart) or the test hangs until timeout.
      final tempDir =
          (await tester.runAsync(
            () => Directory.systemTemp.createTemp('enano_ui_'),
          ))!;
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final settingsStore = AppSettingsStore(
        directoryProvider: () async => tempDir,
      );
      final profileRepo = _FakeProfileDataSource();
      final sentResetEmails = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileSettingsPage(
            uid: 'uid-1',
            email: 'kaan@enano.app',
            onSignOut: () async {},
            profileRepository: profileRepo,
            friendsRepository: _FakeFriendsDataSource(),
            reportsRepository: _FakeReportsDataSource(),
            settingsStore: settingsStore,
            sendPasswordReset: (email) async {
              sentResetEmails.add(email);
            },
            packageMetadataLoader: () async => (
              version: '0.1.5',
              versionCode: 6,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsNothing);
      // The SDK's Switch internally uses Opacity(1.0) widgets, so the
      // meaningful check is that none of them hides content (opacity < 1).
      for (final element in find.byType(Opacity).evaluate()) {
        final opacityWidget = element.widget as Opacity;
        expect(opacityWidget.opacity, 1.0);
      }
      expect(find.text('Enano v0.1.5 (+6)'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('settings-profile-visibility-switch')),
      );
      await tester.pumpAndSettle();
      expect(profileRepo.lastVisibility, isFalse);

      await tester.tap(
        find.byKey(const Key('settings-online-visibility-switch')),
      );
      await tester.pumpAndSettle();
      expect(settingsStore.showOnlineStatus, isFalse);

      final resetButton = find.byKey(const Key('settings-password-reset-button'));
      await tester.scrollUntilVisible(resetButton, 200);
      await tester.tap(resetButton);
      // Bounded pumps: the 60s cooldown timer keeps ticking, so
      // pumpAndSettle would never settle here.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(sentResetEmails, ['kaan@enano.app']);
      expect(find.byKey(const Key('settings-password-reset-notice')), findsOneWidget);
      expect(find.textContaining('Spam / Gereksiz'), findsOneWidget);
      expect(find.text('Tekrar gönder (60s)'), findsOneWidget);

      await tester.pump(const Duration(seconds: 59));
      expect(find.text('Tekrar gönder (1s)'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Şifre Sıfırlama Bağlantısı Gönder'), findsOneWidget);
    },
  );

  testWidgets('ProfileSettingsPage surfaces FirebaseAuthException diagnostic code on password reset failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileSettingsPage(
          uid: 'uid-1',
          email: 'kaan@enano.app',
          onSignOut: () async {},
          profileRepository: _FakeProfileDataSource(),
          friendsRepository: _FakeFriendsDataSource(),
          reportsRepository: _FakeReportsDataSource(),
          settingsStore: AppSettingsStore()..resetForTest(),
          sendPasswordReset: (_) async {
            throw FirebaseAuthException(code: 'too-many-requests');
          },
          packageMetadataLoader: () async => (
            version: '0.1.5',
            versionCode: 6,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final resetButton = find.byKey(const Key('settings-password-reset-button'));
    await tester.scrollUntilVisible(resetButton, 200);
    await tester.tap(resetButton);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-password-reset-notice')), findsOneWidget);
    expect(find.textContaining('(Kod: too-many-requests)'), findsOneWidget);
  });

  testWidgets('Blocked users and submitted reports sheets display real data and unblock', (
    tester,
  ) async {
    final friendsRepo = _FakeFriendsDataSource(
      blocked: const [
        FriendPerson(
          profile: ProfileRecord(
            uid: 'bob',
            displayName: 'Bob',
            username: 'bob_dev',
          ),
          state: FriendRelationshipState.blockedByMe,
        ),
      ],
    );
    final reportsRepo = _FakeReportsDataSource(
      reports: [
        SubmittedReportRecord(
          id: 'rep-1',
          subjectUid: 'bob',
          category: 'harassment',
          details: 'Taciz / Hakaret: Uygunsuz mesajlar',
          createdAt: DateTime(2026, 5, 12, 18, 45),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileSettingsPage(
          uid: 'uid-1',
          email: 'kaan@enano.app',
          onSignOut: () async {},
          profileRepository: _FakeProfileDataSource(),
          friendsRepository: friendsRepo,
          reportsRepository: reportsRepo,
          settingsStore: AppSettingsStore()..resetForTest(),
          packageMetadataLoader: () async => (
            version: '0.1.5',
            versionCode: 6,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final blockedTile = find.byKey(const Key('settings-blocked-users-tile'));
    await tester.scrollUntilVisible(blockedTile, 200);
    await tester.tap(blockedTile);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('blocked-user-row-bob')), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    await tester.tap(find.byKey(const Key('unblock-user-bob')));
    await tester.pumpAndSettle();

    expect(friendsRepo.unblockedUids, ['bob']);
    expect(find.byKey(const Key('blocked-users-empty')), findsOneWidget);

    Navigator.of(tester.element(find.byKey(const Key('blocked-users-empty')))).pop();
    await tester.pumpAndSettle();

    final reportsTile = find.byKey(const Key('settings-submitted-reports-tile'));
    await tester.scrollUntilVisible(reportsTile, 200);
    await tester.tap(reportsTile);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('submitted-report-card-rep-1')), findsOneWidget);
    expect(find.text('Taciz / Hakaret'), findsOneWidget);
    expect(find.text('Taciz / Hakaret: Uygunsuz mesajlar'), findsOneWidget);
  });

  testWidgets('Manual update check opens UpdateGatePage, handles up-to-date, and confirms sign out', (
    tester,
  ) async {
    // See above: real IO must run via runAsync in a testWidgets body.
    final tempDir =
        (await tester.runAsync(
          () => Directory.systemTemp.createTemp('enano_upd_'),
        ))!;
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final updateService = UpdateService(
      supportDirectoryProvider: () async => tempDir,
      cacheDirectoryProvider: () async => tempDir,
    );

    var remoteVersionCode = 6;
    var signOutCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileSettingsPage(
          uid: 'uid-1',
          email: 'kaan@enano.app',
          onSignOut: () async => signOutCalls += 1,
          profileRepository: _FakeProfileDataSource(),
          friendsRepository: _FakeFriendsDataSource(),
          reportsRepository: _FakeReportsDataSource(),
          settingsStore: AppSettingsStore()..resetForTest(),
          updateService: updateService,
          packageMetadataLoader: () async => (
            version: '0.1.5',
            versionCode: 6,
          ),
          manifestFetcher: () async => UpdateManifest(
            packageName: 'com.nerooo58.mobileapp',
            version: '0.1.6',
            versionCode: remoteVersionCode,
            minimumSupportedVersionCode: 1,
            apkUrl: Uri.parse('https://example.com/app.apk'),
            sha256:
                '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
            releaseNotes: 'Yenilikler',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final updateBtn = find.byKey(const Key('settings-check-update-button'));
    await tester.scrollUntilVisible(updateBtn, 200);
    await tester.tap(updateBtn);
    // Bounded pumps: check-update keeps timers/animations alive briefly.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Uygulamanız güncel.'), findsOneWidget);

    remoteVersionCode = 7;
    await tester.tap(updateBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(UpdateGatePage), findsOneWidget);

    await tester.tap(find.text('Daha sonra'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // The route pop animation needs a few more frames to leave the tree.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(UpdateGatePage), findsNothing);

    final signOutBtn = find.byKey(const Key('settings-sign-out-button'));
    await tester.scrollUntilVisible(signOutBtn, 200);
    await tester.tap(signOutBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-sign-out-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-sign-out-cancel')));
    await tester.pumpAndSettle();
    expect(signOutCalls, 0);

    await tester.tap(signOutBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-sign-out-confirm')));
    // Bounded pumps: after confirm the page runs popUntil, whose
    // animations keep pumpAndSettle from settling within its timeout.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(signOutCalls, 1);
  });
}

class _FakePresenceDataSource implements PresenceDataSource {
  int onlineCalls = 0;
  int offlineCalls = 0;

  @override
  Stream<PresenceRecord?> watchPresence(String uid) =>
      const Stream<PresenceRecord?>.empty();

  @override
  Future<void> setOnline(String uid) async {
    onlineCalls += 1;
  }

  @override
  Future<void> setOffline(String uid) async {
    offlineCalls += 1;
  }
}

class _FakeProfileDataSource implements ProfileDataSource {
  bool? lastVisibility;

  @override
  Future<PrivateProfileSettings> getOrCreatePrivateSettings({
    required String uid,
    required String email,
  }) async => PrivateProfileSettings(email: email, isPublic: true);

  @override
  Future<void> setProfileVisibility({
    required String uid,
    required String email,
    required bool isPublic,
  }) async {
    lastVisibility = isPublic;
  }

  @override
  Future<ProfileRecord?> getProfile(String uid) async => null;

  @override
  Stream<ProfileRecord?> watchProfile(String uid) =>
      const Stream<ProfileRecord?>.empty();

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
  }) => throw UnimplementedError();
}

class _FakeFriendsDataSource implements FriendsDataSource {
  _FakeFriendsDataSource({List<FriendPerson>? blocked})
    : _blocked = List<FriendPerson>.from(blocked ?? const <FriendPerson>[]);

  final List<FriendPerson> _blocked;
  final List<String> unblockedUids = <String>[];

  @override
  void clearCache() {}

  @override
  Future<FriendsSnapshot> loadOverview(
    String uid, {
    bool forceRefresh = false,
  }) async => FriendsSnapshot(blocked: List<FriendPerson>.from(_blocked));

  @override
  Future<void> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    unblockedUids.add(targetUid);
    _blocked.removeWhere((person) => person.uid == targetUid);
  }

  @override
  Future<void> acceptRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> cancelRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<void> declineRequest({
    required String currentUid,
    required String targetUid,
  }) async {}

  @override
  Future<int> loadIncomingCount(String uid) async => 0;

  @override
  Future<void> removeFriend({
    required String currentUid,
    required String targetUid,
  }) async {}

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
}

class _FakeReportsDataSource implements SubmittedReportsDataSource {
  _FakeReportsDataSource({List<SubmittedReportRecord>? reports})
    : _reports = reports ?? const <SubmittedReportRecord>[];

  final List<SubmittedReportRecord> _reports;

  @override
  Future<List<SubmittedReportRecord>> loadSubmittedReports(
    String reporterUid,
  ) async => _reports;
}
