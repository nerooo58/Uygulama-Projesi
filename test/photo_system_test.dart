import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:uygulama_projesi/core/media/chat_photo_attachment.dart';
import 'package:uygulama_projesi/core/media/cloudinary_config.dart';
import 'package:uygulama_projesi/core/media/media_upload_service.dart';
import 'package:uygulama_projesi/core/media/photo_composer_sheet.dart';
import 'package:uygulama_projesi/core/media/photo_quota_repository.dart';
import 'package:uygulama_projesi/core/media/photo_viewer_page.dart';
import 'package:uygulama_projesi/features/chat/chat_model.dart';
import 'package:uygulama_projesi/features/profile/profile_image.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/profile/profile_pages.dart';
import 'package:uygulama_projesi/features/servers/server_model.dart';

void main() {
  // Real minimal 1x1 transparent PNG (decodable). The old fixture was only
  // the PNG signature + 4 junk bytes, which dart:ui cannot decode and which
  // made the crop page throw "Invalid image data".
  final validPngHeader = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  group('CloudinaryConfig & MediaUploadService', () {
    test('empty Cloudinary config reports clear Turkish error message', () async {
      final service = MediaUploadService(
        cloudNameOverride: '',
        uploadPresetOverride: '',
        pickerOverride: (_) async => PickedPhotoData(
          bytes: validPngHeader,
          filename: 'pic.png',
          extension: 'png',
        ),
      );

      expect(service.isConfigured, isFalse);
      await expectLater(
        service.pickAndUploadPhoto(
          source: PhotoPickSource.gallery,
          folder: CloudinaryConfig.chatFolder,
        ),
        throwsA(
          isA<MediaUploadException>().having(
            (e) => e.message,
            'message',
            CloudinaryConfig.notConfiguredMessage,
          ),
        ),
      );
    });

    test('rejects >5 MB files and disallowed file formats', () {
      expect(
        MediaUploadService.extractAllowedExtension(filename: 'document.pdf'),
        isNull,
      );
      expect(
        MediaUploadService.extractAllowedExtension(filename: 'clip.mp4'),
        isNull,
      );
      expect(
        MediaUploadService.extractAllowedExtension(filename: 'archive.zip'),
        isNull,
      );
      expect(
        MediaUploadService.extractAllowedExtension(filename: 'shot.webp'),
        'webp',
      );

      final oversized = PickedPhotoData(
        bytes: Uint8List(MediaUploadService.maxFileSizeBytes + 1),
        filename: 'huge.jpg',
        extension: 'jpg',
      );
      expect(
        () => MediaUploadService.validatePhoto(oversized),
        throwsA(
          isA<MediaUploadException>().having(
            (e) => e.code,
            'code',
            'file-too-large',
          ),
        ),
      );

      final badExt = PickedPhotoData(
        bytes: validPngHeader,
        filename: 'malware.pdf',
        extension: 'pdf',
      );
      expect(
        () => MediaUploadService.validatePhoto(badExt),
        throwsA(
          isA<MediaUploadException>().having(
            (e) => e.code,
            'code',
            'unsupported-format',
          ),
        ),
      );
    });

    test('uploads multipart unsigned request to Cloudinary and validates URL', () async {
      late Uri capturedUrl;
      late String capturedBody;

      final client = MockClient((request) async {
        capturedUrl = request.url;
        capturedBody = utf8.decode(request.bodyBytes, allowMalformed: true);
        return http.Response(
          jsonEncode(<String, Object?>{
            'secure_url':
                'https://res.cloudinary.com/enano-demo/image/upload/v1/enano/chat_24h/photo.png',
          }),
          200,
        );
      });

      final service = MediaUploadService(
        httpClient: client,
        cloudNameOverride: 'enano-demo',
        uploadPresetOverride: 'enano_unsigned',
        pickerOverride: (_) async => PickedPhotoData(
          bytes: validPngHeader,
          filename: 'photo.png',
          extension: 'png',
        ),
      );

      final url = await service.pickAndUploadPhoto(
        source: PhotoPickSource.gallery,
        folder: CloudinaryConfig.chatFolder,
      );

      expect(
        capturedUrl.toString(),
        'https://api.cloudinary.com/v1_1/enano-demo/image/upload',
      );
      expect(capturedBody, contains('enano_unsigned'));
      expect(capturedBody, contains(CloudinaryConfig.chatFolder));
      expect(
        url,
        'https://res.cloudinary.com/enano-demo/image/upload/v1/enano/chat_24h/photo.png',
      );
    });
  });

  group('PhotoComposerSheet & Daily 15 Quota', () {
    testWidgets('shows unconfigured warning when Cloudinary defines are missing', (
      tester,
    ) async {
      final quotaRepo = _FakePhotoQuotaRepo(usedCount: 2);
      final unconfiguredMedia = _FakeMediaService(
        configured: false,
        nextPhoto: PickedPhotoData(
          bytes: validPngHeader,
          filename: 'pic.png',
          extension: 'png',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPhotoComposerSheet(
                  context: context,
                  currentUid: 'alice',
                  mediaService: unconfiguredMedia,
                  quotaRepository: quotaRepo,
                  onSendPhoto: ({required caption, required imageUrl, required imageExpiresAt}) async {},
                ),
                child: const Text('Aç'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('photo-config-warning')), findsOneWidget);
      expect(find.text(CloudinaryConfig.notConfiguredMessage), findsOneWidget);
    });

    testWidgets('tracks remaining 15/day quota, sends photo, and blocks at 15/15', (
      tester,
    ) async {
      final quotaRepo = _FakePhotoQuotaRepo(usedCount: 14);
      final media = _FakeMediaService(
        configured: true,
        nextPhoto: PickedPhotoData(
          bytes: validPngHeader,
          filename: 'cam.png',
          extension: 'png',
        ),
        uploadedUrl:
            'https://res.cloudinary.com/demo/image/upload/v1/enano/chat_24h/cam.png',
      );
      final sent = <({String caption, String url, DateTime expiresAt})>[];
      final fixedNow = DateTime.utc(2026, 12, 25, 10, 0);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPhotoComposerSheet(
                  context: context,
                  currentUid: 'alice',
                  mediaService: media,
                  quotaRepository: quotaRepo,
                  nowProvider: () => fixedNow,
                  onSendPhoto: ({
                    required caption,
                    required imageUrl,
                    required imageExpiresAt,
                  }) async {
                    sent.add((
                      caption: caption,
                      url: imageUrl,
                      expiresAt: imageExpiresAt,
                    ));
                  },
                ),
                child: const Text('Aç'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();

      expect(find.text('Bugün kalan: 1/15'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-pick-gallery-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('photo-caption-input')),
        'Deneme kare',
      );
      await tester.tap(find.byKey(const Key('photo-send-button')));
      await tester.pumpAndSettle();

      expect(media.uploadedFolders, [CloudinaryConfig.chatFolder]);
      expect(sent.length, 1);
      expect(sent.first.caption, 'Deneme kare');
      expect(
        sent.first.url,
        'https://res.cloudinary.com/demo/image/upload/v1/enano/chat_24h/cam.png',
      );
      expect(
        sent.first.expiresAt,
        fixedNow.add(const Duration(hours: 24)),
      );

      // Reopen when quota is now 15/15 -> exhausted warning blocks selection.
      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();
      expect(find.text('Bugün kalan: 0/15'), findsOneWidget);
      expect(
        find.byKey(const Key('photo-quota-exhausted-warning')),
        findsOneWidget,
      );
      expect(find.text('Günlük 15 fotoğraf hakkınız doldu.'), findsOneWidget);
    });
  });

  group('24h Expiration & Fullscreen Viewer', () {
    testWidgets('expired photo renders placeholder without Image.network and active opens viewer', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 12, 25, 12, 0);
      final expiredChat = ChatMessageRecord(
        id: 'dm-exp',
        senderUid: 'alice',
        text: '',
        imageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/a.png',
        imageExpiresAt: now.subtract(const Duration(minutes: 1)),
      );
      final activeServer = ServerChannelMessageRecord(
        id: 'srv-act',
        senderUid: 'bob',
        text: 'Selam',
        imageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/b.png',
        imageExpiresAt: now.add(const Duration(hours: 23)),
      );

      expect(expiredChat.isImageExpiredAt(now), isTrue);
      expect(activeServer.isImageExpiredAt(now), isFalse);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ChatPhotoAttachment(
                  messageId: expiredChat.id,
                  imageUrl: expiredChat.imageUrl!,
                  isExpired: expiredChat.isImageExpiredAt(now),
                ),
                ChatPhotoAttachment(
                  messageId: activeServer.id,
                  imageUrl: activeServer.imageUrl!,
                  isExpired: activeServer.isImageExpiredAt(now),
                  caption: activeServer.text,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('expired-photo-dm-exp')), findsOneWidget);
      expect(find.text('Fotoğrafın süresi doldu (24 saat)'), findsOneWidget);
      // Only the non-expired message constructs an Image.network widget.
      expect(find.byType(Image), findsOneWidget);

      await tester.tap(find.byKey(const Key('chat-photo-thumb-srv-act')));
      await tester.pumpAndSettle();

      expect(find.byType(PhotoViewerPage), findsOneWidget);
      expect(find.byKey(const Key('photo-viewer-interactive')), findsOneWidget);
      expect(find.text('Selam'), findsOneWidget);
    });
  });

  group('Profile Photo & Banner Upload', () {
    testWidgets('uploads custom photo/banner to enano/profiles and clears on preset tap', (
      tester,
    ) async {
      final profileRepo = _FakeProfileRepo(
        initialProfile: const ProfileRecord(
          uid: 'alice',
          displayName: 'Alice',
          username: 'alice_dev',
        ),
      );
      final media = _FakeMediaService(
        configured: true,
        nextPhoto: PickedPhotoData(
          bytes: validPngHeader,
          filename: 'avatar.png',
          extension: 'png',
        ),
        uploadedUrl:
            'https://res.cloudinary.com/demo/image/upload/v1/enano/profiles/alice.png',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileEditPage(
            uid: 'alice',
            repository: profileRepo,
            mediaService: media,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Upload custom avatar photo.
      final uploadPhotoBtn = find.byKey(const Key('profile-upload-photo-button'));
      await tester.ensureVisible(uploadPhotoBtn);
      await tester.tap(uploadPhotoBtn);
      await tester.pumpAndSettle();

      // Avatar picker opens the crop page; confirm to upload the cropped PNG.
      expect(find.byKey(const Key('profile-image-crop-page')), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-crop-confirm-button')));
      // RepaintBoundary.toImage completes on the real event loop, which
      // testWidgets pauses; runAsync lets the capture finish and pop.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();

      // Upload custom banner.
      final uploadBannerBtn = find.byKey(
        const Key('profile-upload-banner-button'),
      );
      await tester.ensureVisible(uploadBannerBtn);
      await tester.tap(uploadBannerBtn);
      await tester.pumpAndSettle();

      // Banner picker also opens the crop page; confirm to upload.
      expect(find.byKey(const Key('profile-image-crop-page')), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-crop-confirm-button')));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();

      expect(media.uploadedFolders, [
        CloudinaryConfig.profileFolder,
        CloudinaryConfig.profileFolder,
      ]);

      final avatarPreview = tester.widget<ProfileAvatar>(
        find.byKey(const Key('avatar-preview')),
      );
      final bannerPreview = tester.widget<ProfileBanner>(
        find.byKey(const Key('banner-preview')),
      );
      expect(
        avatarPreview.photoUrl,
        'https://res.cloudinary.com/demo/image/upload/v1/enano/profiles/alice.png',
      );
      expect(
        bannerPreview.bannerUrl,
        'https://res.cloudinary.com/demo/image/upload/v1/enano/profiles/alice.png',
      );

      // Save custom photo & banner URLs.
      final saveBtn = find.byKey(const Key('profile-save'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(
        profileRepo.current?.photoUrl,
        'https://res.cloudinary.com/demo/image/upload/v1/enano/profiles/alice.png',
      );
      expect(
        profileRepo.current?.bannerUrl,
        'https://res.cloudinary.com/demo/image/upload/v1/enano/profiles/alice.png',
      );

      // Selecting a preset avatar & banner clears custom photoUrl / bannerUrl.
      final presetAvatar = find.byKey(const Key('avatar-character-fox'));
      await tester.ensureVisible(presetAvatar);
      await tester.tap(presetAvatar);
      await tester.pumpAndSettle();

      final presetBanner = find.byKey(const Key('banner-preset-cyan-diagonal'));
      await tester.ensureVisible(presetBanner);
      await tester.tap(presetBanner);
      await tester.pumpAndSettle();

      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(profileRepo.current?.photoUrl, isNull);
      expect(profileRepo.current?.bannerUrl, isNull);
      expect(profileRepo.lastClearPhotoUrl, isTrue);
      expect(profileRepo.lastClearBannerUrl, isTrue);
    });
  });
}

class _FakeMediaService implements MediaUploadDataSource {
  _FakeMediaService({
    required this.configured,
    this.nextPhoto,
    this.uploadedUrl =
        'https://res.cloudinary.com/demo/image/upload/v1/enano/chat_24h/photo.png',
  });

  final bool configured;
  final PickedPhotoData? nextPhoto;
  final String uploadedUrl;
  final List<String> uploadedFolders = <String>[];

  @override
  bool get isConfigured => configured;

  @override
  Future<PickedPhotoData?> pickPhoto(PhotoPickSource source) async => nextPhoto;

  @override
  Future<String> uploadPhoto({
    required PickedPhotoData photo,
    required String folder,
  }) async {
    if (!configured) {
      throw const MediaUploadException(
        CloudinaryConfig.notConfiguredMessage,
        code: 'cloudinary-not-configured',
      );
    }
    uploadedFolders.add(folder);
    return uploadedUrl;
  }

  @override
  Future<String?> pickAndUploadPhoto({
    required PhotoPickSource source,
    required String folder,
  }) async {
    if (!configured) {
      throw const MediaUploadException(
        CloudinaryConfig.notConfiguredMessage,
        code: 'cloudinary-not-configured',
      );
    }
    final picked = await pickPhoto(source);
    if (picked == null) return null;
    return uploadPhoto(photo: picked, folder: folder);
  }
}

class _FakePhotoQuotaRepo implements PhotoQuotaDataSource {
  _FakePhotoQuotaRepo({this.usedCount = 0});

  int usedCount;

  @override
  Future<PhotoQuotaState> getTodayQuota(String uid) async => PhotoQuotaState(
    dateKey: '2026-12-25',
    usedCount: usedCount,
  );

  @override
  Future<PhotoQuotaState> consumeQuotaSlot(String uid) async {
    if (usedCount >= PhotoQuotaLimits.dailyLimit) {
      throw const PhotoQuotaException(
        'Günlük 15 fotoğraf hakkınız doldu.',
        code: 'daily-quota-exceeded',
      );
    }
    usedCount += 1;
    return PhotoQuotaState(
      dateKey: '2026-12-25',
      usedCount: usedCount,
    );
  }
}

class _FakeProfileRepo implements ProfileDataSource {
  _FakeProfileRepo({ProfileRecord? initialProfile})
    : current = initialProfile;

  ProfileRecord? current;
  bool lastClearPhotoUrl = false;
  bool lastClearBannerUrl = false;

  @override
  Stream<ProfileRecord?> watchProfile(String uid) => Stream.value(current);

  @override
  Future<ProfileRecord?> getProfile(String uid) async => current;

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
    lastClearPhotoUrl = clearPhotoUrl;
    lastClearBannerUrl = clearBannerUrl;
    final nextPhotoUrl = clearPhotoUrl ? null : (photoUrl ?? current?.photoUrl);
    final nextBannerUrl = clearBannerUrl
        ? null
        : (bannerUrl ?? current?.bannerUrl);
    final next = ProfileRecord(
      uid: uid,
      displayName: displayName.trim(),
      username: ProfileUsernamePolicy.normalize(username),
      bio: bio.trim(),
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: nextPhotoUrl,
      bannerUrl: nextBannerUrl,
      usernameChangedAt: current?.usernameChangedAt,
    );
    current = next;
    return ProfileSaveResult(
      profileSaved: true,
      usernameUpdated: false,
      savedProfile: next,
    );
  }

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
  }) async {}
}
