import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  assertFails,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  doc,
  getDoc,
  setDoc,
} from 'firebase/firestore';
import {
  getBytes,
  ref,
  uploadBytes,
} from 'firebase/storage';

const projectId = 'demo-mobileapp';
const environment = await initializeTestEnvironment({
  projectId,
  firestore: { rules: readFileSync('firestore.rules', 'utf8') },
  storage: { rules: readFileSync('storage.rules', 'utf8') },
});

test.after(async () => {
  await environment.cleanup();
});

const requestContexts = [
  ['unauthenticated', () => environment.unauthenticatedContext()],
  [
    'signed in but not email verified',
    () => environment.authenticatedContext('unverified-user', {
      email: 'unverified@example.invalid',
      email_verified: false,
    }),
  ],
  [
    'signed in and email verified',
    () => environment.authenticatedContext('verified-user', {
      email: 'verified@example.invalid',
      email_verified: true,
    }),
  ],
];

for (const [label, createContext] of requestContexts) {
  test(`Firestore denies reads and writes for ${label}`, async () => {
    const context = createContext();
    const database = context.firestore();
    const target = doc(database, 'private', 'record');
    await assertFails(getDoc(target));
    await assertFails(setDoc(target, { value: 'not allowed' }));
  });

  test(`Storage denies downloads and uploads for ${label}`, async () => {
    const context = createContext();
    const storage = context.storage();
    const target = ref(storage, 'private/record.txt');
    await assertFails(getBytes(target));
    await assertFails(uploadBytes(target, new Uint8Array([1, 2, 3])));
  });
}
