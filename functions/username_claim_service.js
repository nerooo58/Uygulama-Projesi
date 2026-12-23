import { Timestamp } from 'firebase-admin/firestore';

export const USERNAME_COOLDOWN_MS = 48 * 60 * 60 * 1000;

const RESERVED_USERNAMES = new Set([
  'admin',
  'api',
  'enano',
  'help',
  'info',
  'moderator',
  'null',
  'root',
  'settings',
  'support',
  'undefined',
]);

export class UsernameClaimError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'UsernameClaimError';
    this.code = code;
  }
}

export function normalizeUsername(input) {
  if (typeof input !== 'string') {
    throw new UsernameClaimError('invalid-argument', 'Kullanıcı adı metin olmalıdır.');
  }

  const username = input.trim().toLowerCase();
  if (!/^[a-z0-9][a-z0-9._]{1,22}[a-z0-9]$/.test(username)) {
    throw new UsernameClaimError(
      'invalid-argument',
      'Kullanıcı adı 3-24 karakter olmalı; yalnızca a-z, 0-9, nokta ve alt çizgi içerebilir. İlk ve son karakter harf veya rakam olmalıdır.',
    );
  }
  if (RESERVED_USERNAMES.has(username)) {
    throw new UsernameClaimError('invalid-argument', 'Bu kullanıcı adı kullanılamaz.');
  }
  return username;
}

function timestampMillis(value) {
  return value && typeof value.toMillis === 'function' ? value.toMillis() : null;
}

/**
 * Atomically claims a normalized handle for one authenticated UID.
 * Admin SDK access is intentional: client Firestore rules deny the reservation
 * collection and freeze both username fields on public profile documents.
 */
export async function claimUsernameInTransaction({ db, uid, requestedUsername, now = new Date() }) {
  if (!db || typeof uid !== 'string' || uid.length === 0) {
    throw new UsernameClaimError('invalid-argument', 'Geçerli bir kullanıcı oturumu gerekir.');
  }
  const username = normalizeUsername(requestedUsername);
  if (!(now instanceof Date) || Number.isNaN(now.getTime())) {
    throw new UsernameClaimError('invalid-argument', 'Geçerli bir sunucu zamanı gerekir.');
  }

  const nowMillis = now.getTime();
  const nowTimestamp = Timestamp.fromMillis(nowMillis);
  const nextEligibleAt = new Date(nowMillis + USERNAME_COOLDOWN_MS);
  const profileRef = db.doc(`publicProfiles/${uid}`);
  const newReservationRef = db.doc(`usernameReservations/${username}`);

  return db.runTransaction(async (transaction) => {
    const profileSnapshot = await transaction.get(profileRef);
    if (!profileSnapshot.exists) {
      throw new UsernameClaimError(
        'failed-precondition',
        'Önce profil bilgilerinizi kaydedin.',
      );
    }

    const profile = profileSnapshot.data();
    const currentUsername = profile.username ?? null;
    if (currentUsername === username) {
      const changedAtMillis = timestampMillis(profile.usernameChangedAt);
      return {
        username,
        changed: false,
        nextChangeAt: changedAtMillis === null
          ? null
          : new Date(changedAtMillis + USERNAME_COOLDOWN_MS).toISOString(),
      };
    }

    if (currentUsername != null) {
      const changedAtMillis = timestampMillis(profile.usernameChangedAt);
      if (changedAtMillis === null) {
        throw new UsernameClaimError(
          'failed-precondition',
          'Kullanıcı adı zaman bilgisi doğrulanamadı. Destek ekibiyle iletişime geçin.',
        );
      }
      const eligibleAt = changedAtMillis + USERNAME_COOLDOWN_MS;
      if (nowMillis < eligibleAt) {
        throw new UsernameClaimError(
          'failed-precondition',
          `Kullanıcı adı değişikliği ${new Date(eligibleAt).toISOString()} tarihinden önce yapılamaz.`,
        );
      }
    }

    const newReservationSnapshot = await transaction.get(newReservationRef);
    if (newReservationSnapshot.exists) {
      const reservation = newReservationSnapshot.data();
      if (reservation.uid !== uid) {
        const reusableAtMillis = timestampMillis(reservation.reusableAt);
        if (reusableAtMillis === null || reusableAtMillis > nowMillis) {
          throw new UsernameClaimError('already-exists', 'Bu kullanıcı adı kullanımda.');
        }
      }
    }

    let oldReservationRef;
    let oldReservationSnapshot;
    if (typeof currentUsername === 'string' && currentUsername.length > 0) {
      oldReservationRef = db.doc(`usernameReservations/${currentUsername}`);
      oldReservationSnapshot = await transaction.get(oldReservationRef);
    }

    transaction.set(newReservationRef, {
      uid,
      claimedAt: nowTimestamp,
      reusableAt: null,
    });

    if (oldReservationSnapshot?.exists && oldReservationSnapshot.get('uid') === uid) {
      transaction.set(oldReservationRef, {
        uid,
        reusableAt: Timestamp.fromMillis(nowMillis + USERNAME_COOLDOWN_MS),
      }, { merge: true });
    }

    transaction.update(profileRef, {
      username,
      usernameChangedAt: nowTimestamp,
      updatedAt: nowTimestamp,
    });

    return {
      username,
      changed: true,
      nextChangeAt: nextEligibleAt.toISOString(),
    };
  });
}
