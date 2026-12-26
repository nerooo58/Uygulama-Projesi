import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  collectionGroup,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';

const projectId = 'demo-mobileapp';
const environment = await initializeTestEnvironment({
  projectId,
  firestore: { rules: readFileSync('firestore.rules', 'utf8') },
});

const fixedTime = new Date('2026-01-01T00:00:00.000Z');
const timestamp = new Date(fixedTime);
const verified = (uid) => environment.authenticatedContext(uid, {
  email: `${uid}@example.invalid`,
  email_verified: true,
});
const unverified = (uid) => environment.authenticatedContext(uid, {
  email: `${uid}@example.invalid`,
  email_verified: false,
});
const seed = async (documents) => environment.withSecurityRulesDisabled(async (context) => {
  const database = context.firestore();
  await Promise.all(documents.map(([path, data]) => setDoc(doc(database, path), data)));
});

const serverMember = (uid, roleId) => ({ uid, roleId, joinedAt: timestamp });
const groupMember = (uid, role) => ({ uid, role, joinedAt: timestamp });
const serverRole = (name, permissions, useServerTime = false) => ({
  name,
  permissions,
  createdByUid: 'alice',
  createdAt: useServerTime ? serverTimestamp() : timestamp,
  updatedAt: useServerTime ? serverTimestamp() : timestamp,
});
const canonicalPairPath = (root, childCollection, uidA, uidB) => {
  if (!uidA || !uidB || uidA === uidB) throw new Error('Pair requires distinct non-empty UIDs.');
  const [firstUid, secondUid] = [uidA, uidB].sort();
  return `${root}/${firstUid}/${childCollection}/${secondUid}`;
};
const friendshipPath = (uidA, uidB) => canonicalPairPath('friendships', 'relationships', uidA, uidB);
const threadPath = (uidA, uidB) => canonicalPairPath('directConversations', 'threads', uidA, uidB);

async function seedGroup(groupId = 'g1') {
  await seed([
    [`groups/${groupId}`, {
      ownerUid: 'alice', name: 'Test group', createdAt: timestamp, updatedAt: timestamp,
    }],
    [`groups/${groupId}/members/alice`, groupMember('alice', 'owner')],
    [`groups/${groupId}/members/bob`, groupMember('bob', 'admin')],
    [`groups/${groupId}/members/dana`, groupMember('dana', 'member')],
  ]);
}

