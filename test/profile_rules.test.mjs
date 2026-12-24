import assert from 'node:assert/strict';
import test from 'node:test';

import {
  PRESET_AVATARS,
  PRESET_BANNERS,
  ProfileAvatarCatalog,
  ProfileUsernamePolicy,
  USERNAME_COOLDOWN_MS,
  buildProfileDetailsPayload,
  formatUsernameCooldown,
  getUsernameCooldownRemainingMs,
  isUsernameCooldownActive,
  planProfileSave,
} from '../src/features/profile/profileRules.ts';

const NOW = Date.UTC(2026, 11, 24, 12, 0, 0);

test('48 saat kilidi aktifken görünen ad, biyografi, avatar ve banner kaydedilebilir; usernameReservations batch çalışmaz', () => {
  const changedAt = new Date(NOW - 2 * 60 * 1000); // 2 dakika önce değişti -> ~47s 58dk kaldı

  assert.equal(isUsernameCooldownActive(changedAt, NOW), true);
  const remaining = getUsernameCooldownRemainingMs(changedAt, NOW);
  assert.equal(remaining, USERNAME_COOLDOWN_MS - 2 * 60 * 1000);
  assert.equal(
    formatUsernameCooldown(remaining),
    '47s 58dk sonra tekrar değiştirilebilir',
  );

  // Kilitliyken kullanıcı adı aynı bırakılarak diğer alanlar güncelleniyor.
  const planUnchanged = planProfileSave({
    details: {
      displayName: 'Yeni İsim',
      bio: 'Güncellenen biyografi',
      avatarCharacter: 'fox',
      avatarBackground: 'cyan',
      avatarPattern: 'diagonal',
      profileBadge: 'none',
    },
    currentUsername: 'ada_dev',
    requestedUsername: '  @ADA_DEV ',
    usernameChangedAt: changedAt,
    nowMs: NOW,
  });

  assert.equal(planUnchanged.shouldRunUsernameBatch, false);
  assert.equal(planUnchanged.usernameDecision.status, 'unchanged');
  assert.deepEqual(planUnchanged.detailsPayload, {
    displayName: 'Yeni İsim',
    bio: 'Güncellenen biyografi',
    avatarCharacter: 'fox',
    avatarBackground: 'cyan',
    avatarPattern: 'diagonal',
    profileBadge: 'none',
  });
  assert.equal('username' in planUnchanged.detailsPayload, false);
  assert.equal('usernameChangedAt' in planUnchanged.detailsPayload, false);
  assert.equal('avatarPath' in planUnchanged.detailsPayload, false);
  assert.equal('coverPath' in planUnchanged.detailsPayload, false);

  // Kilitliyken yeni kullanıcı adı denense bile detay payload'ı hazırdır ve batch çalıştırılmaz.
  const planLockedChange = planProfileSave({
    details: {
      displayName: 'Kilitli İsim',
      bio: 'Kaydedilmeli',
      avatarCharacter: 'robot',
      avatarBackground: 'ocean',
      avatarPattern: 'rings',
      profileBadge: 'none',
    },
    currentUsername: 'ada_dev',
    requestedUsername: 'yeni_ad',
    usernameChangedAt: changedAt,
    nowMs: NOW,
  });

  assert.equal(planLockedChange.shouldRunUsernameBatch, false);
  assert.equal(planLockedChange.usernameDecision.status, 'locked');
  assert.equal(planLockedChange.detailsPayload.displayName, 'Kilitli İsim');
});

test('4 hazır avatar ve 4 hazır banner yalnızca mevcut izinli Firestore anahtarlarını üretir', () => {
  assert.equal(PRESET_AVATARS.length, 4);
  assert.equal(PRESET_BANNERS.length, 4);

  for (const avatar of PRESET_AVATARS) {
    for (const banner of PRESET_BANNERS) {
      assert.equal(
        ProfileAvatarCatalog.containsSelection({
          character: avatar.key,
          background: banner.background,
          pattern: banner.pattern,
          badge: 'none',
        }),
        true,
      );

      const payload = buildProfileDetailsPayload({
        displayName: 'ENANO Kullanıcısı',
        bio: '',
        avatarCharacter: avatar.key,
        avatarBackground: banner.background,
        avatarPattern: banner.pattern,
        profileBadge: 'none',
      });

      assert.deepEqual(Object.keys(payload).sort(), [
        'avatarBackground',
        'avatarCharacter',
        'avatarPattern',
        'bio',
        'displayName',
        'profileBadge',
      ]);
      assert.equal(payload.avatarCharacter, avatar.key);
      assert.equal(payload.avatarBackground, banner.background);
      assert.equal(payload.avatarPattern, banner.pattern);
    }
  }
});

test('48 saat dolduktan sonra kullanıcı adı değişikliği batch akışını tetikler', () => {
  const changedAt = new Date(NOW - USERNAME_COOLDOWN_MS - 1000);
  assert.equal(isUsernameCooldownActive(changedAt, NOW), false);

  const plan = planProfileSave({
    details: {
      displayName: 'Ada',
      bio: '',
      avatarCharacter: 'cat',
      avatarBackground: 'pink',
      avatarPattern: 'dots',
      profileBadge: 'none',
    },
    currentUsername: 'ada_eski',
    requestedUsername: '@Ada_Yeni',
    usernameChangedAt: changedAt,
    nowMs: NOW,
  });

  assert.equal(plan.shouldRunUsernameBatch, true);
  assert.deepEqual(plan.usernameDecision, {
    status: 'change',
    normalizedUsername: 'ada_yeni',
    previousUsername: 'ada_eski',
  });
});

test('alan sınırları ve ayrılmış kullanıcı adları doğrulanır', () => {
  assert.throws(() =>
    buildProfileDetailsPayload({
      displayName: '   ',
      bio: '',
      avatarCharacter: 'astronaut',
      avatarBackground: 'violet',
      avatarPattern: 'solid',
      profileBadge: 'none',
    }),
  );
  assert.throws(() =>
    buildProfileDetailsPayload({
      displayName: 'a'.repeat(49),
      bio: '',
      avatarCharacter: 'astronaut',
      avatarBackground: 'violet',
      avatarPattern: 'solid',
      profileBadge: 'none',
    }),
  );
  assert.throws(() =>
    buildProfileDetailsPayload({
      displayName: 'Ada',
      bio: 'b'.repeat(161),
      avatarCharacter: 'astronaut',
      avatarBackground: 'violet',
      avatarPattern: 'solid',
      profileBadge: 'none',
    }),
  );
  assert.equal(ProfileUsernamePolicy.isValid('admin'), false);
  assert.equal(ProfileUsernamePolicy.isValid('enano'), false);
  assert.equal(ProfileUsernamePolicy.isValid('ab'), false);
  assert.equal(ProfileUsernamePolicy.isValid('ada_dev.1'), true);
});
