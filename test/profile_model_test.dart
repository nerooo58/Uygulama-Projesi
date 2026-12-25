import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

void main() {
  group('PrivateProfileSettings', () {
    test('defaults missing visibility to public', () {
      final settings = PrivateProfileSettings.fromData(const {
        'email': 'owner@example.com',
      });
      expect(settings.email, 'owner@example.com');
      expect(settings.isPublic, isTrue);
    });

    test('recognizes public visibility unless explicitly private or invalid', () {
      expect(
        PrivateProfileSettings.fromData(const {
          'profileVisibility': 'public',
        }).isPublic,
        isTrue,
      );
      expect(
        PrivateProfileSettings.fromData(const {
          'profileVisibility': 'private',
        }).isPublic,
        isFalse,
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

  group('ProfileAvatarCatalog presets', () {
    test('defines exactly 4 preset avatars using allowed character keys', () {
      expect(ProfileAvatarCatalog.presetAvatars, hasLength(4));
      for (final preset in ProfileAvatarCatalog.presetAvatars) {
        expect(
          ProfileAvatarCatalog.characters.contains(preset.key),
          isTrue,
          reason: '${preset.key} must be an allowed character key',
        );
      }
      expect(
        ProfileAvatarCatalog.presetAvatars.map((item) => item.key).toSet(),
        hasLength(4),
      );
    });

    test(
      'defines exactly 4 preset banners using allowed background and pattern keys',
      () {
        expect(ProfileAvatarCatalog.presetBanners, hasLength(4));
        for (final banner in ProfileAvatarCatalog.presetBanners) {
          expect(
            ProfileAvatarCatalog.backgrounds.contains(banner.background),
            isTrue,
            reason: '${banner.background} must be an allowed background key',
          );
          expect(
            ProfileAvatarCatalog.patterns.contains(banner.pattern),
            isTrue,
            reason: '${banner.pattern} must be an allowed pattern key',
          );
          expect(
            ProfileAvatarCatalog.containsSelection(
              character: ProfileAvatarCatalog.defaultCharacter,
              background: banner.background,
              pattern: banner.pattern,
              badge: ProfileAvatarCatalog.defaultBadge,
            ),
            isTrue,
          );
        }
        expect(
          ProfileAvatarCatalog.presetBanners.map((item) => item.id).toSet(),
          hasLength(4),
        );
      },
    );
  });

  group('ProfileUsernamePolicy cooldown', () {
    test('computes remaining cooldown and formats Turkish message', () {
      final changedAt = DateTime.utc(2026, 6, 1, 10, 0);
      final now = DateTime.utc(2026, 6, 1, 10, 2);
      final remaining = ProfileUsernamePolicy.remainingCooldown(
        changedAt,
        now: now,
      );

      expect(remaining, const Duration(hours: 47, minutes: 58));
      expect(ProfileUsernamePolicy.isInCooldown(changedAt, now: now), isTrue);
      expect(
        ProfileUsernamePolicy.formatCooldown(remaining),
        '47s 58dk sonra tekrar değiştirilebilir',
      );
      expect(
        ProfileUsernamePolicy.formatCooldown(
          const Duration(minutes: 12, seconds: 5),
        ),
        '12dk 5sn sonra tekrar değiştirilebilir',
      );
      expect(
        ProfileUsernamePolicy.formatCooldown(const Duration(seconds: 45)),
        '45sn sonra tekrar değiştirilebilir',
      );
    });

    test('returns zero cooldown once 48 hours have elapsed', () {
      final changedAt = DateTime.utc(2026, 6, 1, 10, 0);
      final afterCooldown = DateTime.utc(2026, 6, 3, 11, 0);

      expect(
        ProfileUsernamePolicy.remainingCooldown(changedAt, now: afterCooldown),
        Duration.zero,
      );
      expect(
        ProfileUsernamePolicy.isInCooldown(changedAt, now: afterCooldown),
        isFalse,
      );
    });
  });

  group('ProfileSavePlan', () {
    test(
      'skips username reservation batch when normalized username is unchanged during cooldown',
      () {
        final changedAt = DateTime.utc(2026, 6, 1, 10, 0);
        final now = DateTime.utc(2026, 6, 1, 10, 5);
        final plan = ProfileSavePlan.create(
          displayName: '  Ada Updated  ',
          bio: '  Yeni biyografi  ',
          currentUsername: 'ada_dev',
          requestedUsername: '  @Ada_Dev  ',
          usernameChangedAt: changedAt,
          avatarCharacter: 'fox',
          avatarBackground: 'ocean',
          avatarPattern: 'rings',
          profileBadge: 'none',
          now: now,
        );

        expect(plan.usernameDecision.action, ProfileUsernameAction.unchanged);
        expect(plan.shouldRunUsernameBatch, isFalse);
        expect(plan.detailsFields.keys.toSet(), {
          'displayName',
          'bio',
          'avatarCharacter',
          'avatarBackground',
          'avatarPattern',
          'profileBadge',
        });
        expect(plan.detailsFields['displayName'], 'Ada Updated');
        expect(plan.detailsFields['bio'], 'Yeni biyografi');
      },
    );

    test(
      'keeps details saveable while locking username change during 48h cooldown',
      () {
        final changedAt = DateTime.utc(2026, 6, 1, 10, 0);
        final now = DateTime.utc(2026, 6, 1, 10, 5);
        final plan = ProfileSavePlan.create(
          displayName: 'Ada',
          bio: 'Güncel bio',
          currentUsername: 'ada_dev',
          requestedUsername: 'ada_new',
          usernameChangedAt: changedAt,
          avatarCharacter: 'cat',
          avatarBackground: 'cyan',
          avatarPattern: 'diagonal',
          profileBadge: 'none',
          now: now,
        );

        expect(plan.usernameDecision.action, ProfileUsernameAction.locked);
        expect(plan.shouldRunUsernameBatch, isFalse);
        expect(
          plan.usernameDecision.remainingCooldown,
          const Duration(hours: 47, minutes: 55),
        );
        expect(plan.detailsFields['displayName'], 'Ada');
        expect(plan.detailsFields['avatarCharacter'], 'cat');
      },
    );

    test('schedules username batch only after 48h cooldown expires', () {
      final changedAt = DateTime.utc(2026, 6, 1, 10, 0);
      final afterCooldown = DateTime.utc(2026, 6, 3, 10, 1);
      final plan = ProfileSavePlan.create(
        displayName: 'Ada',
        bio: '',
        currentUsername: 'ada_dev',
        requestedUsername: '@Ada_New',
        usernameChangedAt: changedAt,
        avatarCharacter: 'robot',
        avatarBackground: 'pink',
        avatarPattern: 'dots',
        profileBadge: 'none',
        now: afterCooldown,
      );

      expect(plan.usernameDecision.action, ProfileUsernameAction.change);
      expect(plan.shouldRunUsernameBatch, isTrue);
      expect(plan.usernameDecision.previousUsername, 'ada_dev');
      expect(plan.usernameDecision.normalizedUsername, 'ada_new');
    });

    test('validates display name, bio, and avatar key boundaries', () {
      expect(
        () => ProfileSavePlan.buildDetailsFields(
          displayName: '   ',
          bio: '',
          avatarCharacter: 'astronaut',
          avatarBackground: 'violet',
          avatarPattern: 'solid',
          profileBadge: 'none',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProfileSavePlan.buildDetailsFields(
          displayName: 'a' * 49,
          bio: '',
          avatarCharacter: 'astronaut',
          avatarBackground: 'violet',
          avatarPattern: 'solid',
          profileBadge: 'none',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProfileSavePlan.buildDetailsFields(
          displayName: 'Ada',
          bio: 'b' * 161,
          avatarCharacter: 'astronaut',
          avatarBackground: 'violet',
          avatarPattern: 'solid',
          profileBadge: 'none',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProfileSavePlan.buildDetailsFields(
          displayName: 'Ada',
          bio: '',
          avatarCharacter: 'invalid-key',
          avatarBackground: 'violet',
          avatarPattern: 'solid',
          profileBadge: 'none',
        ),
        throwsArgumentError,
      );
    });
  });
}
