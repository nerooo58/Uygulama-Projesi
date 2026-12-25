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

test('server creation requires an atomic owner membership', async () => {
  const database = verified('alice').firestore();
  const batch = writeBatch(database);
  batch.set(doc(database, 'servers', 'new-server'), {
    ownerUid: 'alice', name: 'Emulator server', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  });
  batch.set(doc(database, 'servers', 'new-server', 'members', 'alice'), {
    uid: 'alice', roleId: 'owner', joinedAt: serverTimestamp(),
  });
  await assertSucceeds(batch.commit());
  await assertFails(setDoc(doc(verified('bob').firestore(), 'servers', 'orphan-server'), {
    ownerUid: 'bob', name: 'No member', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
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

test('unmatched paths remain denied for verified clients', async () => {
  const database = verified('alice').firestore();
  await assertFails(getDoc(doc(database, 'unmodeledCollection', 'record')));
  await assertFails(setDoc(doc(database, 'unmodeledCollection', 'record'), { uid: 'alice' }));
});
