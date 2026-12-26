import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/media/media_upload_service.dart';
import 'package:uygulama_projesi/core/theme/premium_theme.dart';
import 'package:uygulama_projesi/features/profile/profile_image.dart';
import 'package:uygulama_projesi/features/profile/profile_image_crop_page.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/profile/profile_pages.dart';

void main() {
  Widget buildTestApp(_FakeProfileDataSource repository) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ProfileEditPage(
                  uid: 'test-user',
                  repository: repository,
                ),
              ),
            ),
            child: const Text('Profili aç'),
          ),
        ),
      ),
    ),
  );

  testWidgets('new profile creation updates live preview and saves preset keys', (
    tester,
  ) async {
    final repository = _FakeProfileDataSource();
    await tester.pumpWidget(buildTestApp(repository));

    await tester.tap(find.text('Profili aç'));
    await tester.pumpAndSettle();

    expect(find.text('Profili Düzenle'), findsOneWidget);
    expect(find.text('ENANO'), findsOneWidget);
    expect(find.text('KART ÖNİZLEMESİ'), findsOneWidget);
    expect(find.text('Hazır Avatar Seçimi'), findsOneWidget);
    expect(find.text('Hazır Banner Seçimi'), findsOneWidget);

    for (final key in ['avatar-character-fox', 'banner-preset-ocean-rings']) {
      final option = find.byKey(Key(key));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
    }

    final avatarPreview = tester.widget<ProfileAvatar>(
      find.byKey(const Key('avatar-preview')),
    );
    expect(avatarPreview.character, 'fox');
    expect(avatarPreview.background, 'ocean');
    expect(avatarPreview.pattern, 'rings');
    expect(avatarPreview.badge, ProfileAvatarCatalog.defaultBadge);

    final bannerPreview = tester.widget<ProfileBanner>(
      find.byKey(const Key('banner-preview')),
    );
    expect(bannerPreview.background, 'ocean');
    expect(bannerPreview.pattern, 'rings');

    final displayName = find.byKey(const Key('profile-display-name'));
    await tester.ensureVisible(displayName);
    await tester.enterText(displayName, 'Ada Lovelace');
    final username = find.byKey(const Key('profile-username'));
    await tester.ensureVisible(username);
    await tester.enterText(username, '@ada_dev');
    final bio = find.byKey(const Key('profile-bio'));
    await tester.ensureVisible(bio);
    await tester.enterText(bio, 'Merhaba ENANO');
    await tester.pump();

    final usernameField = tester.widget<TextField>(
      find.descendant(of: username, matching: find.byType(TextField)),
    );
    expect(usernameField.decoration?.prefixText, isNull);
    expect(usernameField.controller?.text, 'ada_dev');
    expect(
      find.descendant(
        of: find.byType(PremiumGlassPanel).first,
        matching: find.text('@ada_dev'),
      ),
      findsOneWidget,
    );

    final save = find.byKey(const Key('profile-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repository.saveCalls, 1);
    expect(repository.lastPlan?.shouldRunUsernameBatch, isTrue);
    expect(repository.saved, {
      'uid': 'test-user',
      'displayName': 'Ada Lovelace',
      'bio': 'Merhaba ENANO',
      'username': 'ada_dev',
      'avatarCharacter': 'fox',
      'avatarBackground': 'ocean',
      'avatarPattern': 'rings',
      'profileBadge': 'none',
    });
    expect(find.text('Değişiklikler başarıyla kaydedildi.'), findsOneWidget);
  });

  testWidgets(
    'locked username during 48h cooldown still allows saving other fields',
    (tester) async {
      final initialProfile = ProfileRecord(
        uid: 'test-user',
        displayName: 'Eski Ad',
        username: 'ada_dev',
        bio: 'Eski biyografi',
        avatarCharacter: 'astronaut',
        avatarBackground: 'violet',
        avatarPattern: 'solid',
        profileBadge: 'none',
        usernameChangedAt: DateTime.now().subtract(const Duration(minutes: 2)),
      );
      final repository = _FakeProfileDataSource(initialProfile: initialProfile);
      await tester.pumpWidget(buildTestApp(repository));

      await tester.tap(find.text('Profili aç'));
      await tester.pumpAndSettle();

      final usernameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('profile-username')),
          matching: find.byType(TextField),
        ),
      );
      expect(usernameField.readOnly, isTrue);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(
        find.textContaining('sonra tekrar değiştirilebilir'),
        findsOneWidget,
      );

      final initialSaveButton = tester.widget<PremiumGradientButton>(
        find.byKey(const Key('profile-save')),
      );
      expect(initialSaveButton.onPressed, isNull);

      final avatarOption = find.byKey(const Key('avatar-character-cat'));
      await tester.ensureVisible(avatarOption);
      await tester.tap(avatarOption);
      await tester.pump();

      final bannerOption = find.byKey(
        const Key('banner-preset-cyan-diagonal'),
      );
      await tester.ensureVisible(bannerOption);
      await tester.tap(bannerOption);
      await tester.pump();

      final displayName = find.byKey(const Key('profile-display-name'));
      await tester.ensureVisible(displayName);
      await tester.enterText(displayName, 'Yeni Ad');

      final bio = find.byKey(const Key('profile-bio'));
      await tester.ensureVisible(bio);
      await tester.enterText(bio, 'Güncel biyografi');
      await tester.pump();

      final enabledSaveButton = tester.widget<PremiumGradientButton>(
        find.byKey(const Key('profile-save')),
      );
      expect(enabledSaveButton.onPressed, isNotNull);

      final save = find.byKey(const Key('profile-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(repository.saveCalls, 1);
      expect(repository.lastPlan?.usernameDecision.action, ProfileUsernameAction.unchanged);
      expect(repository.lastPlan?.shouldRunUsernameBatch, isFalse);
      expect(repository.saved, {
        'uid': 'test-user',
        'displayName': 'Yeni Ad',
        'bio': 'Güncel biyografi',
        'username': 'ada_dev',
        'avatarCharacter': 'cat',
        'avatarBackground': 'cyan',
        'avatarPattern': 'diagonal',
        'profileBadge': 'none',
      });
      expect(find.text('Değişiklikler başarıyla kaydedildi.'), findsOneWidget);

      final postSaveButton = tester.widget<PremiumGradientButton>(
        find.byKey(const Key('profile-save')),
      );
      expect(postSaveButton.onPressed, isNull);
    },
  );

  testWidgets('edit page omits fake level badges and camera upload icons', (
    tester,
  ) async {
    final repository = _FakeProfileDataSource();
    await tester.pumpWidget(buildTestApp(repository));

    await tester.tap(find.text('Profili aç'));
    await tester.pumpAndSettle();

    expect(find.textContaining('LVL'), findsNothing);
    expect(find.byIcon(Icons.camera_alt), findsNothing);
    expect(find.byIcon(Icons.camera_alt_outlined), findsNothing);
    expect(find.byIcon(Icons.add_a_photo), findsNothing);
    expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
  });

  testWidgets('uploading avatar and banner opens ProfileImageCropPage, uploads PNG under 5MB, and recovers cleanly if cancelled', (
    tester,
  ) async {
    final repository = _FakeProfileDataSource();
    final media = _FakeMediaUploadDataSource(
      pickedPhoto: PickedPhotoData(
        bytes: _tinyValidPngBytes,
        filename: 'source.png',
        extension: 'png',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileEditPage(
          uid: 'test-user',
          repository: repository,
          mediaService: media,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap avatar upload -> opens ProfileImageCropPage -> cancel resets loading state.
    final avatarBtn = find.byKey(const Key('profile-upload-photo-button'));
    await tester.ensureVisible(avatarBtn);
    await tester.tap(avatarBtn);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileImageCropPage), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(media.uploadedPhotos, isEmpty);

    // Tap banner upload -> confirms crop -> validates PNG & uploads to Cloudinary.
    final bannerBtn = find.byKey(const Key('profile-upload-banner-button'));
    await tester.ensureVisible(bannerBtn);
    await tester.tap(bannerBtn);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileImageCropPage), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-crop-confirm-button')));
    // RepaintBoundary.toImage completes on the real event loop, which
    // testWidgets pauses; runAsync lets the capture finish and pop.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(media.uploadedPhotos.length, 1);
    expect(media.uploadedPhotos.single.extension, 'png');
    expect(media.uploadedPhotos.single.bytes.length, lessThanOrEqualTo(5 * 1024 * 1024));
  });
}

// Minimal 1x1 transparent PNG.
final Uint8List _tinyValidPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class _FakeMediaUploadDataSource implements MediaUploadDataSource {
  _FakeMediaUploadDataSource({required this.pickedPhoto});

  final PickedPhotoData pickedPhoto;
  final List<PickedPhotoData> uploadedPhotos = <PickedPhotoData>[];

  @override
  bool get isConfigured => true;

  @override
  Future<PickedPhotoData?> pickPhoto(PhotoPickSource source) async => pickedPhoto;

  @override
  Future<String> uploadPhoto({
    required PickedPhotoData photo,
    required String folder,
  }) async {
    uploadedPhotos.add(photo);
    return 'https://res.cloudinary.com/demo/image/upload/v1/$folder/${photo.filename}';
  }

  @override
  Future<String?> pickAndUploadPhoto({
    required PhotoPickSource source,
    required String folder,
  }) async => uploadPhoto(photo: pickedPhoto, folder: folder);
}

class _FakeProfileDataSource implements ProfileDataSource {
  _FakeProfileDataSource({ProfileRecord? initialProfile})
    : _profile = initialProfile;

  ProfileRecord? _profile;
  Map<String, Object?>? saved;
  ProfileSavePlan? lastPlan;
  int saveCalls = 0;

  @override
  Stream<ProfileRecord?> watchProfile(String uid) => Stream.value(_profile);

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
    saveCalls += 1;
    final plan = ProfileSavePlan.create(
      displayName: displayName,
      bio: bio,
      currentUsername: _profile?.username,
      requestedUsername: username,
      usernameChangedAt: _profile?.usernameChangedAt,
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: photoUrl,
      bannerUrl: bannerUrl,
      clearPhotoUrl: clearPhotoUrl,
      clearBannerUrl: clearBannerUrl,
    );
    lastPlan = plan;

    final cleanName = plan.detailsFields['displayName']! as String;
    final cleanBio = plan.detailsFields['bio']! as String;
    final updatedUsername = plan.shouldRunUsernameBatch
        ? plan.usernameDecision.normalizedUsername
        : _profile?.username;
    final updatedChangedAt = plan.shouldRunUsernameBatch
        ? DateTime.now()
        : _profile?.usernameChangedAt;
    final resolvedPhotoUrl = clearPhotoUrl
        ? null
        : (photoUrl ?? _profile?.photoUrl);
    final resolvedBannerUrl = clearBannerUrl
        ? null
        : (bannerUrl ?? _profile?.bannerUrl);

    saved = {
      'uid': uid,
      'displayName': cleanName,
      'bio': cleanBio,
      'username': updatedUsername,
      'avatarCharacter': avatarCharacter,
      'avatarBackground': avatarBackground,
      'avatarPattern': avatarPattern,
      'profileBadge': profileBadge,
      if (clearPhotoUrl || photoUrl != null) 'photoUrl': resolvedPhotoUrl,
      if (clearBannerUrl || bannerUrl != null) 'bannerUrl': resolvedBannerUrl,
    };

    final nextProfile = ProfileRecord(
      uid: uid,
      displayName: cleanName,
      username: updatedUsername,
      bio: cleanBio,
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: resolvedPhotoUrl,
      bannerUrl: resolvedBannerUrl,
      usernameChangedAt: updatedChangedAt,
    );
    _profile = nextProfile;

    return ProfileSaveResult(
      profileSaved: true,
      usernameUpdated: plan.shouldRunUsernameBatch,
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
