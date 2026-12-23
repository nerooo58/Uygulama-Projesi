import { getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import {
  claimUsernameInTransaction,
  UsernameClaimError,
} from './username_claim_service.js';

if (getApps().length === 0) {
  initializeApp();
}

const db = getFirestore();

export const claimUsername = onCall(
  {
    region: 'europe-west3',
    timeoutSeconds: 30,
    memory: '256MiB',
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError('unauthenticated', 'Kullanıcı adı için oturum açın.');
    }

    const user = await getAuth().getUser(uid);
    if (!user.emailVerified) {
      throw new HttpsError(
        'permission-denied',
        'Kullanıcı adı için e-posta doğrulaması gerekir.',
      );
    }

    try {
      return await claimUsernameInTransaction({
        db,
        uid,
        requestedUsername: request.data?.username,
        now: new Date(),
      });
    } catch (error) {
      if (error instanceof UsernameClaimError) {
        throw new HttpsError(error.code, error.message);
      }
      throw new HttpsError('internal', 'Kullanıcı adı güvenli biçimde güncellenemedi.');
    }
  },
);
