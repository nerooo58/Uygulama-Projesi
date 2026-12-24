import {
  type Firestore,
  type Unsubscribe,
  doc,
  getDoc,
  onSnapshot,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

import { FirestorePaths } from '../../core/firestore/firestorePaths';
import {
  type PrivateProfileSettings,
  type ProfileRecord,
  ProfileUsernamePolicy,
  type SaveProfileInput,
  type SaveProfileResult,
  dateFromFirestore,
  privateSettingsFromData,
  profileRecordFromSnapshot,
} from './profileModel';
import {
  buildProfileDetailsPayload,
  formatUsernameCooldown,
  planProfileSave,
} from './profileRules';

function getErrorCode(err: unknown): string {
  return typeof err === 'object' && err !== null && 'code' in err
    ? String((err as { code: unknown }).code)
    : '';
}

function friendlyProfileError(err: unknown, context: 'details' | 'username'): string {
  const code = getErrorCode(err);
  if (code === 'permission-denied') {
    if (context === 'username') {
      return 'Kullanıcı adı alınmış olabilir veya son değişiklikten bu yana 48 saat geçmemiş olabilir.';
    }
    return 'Profil bilgileri kaydedilemedi. Oturumunuzu ve bağlantınızı kontrol edin.';
  }
  if (code === 'unavailable' || code === 'deadline-exceeded') {
    return 'Bağlantı kurulamadı. İnternet bağlantınızı kontrol edip yeniden deneyin.';
  }
  if (err instanceof Error && err.message) {
    return err.message;
  }
  return 'Profil kaydedilemedi. Bağlantınızı kontrol edip yeniden deneyin.';
}

export class ProfileRepository {
  private readonly db: Firestore;

  constructor(db: Firestore) {
    this.db = db;
  }

  private profileRef(uid: string) {
    return doc(this.db, FirestorePaths.publicProfile(uid));
  }

  private privateRef(uid: string) {
    return doc(this.db, FirestorePaths.privateUser(uid));
  }

  private usernameReservationRef(username: string) {
    return doc(this.db, FirestorePaths.usernameReservation(username));
  }

  watchProfile(
    uid: string,
    onNext: (profile: ProfileRecord | null) => void,
    onError: (error: Error) => void,
  ): Unsubscribe {
    return onSnapshot(
      this.profileRef(uid),
      (snapshot) => onNext(profileRecordFromSnapshot(snapshot)),
      onError,
    );
  }

  async getProfile(uid: string): Promise<ProfileRecord | null> {
    const snapshot = await getDoc(this.profileRef(uid));
    return profileRecordFromSnapshot(snapshot);
  }

  /**
   * Updates only displayName, bio, and preset avatar/banner keys.
   * Never touches username, usernameChangedAt, /usernameReservations, or legacy path fields.
   */
  async saveProfileDetails(input: Omit<SaveProfileInput, 'username'>): Promise<void> {
    const detailsPayload = buildProfileDetailsPayload(input);
    const profileRef = this.profileRef(input.uid);
    const snapshot = await getDoc(profileRef);

    if (snapshot.exists()) {
      await updateDoc(profileRef, {
        ...detailsPayload,
        updatedAt: serverTimestamp(),
      });
    } else {
      await setDoc(profileRef, {
        uid: input.uid,
        ...detailsPayload,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }
  }

  /**
   * Atomically claims a normalized username (and releases the previous reservation if any).
   * Should only be called when the normalized username actually changed and is not in 48h cooldown.
   */
  async changeUsername({
    uid,
    currentUsername,
    newUsername,
  }: {
    uid: string;
    currentUsername: string | null;
    newUsername: string;
  }): Promise<void> {
    const cleanNew = ProfileUsernamePolicy.normalize(newUsername);
    const cleanCurrent = ProfileUsernamePolicy.normalize(currentUsername);

    if (!cleanNew || !ProfileUsernamePolicy.isValid(cleanNew)) {
      throw new Error(
        'Kullanıcı adı 3-24 karakter olmalı; ayrılmış veya geçersiz ad kullanılamaz.',
      );
    }
    if (cleanCurrent !== null && !ProfileUsernamePolicy.isValid(cleanCurrent)) {
      throw new Error(
        'Kayıtlı kullanıcı adı biçimi güvenli biçimde değiştirilemiyor.',
      );
    }
    if (cleanNew === cleanCurrent) return;

    const batch = writeBatch(this.db);
    batch.update(this.profileRef(uid), {
      username: cleanNew,
      usernameChangedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    batch.set(this.usernameReservationRef(cleanNew), {
      uid,
      claimedAt: serverTimestamp(),
      releasedAt: null,
      reusableAt: null,
    });
    if (cleanCurrent !== null) {
      batch.update(this.usernameReservationRef(cleanCurrent), {
        releasedAt: serverTimestamp(),
      });
    }
    await batch.commit();
  }

  /**
   * Decoupled profile save flow:
   * 1. Always saves display name, bio, avatar, and banner cleanly without touching /usernameReservations
   *    when the normalized username has not changed or is still inside its 48h cooldown.
   * 2. Runs the atomic /usernameReservations batch ONLY when the normalized username actually changed.
   */
  async saveProfile(input: SaveProfileInput): Promise<SaveProfileResult> {
    const profileRef = this.profileRef(input.uid);
    const snapshot = await getDoc(profileRef);
    const existing = snapshot.exists() ? snapshot.data() : {};
    const currentUsername =
      typeof existing.username === 'string' ? existing.username : null;
    const currentChangedAt = dateFromFirestore(existing.usernameChangedAt);

    const plan = planProfileSave({
      details: {
        displayName: input.displayName,
        bio: input.bio,
        avatarCharacter: input.avatarCharacter,
        avatarBackground: input.avatarBackground,
        avatarPattern: input.avatarPattern,
        profileBadge: input.profileBadge,
      },
      currentUsername,
      requestedUsername: input.username,
      usernameChangedAt: currentChangedAt,
    });

    // New profile creation with a username claim must commit atomically so Rules
    // getAfter() checks pass for both publicProfiles and usernameReservations.
    if (!snapshot.exists()) {
      if (plan.shouldRunUsernameBatch && plan.usernameDecision.status === 'change') {
        const nextUsername = plan.usernameDecision.normalizedUsername;
        const batch = writeBatch(this.db);
        batch.set(profileRef, {
          uid: input.uid,
          ...plan.detailsPayload,
          username: nextUsername,
          usernameChangedAt: serverTimestamp(),
          createdAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        });
        batch.set(this.usernameReservationRef(nextUsername), {
          uid: input.uid,
          claimedAt: serverTimestamp(),
          releasedAt: null,
          reusableAt: null,
        });
        await batch.commit();

        return {
          profileSaved: true,
          usernameUpdated: true,
          savedProfile: {
            uid: input.uid,
            ...plan.detailsPayload,
            username: nextUsername,
            usernameChangedAt: new Date(),
          },
        };
      }

      if (plan.usernameDecision.status === 'invalid') {
        throw new Error(
          'Kullanıcı adı 3-24 karakter olmalı; ayrılmış veya geçersiz ad kullanılamaz.',
        );
      }

      await setDoc(profileRef, {
        uid: input.uid,
        ...plan.detailsPayload,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });

      return {
        profileSaved: true,
        usernameUpdated: false,
        savedProfile: {
          uid: input.uid,
          ...plan.detailsPayload,
          username: null,
          usernameChangedAt: null,
        },
      };
    }

    // Existing profile: save details FIRST without touching username, usernameChangedAt,
    // /usernameReservations, or legacy avatarPath/coverPath fields.
    try {
      await updateDoc(profileRef, {
        ...plan.detailsPayload,
        updatedAt: serverTimestamp(),
      });
    } catch (err: unknown) {
      throw new Error(friendlyProfileError(err, 'details'));
    }

    const baseSavedProfile: ProfileRecord = {
      uid: input.uid,
      ...plan.detailsPayload,
      username: currentUsername,
      usernameChangedAt: currentChangedAt,
    };

    if (!plan.shouldRunUsernameBatch) {
      if (plan.usernameDecision.status === 'locked') {
        return {
          profileSaved: true,
          usernameUpdated: false,
          usernameLockedRemainingMs: plan.usernameDecision.remainingMs,
          usernameError: `Kullanıcı adı kilitli (${formatUsernameCooldown(plan.usernameDecision.remainingMs)}). Diğer profil bilgileriniz kaydedildi.`,
          savedProfile: baseSavedProfile,
        };
      }
      if (plan.usernameDecision.status === 'cannot_remove') {
        return {
          profileSaved: true,
          usernameUpdated: false,
          usernameError:
            'Kullanıcı adı kaldırılamaz. Diğer profil bilgileriniz kaydedildi.',
          savedProfile: baseSavedProfile,
        };
      }
      if (plan.usernameDecision.status === 'invalid') {
        return {
          profileSaved: true,
          usernameUpdated: false,
          usernameError:
            'Kullanıcı adı geçersiz. Diğer profil bilgileriniz kaydedildi.',
          savedProfile: baseSavedProfile,
        };
      }
      return {
        profileSaved: true,
        usernameUpdated: false,
        savedProfile: baseSavedProfile,
      };
    }

    // Only runs when normalized username actually changed and cooldown elapsed.
    if (plan.usernameDecision.status === 'change') {
      try {
        await this.changeUsername({
          uid: input.uid,
          currentUsername: plan.usernameDecision.previousUsername,
          newUsername: plan.usernameDecision.normalizedUsername,
        });
        return {
          profileSaved: true,
          usernameUpdated: true,
          savedProfile: {
            ...baseSavedProfile,
            username: plan.usernameDecision.normalizedUsername,
            usernameChangedAt: new Date(),
          },
        };
      } catch (err: unknown) {
        return {
          profileSaved: true,
          usernameUpdated: false,
          usernameError: `${friendlyProfileError(err, 'username')} Diğer profil bilgileriniz kaydedildi.`,
          savedProfile: baseSavedProfile,
        };
      }
    }

    return {
      profileSaved: true,
      usernameUpdated: false,
      savedProfile: baseSavedProfile,
    };
  }

  async getOrCreatePrivateSettings(
    uid: string,
    email: string,
  ): Promise<PrivateProfileSettings> {
    const cleanEmail = email.trim();
    if (!cleanEmail) {
      throw new Error('Doğrulanmış hesap e-postası bulunamadı.');
    }

    const ref = this.privateRef(uid);
    const snapshot = await getDoc(ref);
    if (!snapshot.exists()) {
      await setDoc(ref, {
        uid,
        email: cleanEmail,
        profileVisibility: 'private',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
      return { email: cleanEmail, isPublic: false };
    }

    const data = snapshot.data();
    const storedEmail =
      typeof data.email === 'string' && data.email.length > 0
        ? data.email
        : cleanEmail;
    if (storedEmail !== cleanEmail) {
      await updateDoc(ref, {
        email: cleanEmail,
        updatedAt: serverTimestamp(),
      });
    }

    return privateSettingsFromData({ ...data, email: cleanEmail });
  }

  async setProfileVisibility(
    uid: string,
    email: string,
    isPublic: boolean,
  ): Promise<void> {
    const cleanEmail = email.trim();
    if (!cleanEmail) {
      throw new Error('Doğrulanmış hesap e-postası bulunamadı.');
    }

    const ref = this.privateRef(uid);
    const snapshot = await getDoc(ref);
    const visibility = isPublic ? 'public' : 'private';
    if (snapshot.exists()) {
      await updateDoc(ref, {
        email: cleanEmail,
        profileVisibility: visibility,
        updatedAt: serverTimestamp(),
      });
    } else {
      await setDoc(ref, {
        uid,
        email: cleanEmail,
        profileVisibility: visibility,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }
  }
}
