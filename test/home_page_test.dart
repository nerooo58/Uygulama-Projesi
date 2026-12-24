import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/friends/friends_model.dart';
import 'package:uygulama_projesi/features/home/home_page.dart';
import 'package:uygulama_projesi/features/profile/profile_image.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

void main() {
  Widget buildHome({
    required _FakeProfileDataSource repository,
    required Future<void> Function() onSignOut,
    _FakeFriendsDataSource? friendsRepository,
    Future<String> Function()? versionLoader,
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
        versionLoader: versionLoader ?? () async => '1.2.3',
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
    expect(find.byKey(const Key('home-notifications-button')), findsOneWidget);
    expect(find.byKey(const Key('home-notifications-badge')), findsNothing);
    expect(find.byKey(const Key('home-add-friend-button')), findsOneWidget);
    expect(find.byKey(const Key('home-create-server-button')), findsOneWidget);
    expect(find.byKey(const Key('home-settings-button')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.byKey(const Key('home-create-server-button')));
    await tester.pumpAndSettle();
    expect(find.text('Yakında'), findsOneWidget);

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

    await tester.tap(find.byKey(const Key('home-notifications-button')));
    await tester.pumpAndSettle();
    expect(find.text('Bildirimler'), findsOneWidget);
  });

  testWidgets('narrow 360px phone top bar fits menu, ENANO, and all 3 right buttons cleanly', (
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
    expect(find.byKey(const Key('home-notifications-button')), findsOneWidget);
    expect(find.byKey(const Key('home-add-friend-button')), findsOneWidget);
    expect(find.byKey(const Key('home-create-server-button')), findsOneWidget);
    expect(find.text('ENANO'), findsOneWidget);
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
      addTearDown(repository.dispose);
      var signOutCount = 0;
      await tester.pumpWidget(
        buildHome(
          repository: repository,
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
      expect(find.text('Yakında'), findsOneWidget);

      await tester.tap(find.byKey(const Key('home-menu-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer-sign-out-button')));
      await tester.pumpAndSettle();
      expect(signOutCount, 1);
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

  @override
  Future<FriendsSnapshot> loadOverview(String uid) async =>
      const FriendsSnapshot();

  @override
  Future<int> loadIncomingCount(String uid) async => incomingCount;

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
