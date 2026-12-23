import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

void main() {
  group('PrivateProfileSettings', () {
    test('defaults missing visibility to private', () {
      final settings = PrivateProfileSettings.fromData(const {
        'email': 'owner@example.com',
      });
      expect(settings.email, 'owner@example.com');
      expect(settings.isPublic, isFalse);
    });

    test('recognizes public visibility only when explicitly set', () {
      expect(
        PrivateProfileSettings.fromData(const {
          'profileVisibility': 'public',
        }).isPublic,
        isTrue,
      );
      expect(
        PrivateProfileSettings.fromData(const {
          'profileVisibility': 'unexpected',
        }).isPublic,
        isFalse,
      );
    });
  });

  test(
    'parses profile data and applies preset avatar defaults to legacy documents',
    () {
      final profile = ProfileRecord.fromData('uid-1', {
        'displayName': 'Ada',
        'username': 'ada',
        'bio': 'Hello',
        'usernameChangedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1)),
      });

      expect(profile.uid, 'uid-1');
      expect(profile.displayName, 'Ada');
      expect(profile.avatarCharacter, ProfileAvatarCatalog.defaultCharacter);
      expect(profile.avatarBackground, ProfileAvatarCatalog.defaultBackground);
      expect(profile.avatarPattern, ProfileAvatarCatalog.defaultPattern);
      expect(profile.profileBadge, ProfileAvatarCatalog.defaultBadge);
      expect(profile.usernameChangedAt?.toUtc(), DateTime.utc(2026, 1, 1));
    },
  );

  test('avatar catalog contains only preset small-value keys', () {
    expect(
      ProfileAvatarCatalog.containsSelection(
        character: 'fox',
        background: 'ocean',
        pattern: 'dots',
        badge: 'star',
      ),
      isTrue,
    );
    expect(
      ProfileAvatarCatalog.containsSelection(
        character: 'https://example.invalid/avatar.png',
        background: 'ocean',
        pattern: 'dots',
        badge: 'star',
      ),
      isFalse,
    );
  });

  test('username normalization matches the lowercase client claim format', () {
    expect(ProfileUsernamePolicy.normalize('  @Ada_Dev  '), 'ada_dev');
    expect(ProfileUsernamePolicy.isValid('ada_dev'), isTrue);
    expect(ProfileUsernamePolicy.isValid('admin'), isFalse);
    expect(ProfileUsernamePolicy.isValid('ab'), isFalse);
  });
}
