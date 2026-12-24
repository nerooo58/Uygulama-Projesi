import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/profile/profile_image.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';
import 'package:uygulama_projesi/features/profile/profile_pages.dart';

void main() {
  testWidgets('avatar selections and profile fields save together', (
    tester,
  ) async {
    final repository = _FakeProfileDataSource();
    await tester.pumpWidget(
      MaterialApp(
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
      ),
    );

    await tester.tap(find.text('Profili aç'));
    await tester.pumpAndSettle();
    expect(find.text('Avatar galerisi'), findsOneWidget);

    for (final key in [
      'avatar-character-fox',
      'avatar-background-ocean',
      'avatar-pattern-dots',
      'avatar-badge-star',
    ]) {
      final option = find.byKey(Key(key));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pump();
    }

    final preview = tester.widget<ProfileAvatar>(
      find.byKey(const Key('avatar-preview')),
    );
    expect(preview.character, 'fox');
    expect(preview.background, 'ocean');
    expect(preview.pattern, 'dots');
    expect(preview.badge, 'star');

    final displayName = find.byKey(const Key('profile-display-name'));
    await tester.ensureVisible(displayName);
    await tester.enterText(displayName, 'Ada Lovelace');
    final username = find.byKey(const Key('profile-username'));
    await tester.ensureVisible(username);
    await tester.enterText(username, '@ada_dev');
    final bio = find.byKey(const Key('profile-bio'));
    await tester.ensureVisible(bio);
    await tester.enterText(bio, 'Merhaba ENANO');

    final save = find.byKey(const Key('profile-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repository.saved, isNotNull);
    expect(repository.saved, {
      'uid': 'test-user',
      'displayName': 'Ada Lovelace',
      'bio': 'Merhaba ENANO',
      'username': 'ada_dev',
      'avatarCharacter': 'fox',
      'avatarBackground': 'ocean',
      'avatarPattern': 'dots',
      'profileBadge': 'star',
    });
  });
}

class _FakeProfileDataSource implements ProfileDataSource {
  Map<String, Object?>? saved;

  @override
  Stream<ProfileRecord?> watchProfile(String uid) => Stream.value(null);

  @override
  Future<ProfileRecord?> getProfile(String uid) async => null;

  @override
  Future<void> saveProfile({
    required String uid,
    required String displayName,
    required String bio,
    required String? username,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
  }) async {
    saved = {
      'uid': uid,
      'displayName': displayName.trim(),
      'bio': bio.trim(),
      'username': ProfileUsernamePolicy.normalize(username),
      'avatarCharacter': avatarCharacter,
      'avatarBackground': avatarBackground,
      'avatarPattern': avatarPattern,
      'profileBadge': profileBadge,
    };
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
