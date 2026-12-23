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
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import {
  deleteObject,
  getBytes,
  listAll,
  ref,
  uploadBytes,
} from 'firebase/storage';

const projectId = 'demo-mobileapp';
const environment = await initializeTestEnvironment({
  projectId,
  firestore: { rules: readFileSync('firestore.rules', 'utf8') },
  storage: { rules: readFileSync('storage.rules', 'utf8') },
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
  await environment.clearStorage();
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

  test(`Storage denies downloads and uploads for ${label}`, async () => {
    const storage = makeContext().storage();
    const target = ref(storage, 'private/record.txt');
    await assertFails(getBytes(target));
    await assertFails(uploadBytes(target, new Uint8Array([1, 2, 3])));
  });
}

test('public profiles are readable by the owner or verified users only when visibility is public', async () => {
  await seed([
    ['publicProfiles/alice', {
      uid: 'alice', displayName: 'Alice', createdAt: timestamp, updatedAt: timestamp,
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
  await assertSucceeds(getDoc(doc(bobDb, 'publicProfiles', 'alice')));
  await assertSucceeds(getDoc(doc(aliceDb, 'publicProfiles', 'alice')));
  await assertFails(getDoc(doc(bobDb, 'publicProfiles', 'cara')));
  await assertSucceeds(getDoc(doc(verified('cara').firestore(), 'publicProfiles', 'cara')));
  await assertFails(getDocs(collection(bobDb, 'publicProfiles')));
  await assertSucceeds(setDoc(doc(aliceDb, 'publicProfiles', 'alice'), {
    uid: 'alice', displayName: 'Alice Updated', createdAt: timestamp, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), {
    displayName: 'Alice Profile', bio: '', avatarPath: 'users/alice/profile/avatar/a1',
    coverPath: 'users/alice/profile/cover/c1', updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(bobDb, 'publicProfiles', 'alice'), {
    uid: 'alice', displayName: 'Impersonated', createdAt: timestamp, updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(aliceDb, 'publicProfiles', 'bob'), {
    uid: 'bob', displayName: 'Wrong owner', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), { uid: 'bob' }));
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), { createdAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), { email: 'private@example.invalid' }));
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), { bio: 'x'.repeat(161) }));
  await assertFails(updateDoc(doc(aliceDb, 'publicProfiles', 'alice'), { displayName: '' }));

  const newProfileDb = verified('new-profile').firestore();
  await assertSucceeds(setDoc(doc(newProfileDb, 'publicProfiles', 'new-profile'), {
    uid: 'new-profile', displayName: 'New', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  const usernameSpoofDb = verified('username-spoof').firestore();
  await assertFails(setDoc(doc(usernameSpoofDb, 'publicProfiles', 'username-spoof'), {
    uid: 'username-spoof', username: 'taken', displayName: 'Spoofed',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(usernameSpoofDb, 'publicProfiles', 'username-spoof'), {
    uid: 'username-spoof', displayName: 'Has private email', email: 'private@example.invalid',
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
  const timestampSpoofDb = verified('timestamp-spoof').firestore();
  await assertFails(setDoc(doc(timestampSpoofDb, 'publicProfiles', 'timestamp-spoof'), {
    uid: 'timestamp-spoof', displayName: 'Spoofed', createdAt: timestamp, updatedAt: serverTimestamp(),
  }));

  await seed([['publicProfiles/alice', {
    uid: 'alice', username: 'reserved_name', usernameChangedAt: timestamp,
    displayName: 'Backend managed', createdAt: timestamp, updatedAt: timestamp,
  }]]);
  const backendManaged = doc(aliceDb, 'publicProfiles', 'alice');
  await assertSucceeds(updateDoc(backendManaged, { displayName: 'Still client-editable', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(backendManaged, { username: 'different_name' }));
  await assertFails(updateDoc(backendManaged, { usernameChangedAt: serverTimestamp() }));
  await assertFails(deleteDoc(backendManaged));

  const reservations = doc(aliceDb, 'usernameReservations', 'reserved_name');
  await assertFails(getDoc(reservations));
  await assertFails(getDocs(collection(aliceDb, 'usernameReservations')));
  await assertFails(setDoc(reservations, { uid: 'alice' }));
  await assertFails(deleteDoc(reservations));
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

test('direct conversations and messages are accessible only to participants', async () => {
  const aliceDb = verified('alice').firestore();
  const bobDb = verified('bob').firestore();
  const outsiderDb = verified('mallory').firestore();
  const conversation = doc(aliceDb, threadPath('alice', 'bob'));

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
  await assertSucceeds(getDoc(doc(bobDb, `${threadPath('alice', 'bob')}/messages/m1`)));
  await assertFails(getDoc(doc(outsiderDb, `${threadPath('alice', 'bob')}/messages/m1`)));
  await assertFails(setDoc(doc(outsiderDb, `${threadPath('alice', 'bob')}/messages/m2`), {
    senderUid: 'mallory', text: 'Not allowed', createdAt: serverTimestamp(),
  }));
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

for (const [label, makeContext] of [
  ['unverified', () => unverified('unverified-user')],
  ['verified but unrelated', () => verified('unrelated-user')],
]) {
  test(`Storage remains deny-all for ${label} clients`, async () => {
    const storage = makeContext().storage();
    const target = ref(storage, 'private/record.txt');
    await assertFails(getBytes(target));
    await assertFails(uploadBytes(target, new Uint8Array([1, 2, 3])));
  });
}

test('Storage profile assets enforce owner writes, public visibility reads, and deny listing', async () => {
  await seed([['privateUsers/alice', {
    uid: 'alice', email: 'alice@example.invalid', profileVisibility: 'public',
    createdAt: timestamp, updatedAt: timestamp,
  }]]);
  const ownerStorage = verified('alice').storage();
  const otherStorage = verified('bob').storage();
  const avatarOwner = ref(ownerStorage, 'users/alice/profile/avatar/avatar-1');
  const coverOwner = ref(ownerStorage, 'users/alice/profile/cover/cover-1');
  const avatarOther = ref(otherStorage, 'users/alice/profile/avatar/avatar-1');

  await assertSucceeds(uploadBytes(avatarOwner, new Uint8Array([1, 2, 3]), { contentType: 'image/png' }));
  await assertSucceeds(uploadBytes(coverOwner, new Uint8Array([4, 5, 6]), { contentType: 'image/webp' }));
  await assertSucceeds(getBytes(avatarOther));
  await assertSucceeds(getBytes(coverOwner));
  await assertFails(uploadBytes(ref(otherStorage, 'users/alice/profile/avatar/forged'), new Uint8Array([7]), {
    contentType: 'image/png',
  }));
  await assertFails(deleteObject(ref(otherStorage, 'users/alice/profile/avatar/avatar-1')));
  await assertFails(listAll(ref(ownerStorage, 'users/alice/profile/avatar')));
  await assertSucceeds(uploadBytes(avatarOwner, new Uint8Array([8, 9]), { contentType: 'image/jpeg' }));
  await assertSucceeds(deleteObject(coverOwner));

  await seed([['privateUsers/alice', {
    uid: 'alice', email: 'alice@example.invalid', profileVisibility: 'private',
    createdAt: timestamp, updatedAt: timestamp,
  }]]);
  await assertFails(getBytes(avatarOther));
  await assertSucceeds(getBytes(avatarOwner));
  await assertSucceeds(deleteObject(avatarOwner));
});

test('Storage profile assets reject unverified users, invalid MIME types, and oversized objects', async () => {
  await seed([['privateUsers/alice', {
    uid: 'alice', email: 'alice@example.invalid', profileVisibility: 'public',
    createdAt: timestamp, updatedAt: timestamp,
  }]]);
  const ownerStorage = verified('alice').storage();
  const unverifiedStorage = unverified('alice').storage();
  const strangerStorage = verified('stranger').storage();

  await assertFails(uploadBytes(ref(ownerStorage, 'users/alice/profile/avatar/not-image'), new Uint8Array([1]), {
    contentType: 'text/plain',
  }));
  await assertFails(uploadBytes(ref(ownerStorage, 'users/alice/profile/avatar/unsupported'), new Uint8Array([1]), {
    contentType: 'image/gif',
  }));
  await assertSucceeds(uploadBytes(
    ref(ownerStorage, 'users/alice/profile/avatar/maximum'),
    new Uint8Array(5 * 1024 * 1024),
    { contentType: 'image/jpeg' },
  ));
  await assertFails(uploadBytes(
    ref(ownerStorage, 'users/alice/profile/avatar/too-large'),
    new Uint8Array(5 * 1024 * 1024 + 1),
    { contentType: 'image/png' },
  ));
  await assertSucceeds(uploadBytes(
    ref(ownerStorage, 'users/alice/profile/cover/maximum'),
    new Uint8Array(8 * 1024 * 1024),
    { contentType: 'image/webp' },
  ));
  await assertFails(uploadBytes(
    ref(ownerStorage, 'users/alice/profile/cover/too-large'),
    new Uint8Array(8 * 1024 * 1024 + 1),
    { contentType: 'image/jpeg' },
  ));
  await assertFails(getBytes(ref(unverifiedStorage, 'users/alice/profile/avatar/maximum')));
  await assertFails(uploadBytes(ref(unverifiedStorage, 'users/alice/profile/avatar/unverified'), new Uint8Array([1]), {
    contentType: 'image/png',
  }));
  await assertSucceeds(getBytes(ref(strangerStorage, 'users/alice/profile/avatar/maximum')));
  await assertFails(deleteObject(ref(strangerStorage, 'users/alice/profile/avatar/maximum')));
});
