import { type FirebaseApp, getApps, initializeApp } from 'firebase/app';
import { type Auth, connectAuthEmulator, getAuth } from 'firebase/auth';
import {
  type Firestore,
  connectFirestoreEmulator,
  getFirestore,
} from 'firebase/firestore';

export const APP_VERSION = '0.1.4';
export const APP_VERSION_CODE = 5;
export const APP_PACKAGE_NAME = 'com.nerooo58.mobileapp';

// Client Firebase configuration identifiers derived from the imported repository's
// lib/firebase_options.dart (not server credentials). Override via VITE_FIREBASE_* env vars.
const DEFAULT_FIREBASE_CONFIG = {
  apiKey: 'AIzaSyC-p3RnaPfUxRObB7ClIMh1IEdT1pGyQTk',
  authDomain: 'uygulamaproje.firebaseapp.com',
  projectId: 'uygulamaproje',
  storageBucket: 'uygulamaproje.firebasestorage.app',
  messagingSenderId: '39250477589',
  appId: '1:39250477589:android:4000e45d0c18047915841c',
};

export interface FirebaseServices {
  app: FirebaseApp;
  auth: Auth;
  db: Firestore;
}

let cachedServices: FirebaseServices | null = null;
let emulatorsConnected = false;

export function getFirebaseConfig() {
  return {
    apiKey: import.meta.env.VITE_FIREBASE_API_KEY || DEFAULT_FIREBASE_CONFIG.apiKey,
    authDomain:
      import.meta.env.VITE_FIREBASE_AUTH_DOMAIN ||
      DEFAULT_FIREBASE_CONFIG.authDomain,
    projectId:
      import.meta.env.VITE_FIREBASE_PROJECT_ID || DEFAULT_FIREBASE_CONFIG.projectId,
    storageBucket:
      import.meta.env.VITE_FIREBASE_STORAGE_BUCKET ||
      DEFAULT_FIREBASE_CONFIG.storageBucket,
    messagingSenderId:
      import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID ||
      DEFAULT_FIREBASE_CONFIG.messagingSenderId,
    appId: import.meta.env.VITE_FIREBASE_APP_ID || DEFAULT_FIREBASE_CONFIG.appId,
  };
}

export function initializeFirebaseServices(): FirebaseServices {
  if (cachedServices) return cachedServices;

  const existingApps = getApps();
  const app = existingApps.length > 0 ? existingApps[0] : initializeApp(getFirebaseConfig());
  const auth = getAuth(app);
  const db = getFirestore(app);

  if (import.meta.env.VITE_USE_FIREBASE_EMULATORS === 'true' && !emulatorsConnected) {
    connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
    connectFirestoreEmulator(db, '127.0.0.1', 8080);
    emulatorsConnected = true;
  }

  cachedServices = { app, auth, db };
  return cachedServices;
}
