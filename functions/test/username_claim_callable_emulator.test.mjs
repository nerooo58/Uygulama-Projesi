import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test, { after } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';

process.env.GCLOUD_PROJECT ??= 'demo-mobileapp';
process.env.FIRESTORE_EMULATOR_HOST ??= '127.0.0.1:8080';

const adminApp = initializeApp(
  { projectId: 'demo-mobileapp' },
  'enano-profile-callable-emulator-test',
);
const firestore = getFirestore(adminApp);

const authEndpoint =
  'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const callableEndpoint =
  'http://127.0.0.1:5001/demo-mobileapp/europe-west3/claimUsername';
const apiKey = 'fake-api-key';

async function postJson(url, payload, headers = {}) {
  const response = await fetch(url, {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...headers },
    body: JSON.stringify(payload),
  });
  const body = await response.json();
  return { response, body };
}

async function authRequest(method, payload) {
  const { response, body } = await postJson(
    `${authEndpoint}/${method}?key=${apiKey}`,
    payload,
  );
  assert.equal(
    response.ok,
    true,
    `${method} failed: ${JSON.stringify(body)}`,
  );
  return body;
}

async function callClaimUsername(username, idToken) {
  return postJson(
    callableEndpoint,
    { data: { username } },
    idToken ? { authorization: `Bearer ${idToken}` } : {},
  );
}

test('claimUsername rejects anonymous and unverified callers, accepts verified users', async () => {
  const suffix = randomUUID().replaceAll('-', '').slice(0, 12);
  const username = `verify_${suffix}`;

  const anonymous = await callClaimUsername(username);
  assert.equal(anonymous.body.error?.status, 'UNAUTHENTICATED');

  const email = `profile-${suffix}@example.com`;
  const password = `Enano-Test-${suffix}`;
  const created = await authRequest('accounts:signUp', {
    email,
    password,
    returnSecureToken: true,
  });
  let idToken = created.idToken;
  const profileReference = firestore.doc(`publicProfiles/${created.localId}`);

  try {
    await profileReference.set({
      uid: created.localId,
      displayName: 'Callable test profile',
      bio: '',
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    const unverified = await callClaimUsername(username, created.idToken);
    assert.equal(unverified.body.error?.status, 'PERMISSION_DENIED');

    const verification = await authRequest('accounts:sendOobCode', {
      requestType: 'VERIFY_EMAIL',
      idToken: created.idToken,
    });
    assert.equal(verification.email, email);
    const oobResponse = await fetch(
      'http://127.0.0.1:9099/emulator/v1/projects/demo-mobileapp/oobCodes',
    );
    assert.equal(oobResponse.ok, true);
    const { oobCodes } = await oobResponse.json();
    const oobCode = oobCodes.find(
      (code) => code.email === email && code.requestType === 'VERIFY_EMAIL',
    )?.oobCode;
    assert.equal(typeof oobCode, 'string');

    const verified = await authRequest('accounts:update', {
      oobCode,
      returnSecureToken: true,
    });
    assert.equal(verified.emailVerified, true);

    const signedIn = await authRequest('accounts:signInWithPassword', {
      email,
      password,
      returnSecureToken: true,
    });
    idToken = signedIn.idToken;
    const tokenClaims = JSON.parse(
      Buffer.from(idToken.split('.')[1], 'base64url').toString('utf8'),
    );
    assert.equal(tokenClaims.email_verified, true);

    const accepted = await callClaimUsername(username, idToken);
    assert.equal(accepted.response.ok, true, JSON.stringify(accepted.body));
    assert.equal(accepted.body.result?.username, username);
    assert.equal(accepted.body.result?.changed, true);
  } finally {
    await Promise.all([
      profileReference.delete(),
      firestore.doc(`usernameReservations/${username}`).delete(),
      authRequest('accounts:delete', { idToken }),
    ]);
  }
});

after(async () => {
  await adminApp.delete();
});