async function seedServer(serverId = 's1') {
  await seed([
    [`servers/${serverId}`, {
      ownerUid: 'alice', name: 'Test server', createdAt: timestamp, updatedAt: timestamp,
    }],
    [`servers/${serverId}/members/alice`, serverMember('alice', 'owner')],
    [`servers/${serverId}/members/bob`, serverMember('bob', 'basic')],
    [`servers/${serverId}/members/cara`, serverMember('cara', 'moderator')],
    [`servers/${serverId}/members/dave`, serverMember('dave', 'staff')],
    [`servers/${serverId}/roles/basic`, serverRole('Member', ['viewChannels', 'sendMessages'])],
    [`servers/${serverId}/roles/moderator`, serverRole('Moderator', [
      'viewChannels', 'sendMessages', 'manageChannels', 'manageMembers', 'manageInvites',
    ])],
    [`servers/${serverId}/roles/staff`, serverRole('Staff', ['viewChannels', 'sendMessages', 'manageMembers'])],
    [`servers/${serverId}/roles/inviter`, serverRole('Inviter', ['viewChannels', 'sendMessages', 'manageInvites'])],
    [`servers/${serverId}/roles/unused`, serverRole('Unused', ['viewChannels'])],
    [`servers/${serverId}/channels/general`, {
      name: 'general', createdByUid: 'alice', createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);
}

test.beforeEach(async () => {
  await environment.clearFirestore();
});

test.after(async () => {
  await environment.cleanup();
});

for (const [label, makeContext] of [
  ['unauthenticated', () => environment.unauthenticatedContext()],
  ['email-unverified', () => unverified('unverified-user')],
]) {
  test(`Firestore denies protected reads and writes for ${label}`, async () => {
    const database = makeContext().firestore();
    await assertFails(getDoc(doc(database, 'publicProfiles', 'alice')));
    await assertFails(getDoc(doc(database, 'privateUsers', 'alice')));
    await assertFails(setDoc(doc(database, 'reports', 'r1'), { reporterUid: 'alice' }));
  });

}

const avatarFields = {
  avatarCharacter: 'astronaut', avatarBackground: 'violet',
  avatarPattern: 'solid', profileBadge: 'none',
};

async function claimNewUsername(database, uid, username, fields = avatarFields) {
  const batch = writeBatch(database);
  batch.set(doc(database, 'publicProfiles', uid), {
    uid, username, usernameChangedAt: serverTimestamp(), displayName: uid,
    bio: '', ...fields, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  batch.set(doc(database, 'usernameReservations', username), {
    uid, claimedAt: serverTimestamp(), releasedAt: null, reusableAt: null,
  });
  await batch.commit();
}

test('public profiles are visibility-scoped and preset avatar values are allow-listed', async () => {
  await seed([
    ['publicProfiles/alice', {
      uid: 'alice', displayName: 'Alice', bio: '', ...avatarFields,
      avatarPath: 'legacy-avatar-path', coverPath: 'legacy-cover-path',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    ['privateUsers/alice', {
      uid: 'alice', email: 'alice@example.invalid', profileVisibility: 'public',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    ['publicProfiles/cara', {
      uid: 'cara', displayName: 'Cara', createdAt: timestamp, updatedAt: timestamp,
    }],
    ['privateUsers/cara', {
      uid: 'cara', email: 'cara@example.invalid', profileVisibility: 'private',
      createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);

  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const aliceProfile = doc(aliceDb, 'publicProfiles', 'alice');
  await assertSucceeds(getDoc(doc(bobDb, 'publicProfiles', 'alice')));
  await assertSucceeds(getDoc(aliceProfile));
  await assertFails(getDoc(doc(bobDb, 'publicProfiles', 'cara')));
  await assertSucceeds(getDoc(doc(verified('cara').firestore(), 'publicProfiles', 'cara')));
  await assertFails(getDocs(collection(bobDb, 'publicProfiles')));
  await assertSucceeds(updateDoc(aliceProfile, {
    displayName: 'Alice Profile', bio: 'Merhaba', avatarCharacter: 'fox',
    avatarBackground: 'ocean', avatarPattern: 'dots', profileBadge: 'star',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(aliceProfile, { avatarCharacter: 'custom-url', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(aliceProfile, { avatarPath: 'users/alice/new.png', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(aliceProfile, { coverPath: 'users/alice/new-cover.png', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(doc(bobDb, 'publicProfiles', 'alice'), {
    uid: 'alice', displayName: 'Impersonated', createdAt: timestamp, updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(aliceProfile, { email: 'private@example.invalid' }));
  await assertFails(updateDoc(aliceProfile, { bio: 'x'.repeat(161), updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(aliceProfile, { displayName: '', updatedAt: serverTimestamp() }));
  await assertFails(deleteDoc(aliceProfile));

  const newProfileDb = verified('new-profile').firestore();
  await assertSucceeds(setDoc(doc(newProfileDb, 'publicProfiles', 'new-profile'), {
    uid: 'new-profile', displayName: 'New', ...avatarFields,
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  const badAvatarDb = verified('bad-avatar').firestore();
  await assertFails(setDoc(doc(badAvatarDb, 'publicProfiles', 'bad-avatar'), {
    uid: 'bad-avatar', displayName: 'Bad avatar', ...avatarFields,
    avatarCharacter: 'remote-url', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(verified('bad-owner').firestore(), 'publicProfiles', 'another-user'), {
    uid: 'bad-owner', displayName: 'Wrong owner', ...avatarFields,
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
});

test('username claims are unique, canonical, reserved-name safe, and require an atomic profile pair', async () => {
  const aliceDb = verified('alice').firestore();
  await assertSucceeds(claimNewUsername(aliceDb, 'alice', 'shared_name'));
  await assertFails(claimNewUsername(verified('bob').firestore(), 'bob', 'shared_name'));

  const race = await Promise.allSettled([
    claimNewUsername(verified('race-one').firestore(), 'race-one', 'race_name'),
    claimNewUsername(verified('race-two').firestore(), 'race-two', 'race_name'),
  ]);
  if (race.filter((result) => result.status === 'fulfilled').length !== 1) {
    throw new Error('Exactly one concurrent claimant must acquire the username.');
  }

  for (const [uid, username] of [
    ['reserved-admin', 'admin'], ['bad-upper', 'Alice'], ['bad-short', 'ab'],
    ['bad-edge', '.alice'], ['bad-space', 'alice name'],
  ]) {
    await assertFails(claimNewUsername(verified(uid).firestore(), uid, username));
  }

  const noPairDb = verified('no-pair').firestore();
  await assertFails(setDoc(doc(noPairDb, 'publicProfiles', 'no-pair'), {
    uid: 'no-pair', username: 'orphan_name', usernameChangedAt: serverTimestamp(),
    displayName: 'No pair', ...avatarFields, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(noPairDb, 'usernameReservations', 'orphan_name'), {
    uid: 'no-pair', claimedAt: serverTimestamp(), releasedAt: null, reusableAt: null,
  }));

  const wrongPair = writeBatch(noPairDb);
  wrongPair.set(doc(noPairDb, 'publicProfiles', 'no-pair'), {
    uid: 'no-pair', username: 'other_name', usernameChangedAt: serverTimestamp(),
    displayName: 'Mismatch', ...avatarFields, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  wrongPair.set(doc(noPairDb, 'usernameReservations', 'orphan_name'), {
    uid: 'no-pair', claimedAt: serverTimestamp(), releasedAt: null, reusableAt: null,
  });
  await assertFails(wrongPair.commit());

  await assertFails(getDoc(doc(aliceDb, 'usernameReservations', 'shared_name')));
  await assertFails(getDocs(collection(aliceDb, 'usernameReservations')));
});

function seededProfile(uid, username, changedAt) {
  return [
    [`publicProfiles/${uid}`, {
      uid, username, usernameChangedAt: changedAt, displayName: uid,
      ...avatarFields, createdAt: timestamp, updatedAt: timestamp,
    }],
    [`usernameReservations/${username}`, {
      uid, claimedAt: changedAt, releasedAt: null, reusableAt: null,
    }],
  ];
}

async function changeUsername(database, uid, oldUsername, newUsername) {
  const batch = writeBatch(database);
  batch.update(doc(database, 'publicProfiles', uid), {
    username: newUsername, usernameChangedAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  batch.set(doc(database, 'usernameReservations', newUsername), {
    uid, claimedAt: serverTimestamp(), releasedAt: null, reusableAt: null,
  });
  batch.update(doc(database, 'usernameReservations', oldUsername), {
    releasedAt: serverTimestamp(),
  });
  await batch.commit();
}

test('username cannot change within 48 hours; atomically succeeds after the server-enforced interval', async () => {
  const now = Date.now();
  await seed(seededProfile('alice', 'alice_old', new Date(now - 6 * 60 * 60 * 1000)));
  const database = verified('alice').firestore();
  await assertFails(changeUsername(database, 'alice', 'alice_old', 'alice_new'));

  await seed(seededProfile('carol', 'carol_old', new Date(Date.now() - 49 * 60 * 60 * 1000)));
  await assertSucceeds(changeUsername(verified('carol').firestore(), 'carol', 'carol_old', 'carol_new'));
});

test('a released username stays reserved for 48 hours and legacy reusableAt records remain recognized', async () => {
  const recentlyReleasedAt = new Date(Date.now() - 6 * 60 * 60 * 1000);
  await seed([['usernameReservations/held_name', {
    uid: 'former-owner', claimedAt: timestamp, releasedAt: recentlyReleasedAt, reusableAt: null,
  }]]);
  await assertFails(claimNewUsername(verified('new-owner').firestore(), 'new-owner', 'held_name'));

  await seed([['usernameReservations/legacy_held', {
    uid: 'former-owner', claimedAt: timestamp, reusableAt: new Date(Date.now() + 6 * 60 * 60 * 1000),
  }]]);
  await assertFails(claimNewUsername(verified('legacy-new-owner').firestore(), 'legacy-new-owner', 'legacy_held'));

  await seed([['usernameReservations/released_expired', {
    uid: 'former-owner', claimedAt: timestamp,
    releasedAt: new Date(Date.now() - 49 * 60 * 60 * 1000), reusableAt: null,
  }]]);
  await assertSucceeds(claimNewUsername(
    verified('released-new-owner').firestore(),
    'released-new-owner',
    'released_expired',
  ));

  const expired = new Date(Date.now() - 49 * 60 * 60 * 1000);
  await seed([['usernameReservations/expired_name', {
    uid: 'former-owner', claimedAt: timestamp, releasedAt: null, reusableAt: expired,
  }]]);
  await assertSucceeds(claimNewUsername(verified('new-owner').firestore(), 'new-owner', 'expired_name'));
});

test('private user data is readable and writable only by its verified owner', async () => {
  await seed([['privateUsers/alice', {
    uid: 'alice', email: 'alice@example.invalid', locale: 'tr', createdAt: timestamp, updatedAt: timestamp,
  }]]);

  const aliceDb = verified('alice').firestore();
  await assertSucceeds(getDoc(doc(aliceDb, 'privateUsers', 'alice')));
  await assertFails(getDoc(doc(verified('bob').firestore(), 'privateUsers', 'alice')));
  await assertFails(getDoc(doc(unverified('alice').firestore(), 'privateUsers', 'alice')));
  await assertFails(getDocs(collection(aliceDb, 'privateUsers')));
  await assertSucceeds(updateDoc(doc(aliceDb, 'privateUsers', 'alice'), {
    locale: 'en', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, 'privateUsers', 'alice'), {
    profileVisibility: 'public', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, 'privateUsers', 'alice'), {
    profileVisibility: 'private', updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(aliceDb, 'privateUsers', 'alice'), {
    profileVisibility: 'friends', updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(aliceDb, 'privateUsers', 'alice'), {
    email: 'forged@example.invalid', updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(verified('bob').firestore(), 'privateUsers', 'alice'), {
    locale: 'en', updatedAt: serverTimestamp(),
  }));
  await assertFails(deleteDoc(doc(aliceDb, 'privateUsers', 'alice')));
});

test('friendship request creator can cancel; only recipient can accept or decline', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const charlieDb = verified('charlie').firestore();
  const request = doc(aliceDb, friendshipPath('alice', 'bob'));

  await assertSucceeds(setDoc(request, {
    memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob', status: 'pending',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(bobDb, friendshipPath('alice', 'bob'))));
  await assertFails(getDoc(doc(charlieDb, friendshipPath('alice', 'bob'))));
  await assertFails(updateDoc(request, { status: 'accepted', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(bobDb, friendshipPath('alice', 'bob')), {
    status: 'accepted', updatedAt: serverTimestamp(),
  }));

  await assertSucceeds(setDoc(doc(aliceDb, friendshipPath('alice', 'charlie')), {
    memberUids: ['alice', 'charlie'], requesterUid: 'alice', recipientUid: 'charlie', status: 'pending',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, friendshipPath('alice', 'charlie')), {
    status: 'cancelled', updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'friendships/bob/relationships/alice'), {
    memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob', status: 'accepted',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
});

test('public profile list requires a small limit and never exposes private profiles', async () => {
  await seed([
    ['publicProfiles/alice', {
      uid: 'alice', username: 'alice_pub', displayName: 'Alice', bio: '', ...avatarFields,
      profileVisibility: 'public', createdAt: timestamp, updatedAt: timestamp,
    }],
    ['privateUsers/alice', {
      uid: 'alice', email: 'alice@example.invalid', profileVisibility: 'public',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    ['publicProfiles/cara', {
      uid: 'cara', username: 'cara_priv', displayName: 'Cara', bio: '', ...avatarFields,
      profileVisibility: 'private', createdAt: timestamp, updatedAt: timestamp,
    }],
    ['privateUsers/cara', {
      uid: 'cara', email: 'cara@example.invalid', profileVisibility: 'private',
      createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);

  const bobDb = verified('bob').firestore();
  const aliceDb = verified('alice').firestore();
  const profiles = collection(bobDb, 'publicProfiles');

  // Unbounded, unfiltered, over-limit, and private list queries must fail.
  await assertFails(getDocs(profiles));
  await assertFails(getDocs(query(profiles, where('profileVisibility', '==', 'public'))));
  await assertFails(getDocs(query(profiles, where('profileVisibility', '==', 'public'), limit(11))));
  await assertFails(getDocs(query(profiles, limit(1))));
  await assertFails(getDocs(query(profiles, where('username', '==', 'alice_pub'), limit(1))));
  await assertFails(getDocs(query(profiles, where('profileVisibility', '==', 'private'), limit(1))));

  // Suggestions query (public + small limit) returns only public profiles.
  const suggestions = await assertSucceeds(getDocs(query(
    profiles,
    where('profileVisibility', '==', 'public'),
    limit(8),
  )));
  if (suggestions.size !== 1 || suggestions.docs[0].id !== 'alice') {
    throw new Error('Expected public suggestions query to return only alice.');
  }

  // Exact @username search returns public profile and never exposes private profile.
  const found = await assertSucceeds(getDocs(query(
    profiles,
    where('profileVisibility', '==', 'public'),
    where('username', '==', 'alice_pub'),
    limit(1),
  )));
  if (found.size !== 1 || found.docs[0].id !== 'alice') {
    throw new Error('Expected exact public username search to return alice.');
  }
  const hidden = await assertSucceeds(getDocs(query(
    profiles,
    where('profileVisibility', '==', 'public'),
    where('username', '==', 'cara_priv'),
    limit(1),
  )));
  if (hidden.size !== 0) {
    throw new Error('Expected exact search for private username to return zero documents.');
  }

  // profileVisibility must be allow-listed and stay in sync with privateUsers when present.
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), {
    profileVisibility: 'friends', updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), {
    profileVisibility: 'private', updatedAt: serverTimestamp(),
  }));
  const syncBatch = writeBatch(aliceDb);
  syncBatch.update(doc(aliceDb, 'privateUsers', 'alice'), {
    profileVisibility: 'private', updatedAt: serverTimestamp(),
  });
  syncBatch.update(doc(aliceDb, 'publicProfiles', 'alice'), {
    profileVisibility: 'private', updatedAt: serverTimestamp(),
  });
  await assertSucceeds(syncBatch.commit());
});

test('friend search and request flow permits checking non-existent friendship docs for pair members only', async () => {
  const aliceDb = verified('alice').firestore();
  const babusDb = verified('babus').firestore();
  const malloryDb = verified('mallory').firestore();

  // New user creates public profile with profileVisibility: 'public' before opening Settings.
  const claimBatch = writeBatch(babusDb);
  claimBatch.set(doc(babusDb, 'publicProfiles', 'babus'), {
    uid: 'babus', username: 'babus', usernameChangedAt: serverTimestamp(), displayName: 'Babus',
    bio: '', ...avatarFields, profileVisibility: 'public',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  claimBatch.set(doc(babusDb, 'usernameReservations', 'babus'), {
    uid: 'babus', claimedAt: serverTimestamp(), releasedAt: null, reusableAt: null,
  });
  await assertSucceeds(claimBatch.commit());

  // Other verified user can read profile directly and find @babus via exact search.
  await assertSucceeds(getDoc(doc(aliceDb, 'publicProfiles', 'babus')));
  const searchSnap = await assertSucceeds(getDocs(query(
    collection(aliceDb, 'publicProfiles'),
    where('profileVisibility', '==', 'public'),
    where('username', '==', 'babus'),
    limit(1),
  )));
  if (searchSnap.size !== 1 || searchSnap.docs[0].id !== 'babus') {
    throw new Error('Expected public @babus search to return babus.');
  }

  // Pair members can check non-existent friendship doc on canonical path; outsiders and unsorted paths fail.
  const missingRel = await assertSucceeds(getDoc(doc(aliceDb, friendshipPath('alice', 'babus'))));
  if (missingRel.exists()) {
    throw new Error('Expected non-existent friendship snapshot to report exists === false.');
  }
  await assertSucceeds(getDoc(doc(babusDb, friendshipPath('alice', 'babus'))));
  await assertFails(getDoc(doc(malloryDb, friendshipPath('alice', 'babus'))));
  await assertFails(getDoc(doc(aliceDb, 'friendships/babus/relationships/alice')));

  // Sender can check own blockedUsers doc and create the pending friendship request.
  await assertSucceeds(getDoc(doc(aliceDb, 'users', 'alice', 'blockedUsers', 'babus')));
  await assertSucceeds(setDoc(doc(aliceDb, friendshipPath('alice', 'babus')), {
    memberUids: ['alice', 'babus'], requesterUid: 'alice', recipientUid: 'babus', status: 'pending',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
});

test('friendship prevents self/duplicate/blocked requests and supports remove, resend, and owner unblock', async () => {
  await seed([
    ['users/bob/blockedUsers/dave', { uid: 'dave', createdAt: timestamp }],
    [friendshipPath('alice', 'bob'), {
      memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob', status: 'accepted',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    [friendshipPath('alice', 'charlie'), {
      memberUids: ['alice', 'charlie'], requesterUid: 'alice', recipientUid: 'charlie', status: 'pending',
      createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);

  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const charlieDb = verified('charlie').firestore();
  const daveDb = verified('dave').firestore();

  // Self-request denied.
  await assertFails(setDoc(doc(aliceDb, 'friendships/alice/relationships/alice'), {
    memberUids: ['alice', 'alice'], requesterUid: 'alice', recipientUid: 'alice', status: 'pending',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));

  // Duplicate request when already pending or accepted is denied.
  await assertFails(updateDoc(doc(charlieDb, friendshipPath('alice', 'charlie')), {
    requesterUid: 'charlie', recipientUid: 'alice', status: 'pending', updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(aliceDb, friendshipPath('alice', 'bob')), {
    requesterUid: 'alice', recipientUid: 'bob', status: 'pending', updatedAt: serverTimestamp(),
  }));

  // Request between blocked users is denied in both directions.
  await assertFails(setDoc(doc(daveDb, friendshipPath('bob', 'dave')), {
    memberUids: ['bob', 'dave'], requesterUid: 'dave', recipientUid: 'bob', status: 'pending',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, friendshipPath('bob', 'dave')), {
    memberUids: ['bob', 'dave'], requesterUid: 'bob', recipientUid: 'dave', status: 'pending',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));

  // Recipient can decline; requester cannot decline or accept.
  await assertFails(updateDoc(doc(aliceDb, friendshipPath('alice', 'charlie')), {
    status: 'declined', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(charlieDb, friendshipPath('alice', 'charlie')), {
    status: 'declined', updatedAt: serverTimestamp(),
  }));

  // Re-sending after declined succeeds when unblocked.
  await assertSucceeds(updateDoc(doc(charlieDb, friendshipPath('alice', 'charlie')), {
    requesterUid: 'charlie', recipientUid: 'alice', status: 'pending', updatedAt: serverTimestamp(),
  }));

  // Either participant can remove an accepted friendship; outsider cannot.
  await assertFails(updateDoc(doc(charlieDb, friendshipPath('alice', 'bob')), {
    status: 'removed', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(bobDb, friendshipPath('alice', 'bob')), {
    status: 'removed', updatedAt: serverTimestamp(),
  }));

  // Re-sending after removal succeeds only if not blocked.
  await assertSucceeds(updateDoc(doc(bobDb, friendshipPath('alice', 'bob')), {
    requesterUid: 'bob', recipientUid: 'alice', status: 'pending', updatedAt: serverTimestamp(),
  }));

  // Only blocker can unblock (delete blockedUsers entry).
  await assertFails(deleteDoc(doc(daveDb, 'users', 'bob', 'blockedUsers', 'dave')));
  await assertSucceeds(deleteDoc(doc(bobDb, 'users', 'bob', 'blockedUsers', 'dave')));
});

test('friendship query contract supports own accepted list with the declared composite index', async () => {
  await seed([
    [friendshipPath('alice', 'bob'), {
      memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob', status: 'accepted',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    [friendshipPath('alice', 'charlie'), {
      memberUids: ['alice', 'charlie'], requesterUid: 'alice', recipientUid: 'charlie', status: 'pending',
      createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);
  const database = verified('alice').firestore();
  const accepted = query(
    collectionGroup(database, 'relationships'),
    where('memberUids', 'array-contains', 'alice'),
    where('status', '==', 'accepted'),
    orderBy('updatedAt', 'desc'),
  );
  const snapshot = await assertSucceeds(getDocs(accepted));
  if (snapshot.size !== 1 || snapshot.docs[0].ref.path !== friendshipPath('alice', 'bob')) {
    throw new Error('Friendship query returned an unexpected result set.');
  }
});

test('direct conversations and messages are accessible only to accepted unblocked participants', async () => {
  await seed([
    [friendshipPath('alice', 'bob'), {
      memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob', status: 'accepted',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    [friendshipPath('alice', 'mallory'), {
      memberUids: ['alice', 'mallory'], requesterUid: 'alice', recipientUid: 'mallory', status: 'pending',
      createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const outsiderDb = verified('mallory').firestore();
  const conversation = doc(aliceDb, threadPath('alice', 'bob'));

  // Non-existent thread get is permitted for canonical pair members only (resource == null safety).
  await assertSucceeds(getDoc(conversation));
  await assertSucceeds(getDoc(doc(bobDb, threadPath('alice', 'bob'))));
  await assertFails(getDoc(doc(outsiderDb, threadPath('alice', 'bob'))));
  await assertFails(getDoc(doc(aliceDb, 'directConversations/bob/threads/alice')));

  // Pending / non-friends cannot create a DM thread.
  await assertFails(setDoc(doc(aliceDb, threadPath('alice', 'mallory')), {
    memberUids: ['alice', 'mallory'], createdByUid: 'alice',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));

  await assertSucceeds(setDoc(conversation, {
    memberUids: ['alice', 'bob'], createdByUid: 'alice',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'directConversations/bob/threads/alice'), {
    memberUids: ['alice', 'bob'], createdByUid: 'alice',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(bobDb, threadPath('alice', 'bob'))));
  await assertFails(getDoc(doc(outsiderDb, threadPath('alice', 'bob'))));

  const message = doc(aliceDb, `${threadPath('alice', 'bob')}/messages/m1`);
  await assertSucceeds(setDoc(message, {
    senderUid: 'alice', text: 'Emulator-only fixture', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(conversation, {
    lastMessageText: 'Emulator-only fixture',
    lastMessageSenderUid: 'alice',
    lastMessageAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    'lastReadAt.alice': serverTimestamp(),
  }));
  // Participant can update only their own lastReadAt key, never peer's key.
  await assertSucceeds(updateDoc(doc(bobDb, threadPath('alice', 'bob')), {
    'lastReadAt.bob': serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(bobDb, threadPath('alice', 'bob')), {
    'lastReadAt.alice': serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(bobDb, `${threadPath('alice', 'bob')}/messages/m1`)));
  await assertFails(getDoc(doc(outsiderDb, `${threadPath('alice', 'bob')}/messages/m1`)));
  await assertFails(setDoc(doc(outsiderDb, `${threadPath('alice', 'bob')}/messages/m2`), {
    senderUid: 'mallory', text: 'Not allowed', createdAt: serverTimestamp(),
  }));

  // Typing docs are readable only by participants and writable only by own UID.
  const aliceTyping = doc(aliceDb, `${threadPath('alice', 'bob')}/typing/alice`);
  await assertSucceeds(setDoc(aliceTyping, {
    isTyping: true, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(bobDb, `${threadPath('alice', 'bob')}/typing/alice`)));
  await assertFails(getDoc(doc(outsiderDb, `${threadPath('alice', 'bob')}/typing/alice`)));
  await assertFails(setDoc(doc(bobDb, `${threadPath('alice', 'bob')}/typing/alice`), {
    isTyping: true, updatedAt: serverTimestamp(),
  }));
  await assertFails(getDocs(collection(bobDb, `${threadPath('alice', 'bob')}/typing`)));

  // Removed friendship blocks new messages/typing=true while allowing typing=false cleanup.
  await assertSucceeds(updateDoc(doc(bobDb, friendshipPath('alice', 'bob')), {
    status: 'removed', updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, `${threadPath('alice', 'bob')}/messages/m3`), {
    senderUid: 'alice', text: 'After unfriend', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(aliceTyping, {
    isTyping: true, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(aliceTyping, {
    isTyping: false, updatedAt: serverTimestamp(),
  }));
});

test('presence records are single-read for verified users and owner-writable only', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const alicePresence = doc(aliceDb, 'presence', 'alice');

  await assertSucceeds(getDoc(doc(bobDb, 'presence', 'alice')));
  await assertFails(getDocs(collection(bobDb, 'presence')));
  await assertFails(getDoc(doc(unverified('bob').firestore(), 'presence', 'alice')));
  await assertSucceeds(setDoc(alicePresence, {
    uid: 'alice', isOnline: true, lastSeenAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(bobDb, 'presence', 'alice')));
  await assertFails(setDoc(doc(bobDb, 'presence', 'alice'), {
    uid: 'alice', isOnline: false, lastSeenAt: serverTimestamp(),
  }));
  await assertFails(setDoc(alicePresence, {
    uid: 'alice', isOnline: true, lastSeenAt: timestamp,
  }));
  await assertFails(deleteDoc(alicePresence));
});

test('DM query contract lists only the current user conversations in reverse activity order', async () => {
  await seed([
    [threadPath('alice', 'bob'), {
      memberUids: ['alice', 'bob'], createdByUid: 'alice', createdAt: timestamp, updatedAt: timestamp,
    }],
    [threadPath('cara', 'dana'), {
      memberUids: ['cara', 'dana'], createdByUid: 'cara', createdAt: timestamp, updatedAt: timestamp,
    }],
  ]);
  const database = verified('alice').firestore();
  const own = query(
    collectionGroup(database, 'threads'),
    where('memberUids', 'array-contains', 'alice'),
    orderBy('updatedAt', 'desc'),
  );
  const snapshot = await assertSucceeds(getDocs(own));
  if (snapshot.size !== 1 || snapshot.docs[0].ref.path !== threadPath('alice', 'bob')) {
    throw new Error('DM query returned an unexpected result set.');
  }
});

test('blocks are owner-only and prevent new conversations and messages between blocked users', async () => {
  await seed([
    [friendshipPath('alice', 'bob'), {
      memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob', status: 'accepted',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    [friendshipPath('bob', 'charlie'), {
      memberUids: ['bob', 'charlie'], requesterUid: 'bob', recipientUid: 'charlie', status: 'accepted',
      createdAt: timestamp, updatedAt: timestamp,
    }],
    [threadPath('alice', 'bob'), {
      memberUids: ['alice', 'bob'], createdByUid: 'alice', createdAt: timestamp, updatedAt: timestamp,
    }],
    ['users/bob/blockedUsers/alice', { uid: 'alice', createdAt: timestamp }],
    ['users/charlie/blockedUsers/bob', { uid: 'bob', createdAt: timestamp }],
  ]);
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();

  await assertFails(getDoc(doc(aliceDb, 'users', 'bob', 'blockedUsers', 'alice')));
  await assertFails(setDoc(doc(verified('charlie').firestore(), threadPath('bob', 'charlie')), {
    memberUids: ['bob', 'charlie'], createdByUid: 'charlie',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, `${threadPath('alice', 'bob')}/messages/m1`), {
    senderUid: 'alice', text: 'Blocked', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(bobDb, 'users', 'bob', 'blockedUsers', 'charlie'), {
    uid: 'charlie', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'users', 'bob', 'blockedUsers', 'bob'), {
    uid: 'bob', createdAt: serverTimestamp(),
  }));
});

test('group creation atomically creates its owner membership and access stays membership-scoped', async () => {
  const database = verified('alice').firestore();
  const batch = writeBatch(database);
  batch.set(doc(database, 'groups', 'new-group'), {
    ownerUid: 'alice', name: 'Emulator group', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  batch.set(doc(database, 'groups', 'new-group', 'members', 'alice'), {
    uid: 'alice', role: 'owner', joinedAt: serverTimestamp(),
  });
  await assertSucceeds(batch.commit());

  await seedGroup('g1');
  await assertSucceeds(getDoc(doc(verified('dana').firestore(), 'groups', 'g1')));
  await assertFails(getDoc(doc(verified('mallory').firestore(), 'groups', 'g1')));
  await assertFails(getDoc(doc(verified('mallory').firestore(), 'groups', 'g1', 'members', 'bob')));
});

test('group member role controls member administration and group messages', async () => {
  await seedGroup('g2');
  const ownerDb = verified('alice').firestore();
  const adminDb = verified('bob').firestore();
  const memberDb = verified('dana').firestore();

  await assertSucceeds(setDoc(doc(adminDb, 'groups', 'g2', 'members', 'erin'), {
    uid: 'erin', role: 'member', joinedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(adminDb, 'groups', 'g2', 'members', 'frank'), {
    uid: 'frank', role: 'admin', joinedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(ownerDb, 'groups', 'g2', 'members', 'frank'), {
    uid: 'frank', role: 'admin', joinedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(adminDb, 'groups', 'g2', 'members', 'dana'), { role: 'admin' }));
  await assertSucceeds(updateDoc(doc(ownerDb, 'groups', 'g2', 'members', 'dana'), { role: 'admin' }));
  await assertSucceeds(setDoc(doc(memberDb, 'groups', 'g2', 'messages', 'm1'), {
    senderUid: 'dana', text: 'Emulator-only group message', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(verified('mallory').firestore(), 'groups', 'g2', 'messages', 'm2'), {
    senderUid: 'mallory', text: 'Not a member', createdAt: serverTimestamp(),
  }));
});

test('a user can query only their group and server membership projections', async () => {
  await seedGroup('membership-group');
  await seedServer('membership-server');
  const database = verified('bob').firestore();
  const ownMemberships = query(collectionGroup(database, 'members'), where('uid', '==', 'bob'));
  const snapshot = await assertSucceeds(getDocs(ownMemberships));
  if (snapshot.size !== 2) {
    throw new Error(`Expected two own membership documents, received ${snapshot.size}.`);
  }
  await assertFails(getDocs(query(collectionGroup(database, 'members'), where('uid', '==', 'alice'))));
});

test('server membership and role permissions gate channels, messages, roles, and invites', async () => {
  await seedServer('s1');
  const bobDb = verified('bob').firestore();
  const caraDb = verified('cara').firestore();
  const aliceDb = verified('alice').firestore();
  const daveDb = verified('dave').firestore();
  const outsiderDb = verified('mallory').firestore();

  await assertSucceeds(getDoc(doc(bobDb, 'servers', 's1')));
  await assertFails(getDoc(doc(outsiderDb, 'servers', 's1')));
  await assertSucceeds(getDoc(doc(bobDb, 'servers', 's1', 'channels', 'general')));
  await assertFails(getDoc(doc(outsiderDb, 'servers', 's1', 'channels', 'general')));
  await assertSucceeds(setDoc(doc(bobDb, 'servers', 's1', 'channels', 'general', 'messages', 'm1'), {
    senderUid: 'bob', text: 'Emulator-only server message', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(outsiderDb, 'servers', 's1', 'channels', 'general', 'messages', 'm2'), {
    senderUid: 'mallory', text: 'Not allowed', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'servers', 's1', 'channels', 'new-channel'), {
    name: 'nope', createdByUid: 'bob', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(caraDb, 'servers', 's1', 'channels', 'moderated'), {
    name: 'moderated', createdByUid: 'cara', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'servers', 's1', 'roles', 'elevated'), serverRole('Elevated', ['manageInvites'])));
  await assertSucceeds(setDoc(doc(aliceDb, 'servers', 's1', 'roles', 'trusted'), serverRole('Trusted', ['viewChannels'], true)));
  await assertSucceeds(setDoc(doc(daveDb, 'servers', 's1', 'members', 'erin'), {
    uid: 'erin', roleId: 'basic', joinedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(daveDb, 'servers', 's1', 'members', 'frank'), {
    uid: 'frank', roleId: 'inviter', joinedAt: serverTimestamp(),
  }));

  await assertFails(setDoc(doc(bobDb, 'servers', 's1', 'invites', 'invite-1'), {
    codeHash: 'a'.repeat(64), createdByUid: 'bob', roleId: 'basic',
    expiresAt: timestamp, maxUses: 5, uses: 0, revoked: false, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(caraDb, 'servers', 's1', 'invites', 'invite-2'), {
    codeHash: 'b'.repeat(64), createdByUid: 'cara', roleId: 'basic',
    expiresAt: timestamp, maxUses: 5, uses: 0, revoked: false, createdAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(bobDb, 'servers', 's1', 'invites', 'invite-2')));
  await assertSucceeds(getDoc(doc(caraDb, 'servers', 's1', 'invites', 'invite-2')));
  await assertFails(deleteDoc(doc(bobDb, 'servers', 's1', 'roles', 'basic')));
  await assertSucceeds(deleteDoc(doc(aliceDb, 'servers', 's1', 'roles', 'unused')));
});

test('server creation requires an atomic owner membership and serverQuota slot', async () => {
  const database = verified('alice').firestore();
  const batch = writeBatch(database);
  batch.set(doc(database, 'servers', 'new-server'), {
    ownerUid: 'alice',
    name: 'Emulator server',
    iconKey: 'controller',
    colorKey: 'cyan',
    memberCount: 1,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });
  batch.set(doc(database, 'servers', 'new-server', 'members', 'alice'), {
    uid: 'alice', roleId: 'owner', joinedAt: serverTimestamp(),
  });
  batch.set(doc(database, 'users', 'alice', 'serverQuota', 'summary'), {
    uid: 'alice',
    createdServerIds: ['new-server'],
    updatedAt: serverTimestamp(),
  });
  await assertSucceeds(batch.commit());
  await assertFails(setDoc(doc(verified('bob').firestore(), 'servers', 'orphan-server'), {
    ownerUid: 'bob', name: 'No member', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
});

test('server quota caps created servers at 3 per user and enforces 24h public invite join/revoke', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const future24h = Timestamp.fromDate(new Date(Date.now() + 23 * 60 * 60 * 1000));
  const future48h = Timestamp.fromDate(new Date(Date.now() + 48 * 60 * 60 * 1000));
  const pastTime = Timestamp.fromDate(new Date(Date.now() - 60 * 1000));

  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'users', 'alice', 'serverQuota', 'summary'), {
      uid: 'alice',
      createdServerIds: ['srv-1', 'srv-2', 'srv-3'],
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-1'), {
      ownerUid: 'alice', name: 'Gece Takımı', iconKey: 'controller', colorKey: 'cyan', memberCount: 1,
      createdAt: timestamp, updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-1', 'members', 'alice'), {
      uid: 'alice', roleId: 'owner', joinedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-1', 'roles', 'member'), {
      name: 'Üye', colorKey: 'cyan', priority: 1, permissions: ['viewChannels', 'sendMessages'],
      createdByUid: 'alice', createdAt: timestamp, updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-1', 'roles', 'mod'), {
      name: 'Mod', colorKey: 'violet', priority: 10, permissions: ['viewChannels', 'sendMessages', 'pinMessages', 'manageServer'],
      createdByUid: 'alice', createdAt: timestamp, updatedAt: timestamp,
    });
  });

  // 4th server creation must be rejected.
  const overflowBatch = writeBatch(aliceDb);
  overflowBatch.set(doc(aliceDb, 'servers', 'srv-4'), {
    ownerUid: 'alice', name: 'Fourth', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  overflowBatch.set(doc(aliceDb, 'servers', 'srv-4', 'members', 'alice'), {
    uid: 'alice', roleId: 'owner', joinedAt: serverTimestamp(),
  });
  overflowBatch.set(doc(aliceDb, 'users', 'alice', 'serverQuota', 'summary'), {
    uid: 'alice', createdServerIds: ['srv-1', 'srv-2', 'srv-3', 'srv-4'], updatedAt: serverTimestamp(),
  });
  await assertFails(overflowBatch.commit());

  // Listing serverInvites or serverQuota is forbidden.
  await assertFails(getDocs(collection(bobDb, 'serverInvites')));
  await assertFails(getDocs(collection(aliceDb, 'users', 'alice', 'serverQuota')));

  // Invite longer than 25h is rejected.
  await assertFails(setDoc(doc(aliceDb, 'serverInvites', 'LONG9999'), {
    code: 'LONG9999', serverId: 'srv-1', inviteId: 'inv-long', serverName: 'Gece Takımı',
    roleId: 'member', createdByUid: 'alice', expiresAt: future48h, revoked: false, createdAt: serverTimestamp(),
  }));

  // Valid 24h invite allows non-member single-doc get and atomic join.
  await assertSucceeds(setDoc(doc(aliceDb, 'serverInvites', 'JOIN2026'), {
    code: 'JOIN2026', serverId: 'srv-1', inviteId: 'inv-1', serverName: 'Gece Takımı',
    iconKey: 'controller', colorKey: 'cyan', memberCount: 1,
    roleId: 'member', createdByUid: 'alice', expiresAt: future24h, revoked: false, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(bobDb, 'serverInvites', 'JOIN2026')));

  const joinBatch = writeBatch(bobDb);
  joinBatch.set(doc(bobDb, 'servers', 'srv-1', 'members', 'bob'), {
    uid: 'bob', roleId: 'member', inviteCode: 'JOIN2026', joinedAt: serverTimestamp(),
  });
  joinBatch.update(doc(bobDb, 'servers', 'srv-1'), {
    memberCount: 2, updatedAt: serverTimestamp(),
  });
  await assertSucceeds(joinBatch.commit());

  // Expired or revoked invite cannot be used by cara.
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'serverInvites', 'EXP2026'), {
      code: 'EXP2026', serverId: 'srv-1', inviteId: 'inv-exp', serverName: 'Gece Takımı',
      roleId: 'member', createdByUid: 'alice', expiresAt: pastTime, revoked: false, createdAt: timestamp,
    });
  });
  const caraDb = verified('cara').firestore();
  await assertFails(setDoc(doc(caraDb, 'servers', 'srv-1', 'members', 'cara'), {
    uid: 'cara', roleId: 'member', inviteCode: 'EXP2026', joinedAt: serverTimestamp(),
  }));

  // Read-only channel denies posting by regular member, allows owner.
  await assertSucceeds(setDoc(doc(aliceDb, 'servers', 'srv-1', 'channels', 'duyuru'), {
    name: 'duyuru', type: 'text', order: 1, accessMode: 'readonly', allowedRoleIds: [],
    slowmodeSeconds: 15, retentionSeconds: 3600,
    createdByUid: 'alice', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'servers', 'srv-1', 'channels', 'duyuru', 'messages', 'm1'), {
    senderUid: 'bob', text: 'Forbidden post', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(aliceDb, 'servers', 'srv-1', 'channels', 'duyuru', 'messages', 'm1'), {
    senderUid: 'alice', text: 'Allowed announcement', createdAt: serverTimestamp(),
  }));

  // Expired channel message can be cleaned up by another member.
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'servers', 'srv-1', 'channels', 'duyuru', 'messages', 'expired-m'), {
      senderUid: 'alice', text: 'Old', createdAt: timestamp, expiresAt: pastTime, pinned: false,
    });
  });
  await assertSucceeds(deleteDoc(doc(bobDb, 'servers', 'srv-1', 'channels', 'duyuru', 'messages', 'expired-m')));

  // Atomic ownership transfer when owner leaves.
  const transferBatch = writeBatch(aliceDb);
  transferBatch.update(doc(aliceDb, 'servers', 'srv-1', 'members', 'bob'), {
    roleId: 'owner',
  });
  transferBatch.delete(doc(aliceDb, 'servers', 'srv-1', 'members', 'alice'));
  transferBatch.update(doc(aliceDb, 'servers', 'srv-1'), {
    ownerUid: 'bob', memberCount: 1, updatedAt: serverTimestamp(),
  });
  await assertSucceeds(transferBatch.commit());
});

test('DM supports retention, slowmode, pinning, and expired message cleanup', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const futureExpiry = Timestamp.fromDate(new Date(Date.now() + 3600 * 1000));
  const pastExpiry = Timestamp.fromDate(new Date(Date.now() - 60 * 1000));

  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'friendships', 'alice', 'relationships', 'bob'), {
      memberUids: ['alice', 'bob'], requesterUid: 'alice', recipientUid: 'bob',
      status: 'accepted', createdAt: timestamp, updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'directConversations', 'alice', 'threads', 'bob'), {
      memberUids: ['alice', 'bob'], createdByUid: 'alice',
      createdAt: timestamp, updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'old-exp'), {
      senderUid: 'alice', text: 'Expired DM', createdAt: timestamp, expiresAt: pastExpiry, pinned: false,
    });
  });

  // Update slowmode + retention with valid values; reject invalid slowmode.
  await assertSucceeds(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob'), {
    slowmodeSeconds: 15, retentionSeconds: 86400, updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob'), {
    slowmodeSeconds: 7, retentionSeconds: 86400, updatedAt: serverTimestamp(),
  }));

  // Send message with future expiresAt and pin it.
  await assertSucceeds(setDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'dm-1'), {
    senderUid: 'alice', text: 'Pinned note', createdAt: serverTimestamp(), expiresAt: futureExpiry, pinned: false,
  }));
  await assertSucceeds(updateDoc(doc(bobDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'dm-1'), {
    pinned: true,
  }));
  await assertSucceeds(updateDoc(doc(bobDb, 'directConversations', 'alice', 'threads', 'bob'), {
    pinnedMessageId: 'dm-1', pinnedMessageText: 'Pinned note', pinnedByUid: 'bob', pinnedAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));

  // Expired DM can be deleted by the other participant.
  await assertSucceeds(deleteDoc(doc(bobDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'old-exp')));
});

test('notification tokens are private to the owning verified UID', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const token = doc(aliceDb, 'users', 'alice', 'notificationTokens', 'device-hash');
  await assertSucceeds(setDoc(token, {
    uid: 'alice', token: 'emulator-fake-token', platform: 'android',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(token));
  await assertFails(getDoc(doc(bobDb, 'users', 'alice', 'notificationTokens', 'device-hash')));
  await assertFails(setDoc(doc(bobDb, 'users', 'alice', 'notificationTokens', 'forged'), {
    uid: 'alice', token: 'forged-token', platform: 'android',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(unverified('alice').firestore(), 'users', 'alice', 'notificationTokens', 'device-hash')));
});

test('reports can be created and read only by their verified reporter, then are immutable', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const report = doc(aliceDb, 'reports', 'report-1');
  await assertSucceeds(setDoc(report, {
    reporterUid: 'alice', subjectUid: 'bob', category: 'other', details: 'Emulator-only report fixture',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(report));
  await assertFails(getDoc(doc(bobDb, 'reports', 'report-1')));
  await assertFails(updateDoc(report, { details: 'changed' }));
  await assertFails(setDoc(doc(bobDb, 'reports', 'forged'), {
    reporterUid: 'alice', subjectUid: 'bob', category: 'spam', details: 'forged',
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'reports', 'self-report'), {
    reporterUid: 'alice', subjectUid: 'alice', category: 'other', details: 'invalid',
    createdAt: serverTimestamp(),
  }));
});

test('calls enforce friends-only unblocked creation, participant access, lifecycle transitions, and ICE candidate scoping', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const malloryDb = verified('mallory').firestore();

  // Seed accepted friendship between alice and bob; mallory is not a friend.
  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'friendships', 'alice', 'relationships', 'bob'), {
      memberUids: ['alice', 'bob'],
      requesterUid: 'alice',
      receiverUid: 'bob',
      status: 'accepted',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'friendships', 'alice', 'relationships', 'cara'), {
      memberUids: ['alice', 'cara'],
      requesterUid: 'alice',
      receiverUid: 'cara',
      status: 'accepted',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'users', 'cara', 'blockedUsers', 'alice'), {
      uid: 'alice',
      createdAt: timestamp,
    });
  });

  // Reading non-existent call doc must not fail with permission-denied.
  await assertSucceeds(getDoc(doc(aliceDb, 'calls', 'does-not-exist')));

  // Non-friends and blocked pairs cannot create calls.
  await assertFails(setDoc(doc(aliceDb, 'calls', 'bad-nonfriend'), {
    memberUids: ['alice', 'mallory'],
    callerUid: 'alice',
    calleeUid: 'mallory',
    callType: 'audio',
    status: 'ringing',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'calls', 'bad-blocked'), {
    memberUids: ['alice', 'cara'],
    callerUid: 'alice',
    calleeUid: 'cara',
    callType: 'audio',
    status: 'ringing',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));

  // Unsorted memberUids or non-ringing initial status are denied.
  await assertFails(setDoc(doc(aliceDb, 'calls', 'bad-unsorted'), {
    memberUids: ['bob', 'alice'],
    callerUid: 'alice',
    calleeUid: 'bob',
    callType: 'video',
    status: 'ringing',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'calls', 'bad-status'), {
    memberUids: ['alice', 'bob'],
    callerUid: 'alice',
    calleeUid: 'bob',
    callType: 'audio',
    status: 'accepted',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));

  // Valid ringing call with offer succeeds for accepted unblocked friends.
  const callRefAlice = doc(aliceDb, 'calls', 'call-1');
  await assertSucceeds(setDoc(callRefAlice, {
    memberUids: ['alice', 'bob'],
    callerUid: 'alice',
    calleeUid: 'bob',
    callType: 'video',
    status: 'ringing',
    offer: { type: 'offer', sdp: 'v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n' },
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));

  // Outsider cannot read or list calls; participants can list their own calls.
  await assertFails(getDoc(doc(malloryDb, 'calls', 'call-1')));
  await assertSucceeds(getDocs(query(collection(bobDb, 'calls'), where('memberUids', 'array-contains', 'bob'), where('status', '==', 'ringing'))));
  await assertFails(getDocs(query(collection(malloryDb, 'calls'), where('memberUids', 'array-contains', 'alice'))));

  // Caller cannot accept own call.
  await assertFails(updateDoc(callRefAlice, {
    status: 'accepted',
    updatedAt: serverTimestamp(),
  }));

  // ICE candidates are owner-write, participant-read, outsider-denied.
  await assertSucceeds(setDoc(doc(aliceDb, 'calls', 'call-1', 'callerCandidates', 'c1'), {
    senderUid: 'alice',
    memberUids: ['alice', 'bob'],
    candidate: 'candidate:1 1 UDP 2122252543 192.0.2.1 54400 typ host',
    sdpMid: '0',
    sdpMLineIndex: 0,
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'calls', 'call-1', 'callerCandidates', 'c2'), {
    senderUid: 'bob',
    memberUids: ['alice', 'bob'],
    candidate: 'candidate:forged',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDocs(query(collection(bobDb, 'calls', 'call-1', 'callerCandidates'), where('memberUids', 'array-contains', 'bob'))));
  await assertFails(getDocs(query(collection(malloryDb, 'calls', 'call-1', 'callerCandidates'), where('memberUids', 'array-contains', 'alice'))));

  // Callee accepts call with answer SDP and adds callee candidate.
  await assertSucceeds(updateDoc(doc(bobDb, 'calls', 'call-1'), {
    status: 'accepted',
    answer: { type: 'answer', sdp: 'v=0\r\no=- 2 2 IN IP4 127.0.0.1\r\n' },
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(bobDb, 'calls', 'call-1', 'calleeCandidates', 'cc1'), {
    senderUid: 'bob',
    memberUids: ['alice', 'bob'],
    candidate: 'candidate:2 1 UDP 2122252543 192.0.2.2 54401 typ host',
    sdpMid: '0',
    sdpMLineIndex: 0,
    createdAt: serverTimestamp(),
  }));

  // Participant ends call; terminal state cannot revert.
  await assertSucceeds(updateDoc(callRefAlice, {
    status: 'ended',
    endedAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(bobDb, 'calls', 'call-1'), {
    status: 'accepted',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(deleteDoc(callRefAlice));
});

test('voice rooms enforce server membership, channel role gating, own participant writes, and endpoint-scoped signals', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const caraDb = verified('cara').firestore();
  const malloryDb = verified('mallory').firestore();

  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'servers', 'srv-voice'), {
      ownerUid: 'alice',
      name: 'Ses Sunucusu',
      iconKey: 'controller',
      colorKey: 'cyan',
      memberCount: 3,
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'roles', 'member'), {
      name: 'Üye',
      colorKey: 'cyan',
      priority: 1,
      permissions: ['viewChannels', 'sendMessages'],
      createdByUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'roles', 'vip'), {
      name: 'VIP',
      colorKey: 'violet',
      priority: 10,
      permissions: ['viewChannels', 'sendMessages'],
      createdByUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'members', 'alice'), {
      uid: 'alice',
      roleId: 'owner',
      joinedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'members', 'bob'), {
      uid: 'bob',
      roleId: 'vip',
      joinedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'members', 'cara'), {
      uid: 'cara',
      roleId: 'member',
      joinedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'channels', 'voice-open'), {
      name: 'Takım Odası 1',
      type: 'voice',
      order: 1,
      accessMode: 'everyone',
      allowedRoleIds: [],
      createdByUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'channels', 'voice-vip'), {
      name: 'VIP Oda',
      type: 'voice',
      order: 2,
      accessMode: 'roles',
      allowedRoleIds: ['vip'],
      createdByUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-voice', 'channels', 'text-only'), {
      name: 'genel',
      type: 'text',
      order: 0,
      accessMode: 'everyone',
      allowedRoleIds: [],
      createdByUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
  });

  // Reading non-existent participant or signal doc must not throw permission-denied for verified member.
  await assertSucceeds(getDoc(doc(aliceDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants', 'nobody')));
  await assertSucceeds(getDoc(doc(aliceDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals', 'no-sig')));

  // Outsider cannot list voiceParticipants or write to a text channel as voice.
  await assertFails(getDocs(collection(malloryDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants')));
  await assertFails(setDoc(doc(aliceDb, 'servers', 'srv-voice', 'channels', 'text-only', 'voiceParticipants', 'alice'), {
    uid: 'alice',
    displayName: 'Alice',
    avatarKey: 'astronaut|cyan|none|none',
    isMuted: false,
    isDeafened: false,
    isVideoOn: false,
    isScreenSharing: false,
    isSpeaking: false,
    joinedAt: serverTimestamp(),
    lastSeenAt: serverTimestamp(),
  }));

  // Role-gated voice channel rejects cara (member) and allows bob (vip).
  await assertFails(setDoc(doc(caraDb, 'servers', 'srv-voice', 'channels', 'voice-vip', 'voiceParticipants', 'cara'), {
    uid: 'cara',
    displayName: 'Cara',
    avatarKey: 'astronaut|cyan|none|none',
    isMuted: false,
    isDeafened: false,
    isVideoOn: false,
    isScreenSharing: false,
    isSpeaking: false,
    joinedAt: serverTimestamp(),
    lastSeenAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-vip', 'voiceParticipants', 'bob'), {
    uid: 'bob',
    displayName: 'Bob',
    avatarKey: 'astronaut|cyan|none|none',
    isMuted: false,
    isDeafened: false,
    isVideoOn: false,
    isScreenSharing: false,
    isSpeaking: false,
    joinedAt: serverTimestamp(),
    lastSeenAt: serverTimestamp(),
  }));

  // Alice and Bob join open voice channel; Bob cannot forge Alice's participant doc.
  await assertSucceeds(setDoc(doc(aliceDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants', 'alice'), {
    uid: 'alice',
    displayName: 'Alice',
    avatarKey: 'astronaut|cyan|none|none',
    isMuted: false,
    isDeafened: false,
    isVideoOn: false,
    isScreenSharing: false,
    isSpeaking: false,
    joinedAt: serverTimestamp(),
    lastSeenAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants', 'bob'), {
    uid: 'bob',
    displayName: 'Bob',
    avatarKey: 'astronaut|cyan|none|none',
    isMuted: false,
    isDeafened: false,
    isVideoOn: false,
    isScreenSharing: false,
    isSpeaking: false,
    joinedAt: serverTimestamp(),
    lastSeenAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants', 'alice'), {
    uid: 'alice',
    displayName: 'Forged',
    isMuted: true,
    isDeafened: false,
    isVideoOn: false,
    isScreenSharing: false,
    isSpeaking: false,
    joinedAt: serverTimestamp(),
    lastSeenAt: serverTimestamp(),
  }));
  await assertSucceeds(getDocs(collection(caraDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants')));

  // Participant can update mute/heartbeat; non-matching joinedAt is denied.
  await assertSucceeds(updateDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants', 'bob'), {
    isMuted: true,
    isDeafened: true,
    lastSeenAt: serverTimestamp(),
  }));

  // Signaling: Alice -> Bob offer succeeds only because both are participants; self-signal or non-participant target fails.
  const sigRef = doc(aliceDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals', 'sig-1');
  await assertSucceeds(setDoc(sigRef, {
    fromUid: 'alice',
    toUid: 'bob',
    type: 'offer',
    payload: { type: 'offer', sdp: 'v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n' },
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals', 'sig-not-in-room'), {
    fromUid: 'alice',
    toUid: 'cara',
    type: 'offer',
    payload: { type: 'offer', sdp: 'v=0\r\nfake' },
    createdAt: serverTimestamp(),
  }));

  // Third member (Cara) and outsider (Mallory) cannot read or list Alice<->Bob signals.
  await assertFails(getDoc(doc(caraDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals', 'sig-1')));
  await assertFails(getDocs(collection(caraDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals')));
  await assertFails(getDocs(query(collection(malloryDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals'), where('toUid', '==', 'bob'))));

  // Bob can read/list his incoming signals, cannot update, can delete after consuming.
  await assertSucceeds(getDocs(query(collection(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals'), where('toUid', '==', 'bob'))));
  await assertFails(updateDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals', 'sig-1'), {
    type: 'answer',
  }));
  await assertSucceeds(deleteDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceSignals', 'sig-1')));
  await assertSucceeds(deleteDoc(doc(bobDb, 'servers', 'srv-voice', 'channels', 'voice-open', 'voiceParticipants', 'bob')));
});

test('photoQuota enforces daily 15 limit, day rollover reset, and self-only access', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const aliceQuota = doc(aliceDb, 'photoQuota', 'alice');

  // Empty doc get succeeds for owner and fails for others.
  await assertSucceeds(getDoc(aliceQuota));
  await assertFails(getDoc(doc(bobDb, 'photoQuota', 'alice')));
  await assertFails(getDocs(collection(aliceDb, 'photoQuota')));

  // Cannot start at count 2 or invalid dateKey.
  await assertFails(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: '2026-12-25',
    count: 2,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: 'today',
    count: 1,
    updatedAt: serverTimestamp(),
  }));

  // First photo starts count at 1, second increments to 2.
  await assertSucceeds(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: '2026-12-25',
    count: 1,
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: '2026-12-25',
    count: 2,
    updatedAt: serverTimestamp(),
  }));

  // Skipping count is rejected.
  await assertFails(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: '2026-12-25',
    count: 4,
    updatedAt: serverTimestamp(),
  }));

  // At 15/15 on the same day, 16th is rejected; new day resets to 1.
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'photoQuota', 'alice'), {
      uid: 'alice',
      dateKey: '2026-12-25',
      count: 15,
      updatedAt: timestamp,
    });
  });
  await assertFails(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: '2026-12-25',
    count: 16,
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(aliceQuota, {
    uid: 'alice',
    dateKey: '2026-12-26',
    count: 1,
    updatedAt: serverTimestamp(),
  }));
});

test('DM, channel messages, and publicProfiles validate Cloudinary URLs and 24h image expiry', async () => {
  const aliceDb = verified('alice').firestore();
  const validCloudinary = 'https://res.cloudinary.com/demo/image/upload/v1/enano/chat_24h/photo.jpg';
  const validExpiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000);
  const tooLongExpiresAt = new Date(Date.now() + 30 * 60 * 60 * 1000);

  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'friendships', 'alice', 'relationships', 'bob'), {
      memberUids: ['alice', 'bob'],
      requesterUid: 'alice',
      receiverUid: 'bob',
      status: 'accepted',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'directConversations', 'alice', 'threads', 'bob'), {
      memberUids: ['alice', 'bob'],
      lastMessageText: '',
      lastMessageSenderUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-photo'), {
      ownerUid: 'alice',
      name: 'Foto Sunucusu',
      iconKey: 'controller',
      colorKey: 'cyan',
      memberCount: 1,
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-photo', 'members', 'alice'), {
      uid: 'alice',
      roleId: 'owner',
      joinedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'servers', 'srv-photo', 'channels', 'general'), {
      name: 'genel',
      type: 'text',
      order: 0,
      accessMode: 'everyone',
      allowedRoleIds: [],
      createdByUid: 'alice',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
  });

  // publicProfiles accepts Cloudinary photoUrl/bannerUrl and rejects non-Cloudinary URLs.
  const aliceProfile = doc(aliceDb, 'publicProfiles', 'alice');
  await assertSucceeds(setDoc(aliceProfile, {
    uid: 'alice',
    displayName: 'Alice',
    bio: '',
    avatarCharacter: 'astronaut',
    avatarBackground: 'violet',
    avatarPattern: 'solid',
    profileBadge: 'none',
    photoUrl: validCloudinary,
    bannerUrl: validCloudinary,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(aliceProfile, {
    photoUrl: 'https://evil.example.com/pic.jpg',
    updatedAt: serverTimestamp(),
  }));

  // DM photo message without caption succeeds with valid Cloudinary URL and 24h expiry.
  await assertSucceeds(setDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'img-ok'), {
    senderUid: 'alice',
    text: '',
    imageUrl: validCloudinary,
    imageExpiresAt: validExpiresAt,
    pinned: false,
    createdAt: serverTimestamp(),
  }));

  // DM photo message rejects non-Cloudinary URL or >25h expiry or missing imageUrl with empty text.
  await assertFails(setDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'img-bad-host'), {
    senderUid: 'alice',
    text: '',
    imageUrl: 'https://example.com/photo.jpg',
    imageExpiresAt: validExpiresAt,
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'img-bad-exp'), {
    senderUid: 'alice',
    text: '',
    imageUrl: validCloudinary,
    imageExpiresAt: tooLongExpiresAt,
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'empty-no-img'), {
    senderUid: 'alice',
    text: '',
    createdAt: serverTimestamp(),
  }));

  // Server channel photo message follows the same strict validation.
  await assertSucceeds(setDoc(doc(aliceDb, 'servers', 'srv-photo', 'channels', 'general', 'messages', 'ch-img-ok'), {
    senderUid: 'alice',
    text: 'Fotoğraf',
    imageUrl: validCloudinary,
    imageExpiresAt: validExpiresAt,
    pinned: false,
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'servers', 'srv-photo', 'channels', 'general', 'messages', 'ch-img-bad'), {
    senderUid: 'alice',
    text: '',
    imageUrl: 'https://example.com/bad.jpg',
    imageExpiresAt: validExpiresAt,
    createdAt: serverTimestamp(),
  }));
});

test('server owner can delete server with members/voiceSignals while non-owner cannot', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  await seedServer('srv-del');
  await seed([
    ['serverQuota/alice', { uid: 'alice', createdServerIds: ['srv-del'], updatedAt: timestamp }],
    ['servers/srv-del/voiceSignals/sig-1', {
      fromUid: 'bob',
      toUid: 'alice',
      channelId: 'general',
      type: 'offer',
      createdAt: timestamp,
    }],
  ]);

  await assertFails(deleteDoc(doc(bobDb, 'servers', 'srv-del')));
  await assertFails(deleteDoc(doc(bobDb, 'servers', 'srv-del', 'voiceSignals', 'sig-1')));

  await assertSucceeds(deleteDoc(doc(aliceDb, 'servers', 'srv-del', 'voiceSignals', 'sig-1')));
  const finalBatch = writeBatch(aliceDb);
  finalBatch.delete(doc(aliceDb, 'servers', 'srv-del', 'members', 'alice'));
  finalBatch.delete(doc(aliceDb, 'servers', 'srv-del'));
  finalBatch.set(doc(aliceDb, 'serverQuota', 'alice'), {
    uid: 'alice',
    createdServerIds: [],
    updatedAt: serverTimestamp(),
  });
  await assertSucceeds(finalBatch.commit());
});

test('DM hiddenAt per-user hide and DM/server soft-delete 1h expiry rules enforce authorship and timestamps', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const oneHourLater = new Date(Date.now() + 60 * 60 * 1000);
  const tenHoursLater = new Date(Date.now() + 10 * 60 * 60 * 1000);

  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'friendships', 'alice', 'relationships', 'bob'), {
      memberUids: ['alice', 'bob'],
      requesterUid: 'alice',
      receiverUid: 'bob',
      status: 'accepted',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'directConversations', 'alice', 'threads', 'bob'), {
      memberUids: ['alice', 'bob'],
      lastMessageText: 'Selam',
      lastMessageSenderUid: 'bob',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
    await setDoc(doc(adminDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'm1'), {
      senderUid: 'alice',
      text: 'Gizli metin',
      pinned: false,
      createdAt: timestamp,
    });
  });
  await seedServer('srv-soft');
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'servers', 'srv-soft', 'channels', 'general', 'messages', 'cm1'), {
      senderUid: 'bob',
      text: 'Kanal mesajı',
      pinned: false,
      createdAt: timestamp,
    });
  });

  // Self hiddenAt update allowed; forging other user's hiddenAt denied.
  await assertFails(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob'), {
    'hiddenAt.bob': serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob'), {
    'hiddenAt.alice': serverTimestamp(),
  }));

  // Non-author cannot soft-delete; >2h expiry or wrong placeholder denied; valid 1h soft-delete succeeds.
  await assertFails(updateDoc(doc(bobDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'm1'), {
    text: 'Bu mesaj silindi',
    isDeleted: true,
    deletedAt: serverTimestamp(),
    expiresAt: oneHourLater,
    pinned: false,
    imageUrl: null,
    imageExpiresAt: null,
  }));
  await assertFails(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'm1'), {
    text: 'Bu mesaj silindi',
    isDeleted: true,
    deletedAt: serverTimestamp(),
    expiresAt: tenHoursLater,
    pinned: false,
    imageUrl: null,
    imageExpiresAt: null,
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'm1'), {
    text: 'Bu mesaj silindi',
    isDeleted: true,
    deletedAt: serverTimestamp(),
    expiresAt: oneHourLater,
    pinned: false,
    imageUrl: null,
    imageExpiresAt: null,
  }));
  // Already soft-deleted message cannot be edited or pinned.
  await assertFails(updateDoc(doc(aliceDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'm1'), {
    text: 'Geri getir',
    editedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(bobDb, 'directConversations', 'alice', 'threads', 'bob', 'messages', 'm1'), {
    pinned: true,
  }));

  // Server message soft-delete works for author and blocks non-author / further edits.
  await assertFails(updateDoc(doc(aliceDb, 'servers', 'srv-soft', 'channels', 'general', 'messages', 'cm1'), {
    text: 'Bu mesaj silindi',
    isDeleted: true,
    deletedAt: serverTimestamp(),
    expiresAt: oneHourLater,
    pinned: false,
    imageUrl: null,
    imageExpiresAt: null,
  }));
  await assertSucceeds(updateDoc(doc(bobDb, 'servers', 'srv-soft', 'channels', 'general', 'messages', 'cm1'), {
    text: 'Bu mesaj silindi',
    isDeleted: true,
    deletedAt: serverTimestamp(),
    expiresAt: oneHourLater,
    pinned: false,
    imageUrl: null,
    imageExpiresAt: null,
  }));
  await assertFails(updateDoc(doc(bobDb, 'servers', 'srv-soft', 'channels', 'general', 'messages', 'cm1'), {
    text: 'Düzenleme',
    editedAt: serverTimestamp(),
  }));
});

test('accepted calls allow bidirectional WebRTC renegotiation offer/answer without spoofing peer UID', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  await environment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'calls', 'call-reneg'), {
      memberUids: ['alice', 'bob'],
      callerUid: 'alice',
      calleeUid: 'bob',
      callType: 'audio',
      status: 'accepted',
      offer: { type: 'offer', sdp: 'v=0\r\ninit-offer' },
      offerSeq: 1,
      offerByUid: 'alice',
      answer: { type: 'answer', sdp: 'v=0\r\ninit-answer' },
      answerSeq: 1,
      answerByUid: 'bob',
      createdAt: timestamp,
      updatedAt: timestamp,
    });
  });

  // Callee (bob) can send renegotiation offer (e.g., turning on camera/screen share) & caller answers.
  await assertFails(updateDoc(doc(bobDb, 'calls', 'call-reneg'), {
    offer: { type: 'offer', sdp: 'v=0\r\nspoof' },
    offerSeq: 2,
    offerByUid: 'alice',
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(bobDb, 'calls', 'call-reneg'), {
    offer: { type: 'offer', sdp: 'v=0\r\nbob-screen-offer' },
    offerSeq: 2,
    offerByUid: 'bob',
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, 'calls', 'call-reneg'), {
    answer: { type: 'answer', sdp: 'v=0\r\nalice-screen-answer' },
    answerSeq: 2,
    answerByUid: 'alice',
    updatedAt: serverTimestamp(),
  }));
});

test('3D salon rules enforce 5-user cap, seat ownership, and owner-only cinema playback', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const caraDb = verified('cara').firestore();
  const outsiderDb = verified('zoe').firestore();
  await seedServer('srv-salon');
  await seed([
    ['servers/srv-salon/members/eva', serverMember('eva', 'basic')],
    ['servers/srv-salon/members/finn', serverMember('finn', 'basic')],
  ]);

  const salonRefAlice = doc(aliceDb, 'servers', 'srv-salon', 'salons', 'cinema-1');
  const salonRefBob = doc(bobDb, 'servers', 'srv-salon', 'salons', 'cinema-1');
  const salonRefCara = doc(caraDb, 'servers', 'srv-salon', 'salons', 'cinema-1');

  // Basic member cannot create salon; owner can create cinema salon.
  await assertFails(setDoc(salonRefBob, {
    name: 'Sinema',
    venueType: 'cinema',
    ownerUid: 'bob',
    activeUids: [],
    seatOwners: {},
    videoId: '',
    isPlaying: false,
    positionSec: 0,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(salonRefAlice, {
    name: 'Gece Sineması',
    venueType: 'cinema',
    ownerUid: 'alice',
    activeUids: [],
    seatOwners: {},
    videoId: '',
    isPlaying: false,
    positionSec: 0,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  }));

  // Non-member cannot read salon.
  await assertFails(getDoc(doc(outsiderDb, 'servers', 'srv-salon', 'salons', 'cinema-1')));

  // Bob can join activeUids, reserve unique character human_1, and claim empty seat 0.
  await assertSucceeds(updateDoc(salonRefBob, {
    activeUids: ['bob'],
    seatOwners: { '0': 'bob' },
    characterOwners: { human_1: 'bob' },
    updatedAt: serverTimestamp(),
  }));

  // Cara cannot steal Bob's occupied seat 0, steal human_1, or join if activeUids exceeds 5.
  await assertFails(updateDoc(salonRefCara, {
    activeUids: ['bob', 'cara'],
    seatOwners: { '0': 'cara' },
    characterOwners: { human_1: 'bob', human_2: 'cara' },
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(salonRefCara, {
    activeUids: ['bob', 'cara'],
    characterOwners: { human_1: 'cara' },
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(salonRefCara, {
    activeUids: ['alice', 'bob', 'cara', 'dave', 'eva', 'finn'],
    updatedAt: serverTimestamp(),
  }));

  // Bob cannot hold two characters at once, but can switch from human_1 to human_3.
  await assertFails(updateDoc(salonRefBob, {
    characterOwners: { human_1: 'bob', human_3: 'bob' },
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(salonRefBob, {
    characterOwners: { human_1: null, human_3: 'bob' },
    updatedAt: serverTimestamp(),
  }));

  // Cara can now take the released human_1.
  await assertSucceeds(updateDoc(salonRefCara, {
    activeUids: ['bob', 'cara'],
    characterOwners: { human_1: 'cara', human_3: 'bob' },
    updatedAt: serverTimestamp(),
  }));

  // Non-owner cannot change YouTube videoId/playback/videoSeq; owner can.
  await assertFails(updateDoc(salonRefBob, {
    videoId: 'dQw4w9WgXcQ',
    isPlaying: true,
    positionSec: 12,
    videoSeq: 1,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(salonRefBob, {
    videoSeq: 2,
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(salonRefAlice, {
    videoId: 'dQw4w9WgXcQ',
    isPlaying: true,
    positionSec: 0,
    videoSeq: 1,
    updatedAt: serverTimestamp(),
  }));

  // Any server member can toggle the wall light switch, pick valid color/brightness,
  // while invalid hex colors or out-of-range brightness values are rejected.
  await assertSucceeds(updateDoc(salonRefBob, {
    lightsOn: false,
    lightColor: 'ff4fcb',
    lightBrightness: 0.45,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(salonRefBob, {
    lightColor: 'not-hex',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(salonRefBob, {
    lightBrightness: 0.05,
    updatedAt: serverTimestamp(),
  }));

  // Heartbeat and stale-member eviction: active members cannot be evicted, stale ones can.
  const nowMs = Date.now();
  await assertSucceeds(updateDoc(salonRefBob, {
    memberHeartbeats: { bob: nowMs },
    updatedAt: serverTimestamp(),
  }));
  // Active Bob cannot be evicted by Cara.
  await assertFails(updateDoc(salonRefCara, {
    activeUids: ['cara'],
    characterOwners: { human_1: 'cara', human_3: null },
    memberHeartbeats: {},
    updatedAt: serverTimestamp(),
  }));
  // Seed Bob as stale (> 75s old heartbeat) and confirm Cara can evict Bob cleanly.
  await environment.withSecurityRulesDisabled(async (context) => {
    await updateDoc(doc(context.firestore(), 'servers', 'srv-salon', 'salons', 'cinema-1'), {
      seatOwners: { '0': 'bob' },
      memberHeartbeats: { bob: nowMs - 90000, cara: nowMs },
    });
  });
  await assertSucceeds(updateDoc(salonRefCara, {
    activeUids: ['cara'],
    seatOwners: { '0': null },
    characterOwners: { human_1: 'cara', human_3: null },
    memberHeartbeats: { cara: nowMs },
    updatedAt: serverTimestamp(),
  }));
});

test('3D salon avatars and activity logs enforce membership, authorship, and cleanup', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const caraDb = verified('cara').firestore();
  const outsiderDb = verified('zoe').firestore();
  await seedServer('srv-logs');

  const nowMs = Date.now();
  await seed([
    ['servers/srv-logs/salons/cinema-2', {
      name: 'Log Sineması',
      venueType: 'cinema',
      ownerUid: 'alice',
      activeUids: ['bob', 'cara'],
      seatOwners: {},
      characterOwners: { human_1: 'bob', human_2: 'cara' },
      memberHeartbeats: { bob: nowMs - 90000, cara: nowMs },
      videoId: '',
      isPlaying: false,
      positionSec: 0,
      createdAt: timestamp,
      updatedAt: timestamp,
    }],
  ]);

  const bobAvatarRef = doc(bobDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'avatars', 'bob');
  const bobAvatarAsCara = doc(caraDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'avatars', 'bob');
  const bobAvatarAsOutsider = doc(outsiderDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'avatars', 'bob');

  // Self can write valid standing/walking avatar pose; members can read; outsider denied.
  await assertSucceeds(setDoc(bobAvatarRef, {
    uid: 'bob',
    x: 1.5,
    z: 3.2,
    rotY: 2.1,
    animState: 'walk',
    characterKey: 'human_1',
    seatIndex: null,
    displayName: 'Bob',
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(bobAvatarAsCara));
  await assertSucceeds(getDocs(collection(caraDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'avatars')));
  await assertFails(getDoc(bobAvatarAsOutsider));

  // Spoofing another user's avatar doc, invalid animState, bad characterKey, or invalid seatIndex rejected.
  await assertFails(setDoc(bobAvatarAsCara, {
    uid: 'bob',
    x: 0,
    z: 5,
    rotY: 0,
    animState: 'idle',
    characterKey: 'human_1',
    seatIndex: null,
    displayName: 'Bob',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(bobAvatarRef, {
    uid: 'bob',
    x: 0,
    z: 5,
    rotY: 0,
    animState: 'fly',
    characterKey: 'human_1',
    seatIndex: null,
    displayName: 'Bob',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(bobAvatarRef, {
    uid: 'bob',
    x: 0,
    z: 5,
    rotY: 0,
    animState: 'sit',
    characterKey: 'robot_1',
    seatIndex: 0,
    displayName: 'Bob',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(bobAvatarRef, {
    uid: 'bob',
    x: 0,
    z: 5,
    rotY: 0,
    animState: 'sit',
    characterKey: 'human_1',
    seatIndex: 5,
    displayName: 'Bob',
    updatedAt: serverTimestamp(),
  }));

  // Stale Bob avatar can be cleaned up by Cara; active Cara avatar cannot be deleted by Bob.
  const caraAvatarRef = doc(caraDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'avatars', 'cara');
  await assertSucceeds(setDoc(caraAvatarRef, {
    uid: 'cara',
    x: 0.4,
    z: 4.1,
    rotY: 3.1,
    animState: 'idle',
    characterKey: 'human_2',
    seatIndex: null,
    displayName: 'Cara',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(deleteDoc(doc(bobDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'avatars', 'cara')));
  await assertSucceeds(deleteDoc(bobAvatarAsCara));

  // Self can re-create and delete own avatar.
  await assertSucceeds(setDoc(bobAvatarRef, {
    uid: 'bob',
    x: 0.1,
    z: 5.2,
    rotY: 3.14,
    animState: 'idle',
    characterKey: 'human_1',
    seatIndex: null,
    displayName: 'Bob',
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(bobAvatarRef));

  // Activity logs: valid self-authored entry allowed, readable by members, blocked for outsiders.
  const bobLogRef = doc(bobDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'logs', 'log-1');
  await assertSucceeds(setDoc(bobLogRef, {
    actorUid: 'bob',
    actorName: 'Bob',
    eventType: 'video_forward_10',
    message: 'Bob videoyu 10 sn ileri aldı',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(caraDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'logs', 'log-1')));
  await assertFails(getDoc(doc(outsiderDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'logs', 'log-1')));

  // Forged actorUid, invalid eventType, updates, and non-owner deletes are denied.
  await assertFails(setDoc(doc(caraDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'logs', 'log-forged'), {
    actorUid: 'bob',
    actorName: 'Bob',
    eventType: 'join',
    message: 'Bob salona katıldı',
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'logs', 'log-bad-type'), {
    actorUid: 'bob',
    actorName: 'Bob',
    eventType: 'hack_salon',
    message: 'Geçersiz olay',
    createdAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(bobLogRef, { message: 'Değiştirildi' }));
  await assertFails(deleteDoc(bobLogRef));

  // Salon owner can delete logs during salon cleanup.
  await assertSucceeds(deleteDoc(doc(aliceDb, 'servers', 'srv-logs', 'salons', 'cinema-2', 'logs', 'log-1')));
});

test('3D salon voice fallback subcollections enforce membership, self-write, and cleanup', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const caraDb = verified('cara').firestore();
  const outsiderDb = verified('zoe').firestore();
  await seedServer('srv-voice');
  await seed([
    ['servers/srv-voice/salons/cinema-v1', {
      name: 'Sesli Sinema',
      venueType: 'cinema',
      ownerUid: 'alice',
      activeUids: ['bob', 'cara'],
      seatOwners: {},
      characterOwners: { human_1: 'bob', human_2: 'cara' },
      memberHeartbeats: {},
      videoId: '',
      isPlaying: false,
      positionSec: 0,
      createdAt: timestamp,
      updatedAt: timestamp,
    }],
  ]);

  const bobVoiceRef = doc(bobDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceParticipants', 'bob');
  const bobVoiceAsCara = doc(caraDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceParticipants', 'bob');
  const bobVoiceAsOutsider = doc(outsiderDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceParticipants', 'bob');

  await assertSucceeds(setDoc(bobVoiceRef, {
    uid: 'bob',
    isMuted: false,
    isSpeaking: true,
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(bobVoiceAsCara));
  await assertSucceeds(getDocs(collection(caraDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceParticipants')));
  await assertFails(getDoc(bobVoiceAsOutsider));
  await assertFails(setDoc(bobVoiceAsCara, {
    uid: 'bob',
    isMuted: true,
    isSpeaking: false,
    updatedAt: serverTimestamp(),
  }));

  const sigRef = doc(bobDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-1');
  await assertSucceeds(setDoc(sigRef, {
    fromUid: 'bob',
    toUid: 'cara',
    type: 'offer',
    payload: { type: 'offer', sdp: 'v=0...' },
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(caraDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-1')));
  await assertFails(getDoc(doc(outsiderDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-1')));
  await assertFails(setDoc(doc(bobDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-self'), {
    fromUid: 'bob',
    toUid: 'bob',
    type: 'offer',
    payload: { type: 'offer', sdp: 'v=0...' },
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(caraDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-spoof'), {
    fromUid: 'bob',
    toUid: 'alice',
    type: 'offer',
    payload: { type: 'offer', sdp: 'v=0...' },
    createdAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(caraDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-1'), {
    type: 'answer',
  }));
  await assertSucceeds(deleteDoc(doc(caraDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceSignals', 'sig-1')));
  await assertSucceeds(deleteDoc(doc(aliceDb, 'servers', 'srv-voice', 'salons', 'cinema-v1', 'voiceParticipants', 'bob')));
});

test('unmatched paths remain denied for verified clients', async () => {
  const database = verified('alice').firestore();
  await assertFails(getDoc(doc(database, 'unmodeledCollection', 'record')));
  await assertFails(setDoc(doc(database, 'unmodeledCollection', 'record'), { uid: 'alice' }));
});
