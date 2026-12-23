import assert from 'node:assert/strict';
import test, { after, afterEach } from 'node:test';
import { getApps, initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

import {
  claimUsernameInTransaction,
  normalizeUsername,
  USERNAME_COOLDOWN_MS,
  UsernameClaimError,
} from '../username_claim_service.js';

const projectId = process.env.GCLOUD_PROJECT || 'demo-mobileapp';
const appName = 'enano-profile-username-tests';
const app = getApps().find((candidate) => candidate.name === appName)
  ?? initializeApp({ projectId }, appName);
const db = getFirestore(app);
const createdRefs = new Set();
const baseTime = new Date('2026-01-01T00:00:00.000Z');
let sequence = 0;

function uniqueSuffix() {
  sequence += 1;
  return `${Date.now().toString(36)}${sequence.toString(36)}`;
}

async function createProfile(uid, data = {}) {
  const ref = db.doc(`publicProfiles/${uid}`);
  createdRefs.add(ref.path);
  await ref.set({
    uid,
    displayName: 'Test profile',
    createdAt: Timestamp.fromDate(baseTime),
    updatedAt: Timestamp.fromDate(baseTime),
    ...data,
  });
}

async function claim(uid, username, now = baseTime) {
  return claimUsernameInTransaction({ db, uid, requestedUsername: username, now });
}

async function cleanupPath(path) {
  const segments = path.split('/');
  if (segments[0] === 'publicProfiles') {
    await db.doc(path).delete();
  } else if (segments[0] === 'usernameReservations') {
    await db.doc(path).delete();
  }
}

afterEach(async () => {
  await Promise.all([...createdRefs].map(cleanupPath));
  createdRefs.clear();
});

after(async () => {
  await app.delete();
});

test('username normalization is case-insensitive and rejects invalid or reserved names', () => {
  assert.equal(normalizeUsername('  Neo_5  '), 'neo_5');
  for (const invalid of [
    'ab',
    'a'.repeat(25),
    '.start',
    'end.',
    'has space',
    'nëoname',
    'admin',
    'ENANO',
  ]) {
    assert.throws(() => normalizeUsername(invalid), UsernameClaimError);
  }
});

test('first claim is atomic, normalized, and idempotent for case-only changes', async () => {
  const uid = `profile-${uniqueSuffix()}`;
  await createProfile(uid);

  const first = await claim(uid, 'Neon_User');
  assert.equal(first.username, 'neon_user');
  assert.equal(first.changed, true);

  const repeated = await claim(uid, 'NEON_USER', new Date(baseTime.getTime() + 1_000));
  assert.equal(repeated.username, 'neon_user');
  assert.equal(repeated.changed, false);

  const profile = await db.doc(`publicProfiles/${uid}`).get();
  assert.equal(profile.get('username'), 'neon_user');
  assert.equal(profile.get('usernameChangedAt').toMillis(), baseTime.getTime());
  assert.equal((await db.doc('usernameReservations/neon_user').get()).get('uid'), uid);
  createdRefs.add(`usernameReservations/neon_user`);
});

test('concurrent claims for the same normalized name produce a single owner', async () => {
  const suffix = uniqueSuffix();
  const firstUid = `first-${suffix}`;
  const secondUid = `second-${suffix}`;
  await Promise.all([createProfile(firstUid), createProfile(secondUid)]);

  const results = await Promise.allSettled([
    claim(firstUid, `Race_${suffix}`),
    claim(secondUid, `race_${suffix}`),
  ]);
  assert.equal(results.filter((result) => result.status === 'fulfilled').length, 1);
  const rejected = results.find((result) => result.status === 'rejected');
  assert.equal(rejected.reason.code, 'already-exists');

  const reservation = await db.doc(`usernameReservations/race_${suffix}`).get();
  assert.ok([firstUid, secondUid].includes(reservation.get('uid')));
  createdRefs.add(`usernameReservations/race_${suffix}`);
});

test('a username cannot be changed before 48 hours but is allowed exactly at the boundary', async () => {
  const uid = `cooldown-${uniqueSuffix()}`;
  const firstUsername = `first_${uniqueSuffix()}`;
  const secondUsername = `second_${uniqueSuffix()}`;
  await createProfile(uid);
  await claim(uid, firstUsername);
  createdRefs.add(`usernameReservations/${firstUsername}`);

  await assert.rejects(
    claim(uid, secondUsername, new Date(baseTime.getTime() + USERNAME_COOLDOWN_MS - 1)),
    (error) => error.code === 'failed-precondition',
  );

  const next = await claim(
    uid,
    secondUsername,
    new Date(baseTime.getTime() + USERNAME_COOLDOWN_MS),
  );
  assert.equal(next.changed, true);
  createdRefs.add(`usernameReservations/${secondUsername}`);
});

test('released usernames remain reserved for 48 hours, then can be atomically reused', async () => {
  const original = `old_${uniqueSuffix()}`;
  const ownerUid = `owner-${uniqueSuffix()}`;
  const claimantUid = `claimant-${uniqueSuffix()}`;
  const replacement = `new_${uniqueSuffix()}`;
  await Promise.all([createProfile(ownerUid), createProfile(claimantUid)]);
  await claim(ownerUid, original);
  createdRefs.add(`usernameReservations/${original}`);

  const changedAt = new Date(baseTime.getTime() + USERNAME_COOLDOWN_MS);
  await claim(ownerUid, replacement, changedAt);
  createdRefs.add(`usernameReservations/${replacement}`);

  await assert.rejects(
    claim(claimantUid, original, new Date(changedAt.getTime() + USERNAME_COOLDOWN_MS - 1)),
    (error) => error.code === 'already-exists',
  );

  const reusable = await claim(
    claimantUid,
    original,
    new Date(changedAt.getTime() + USERNAME_COOLDOWN_MS),
  );
  assert.equal(reusable.changed, true);
  assert.equal((await db.doc(`usernameReservations/${original}`).get()).get('uid'), claimantUid);
});

test('claim fails closed when a profile is missing', async () => {
  await assert.rejects(
    claim(`missing-${uniqueSuffix()}`, 'missing_name'),
    (error) => error.code === 'failed-precondition',
  );
});
