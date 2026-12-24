import { type DocumentSnapshot, Timestamp } from 'firebase/firestore';

import {
  ProfileAvatarCatalog,
  ProfileUsernamePolicy,
  PRESET_AVATARS,
  PRESET_BANNERS,
  USERNAME_COOLDOWN_MS,
  formatUsernameCooldown,
  getUsernameCooldownRemainingMs,
  isUsernameCooldownActive,
  type AvatarBackground,
  type AvatarCharacter,
  type AvatarPattern,
  type PresetAvatarOption,
  type PresetBannerOption,
  type ProfileBadge,
} from './profileRules';

export {
  ProfileAvatarCatalog,
  ProfileUsernamePolicy,
  PRESET_AVATARS,
  PRESET_BANNERS,
  USERNAME_COOLDOWN_MS,
  formatUsernameCooldown,
  getUsernameCooldownRemainingMs,
  isUsernameCooldownActive,
  type AvatarBackground,
  type AvatarCharacter,
  type AvatarPattern,
  type PresetAvatarOption,
  type PresetBannerOption,
  type ProfileBadge,
};

export interface ProfileRecord {
  uid: string;
  displayName: string;
  username: string | null;
  bio: string;
  avatarCharacter: string;
  avatarBackground: string;
  avatarPattern: string;
  profileBadge: string;
  usernameChangedAt: Date | null;
}

export function dateFromFirestore(value: unknown): Date | null {
  if (value instanceof Timestamp) return value.toDate();
  if (value instanceof Date) return value;
  return null;
}

export function profileRecordFromData(
  uid: string,
  data: Record<string, unknown>,
): ProfileRecord {
  return {
    uid,
    displayName: typeof data.displayName === 'string' ? data.displayName : '',
    username: typeof data.username === 'string' ? data.username : null,
    bio: typeof data.bio === 'string' ? data.bio : '',
    avatarCharacter:
      typeof data.avatarCharacter === 'string'
        ? data.avatarCharacter
        : ProfileAvatarCatalog.defaultCharacter,
    avatarBackground:
      typeof data.avatarBackground === 'string'
        ? data.avatarBackground
        : ProfileAvatarCatalog.defaultBackground,
    avatarPattern:
      typeof data.avatarPattern === 'string'
        ? data.avatarPattern
        : ProfileAvatarCatalog.defaultPattern,
    profileBadge:
      typeof data.profileBadge === 'string'
        ? data.profileBadge
        : ProfileAvatarCatalog.defaultBadge,
    usernameChangedAt: dateFromFirestore(data.usernameChangedAt),
  };
}

export function profileRecordFromSnapshot(
  snapshot: DocumentSnapshot,
): ProfileRecord | null {
  if (!snapshot.exists()) return null;
  const data = snapshot.data();
  if (!data) return null;
  return profileRecordFromData(snapshot.id, data);
}

export interface PrivateProfileSettings {
  email: string;
  isPublic: boolean;
}

export function privateSettingsFromData(
  data: Record<string, unknown>,
): PrivateProfileSettings {
  return {
    email: typeof data.email === 'string' ? data.email : '',
    isPublic: data.profileVisibility === 'public',
  };
}

export interface SaveProfileInput {
  uid: string;
  displayName: string;
  bio: string;
  username: string | null;
  avatarCharacter: string;
  avatarBackground: string;
  avatarPattern: string;
  profileBadge: string;
}

export interface SaveProfileResult {
  profileSaved: boolean;
  usernameUpdated: boolean;
  usernameLockedRemainingMs?: number;
  usernameError?: string;
  savedProfile: ProfileRecord;
}
