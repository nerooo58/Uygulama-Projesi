export type AvatarCharacter = 'astronaut' | 'fox' | 'cat' | 'robot' | 'owl' | 'alien';
export type AvatarBackground = 'violet' | 'cyan' | 'pink' | 'sunset' | 'ocean' | 'graphite';
export type AvatarPattern = 'solid' | 'diagonal' | 'dots' | 'rings';
export type ProfileBadge = 'none' | 'spark' | 'star' | 'bolt' | 'crown' | 'moon';

export const USERNAME_COOLDOWN_MS = 48 * 60 * 60 * 1000;

export interface PresetAvatarOption {
  key: 'astronaut' | 'fox' | 'cat' | 'robot';
  label: string;
}

export interface PresetBannerOption {
  id: string;
  label: string;
  background: 'violet' | 'cyan' | 'pink' | 'ocean';
  pattern: 'solid' | 'diagonal' | 'dots' | 'rings';
}

export const PRESET_AVATARS: readonly PresetAvatarOption[] = [
  { key: 'astronaut', label: 'Astronot' },
  { key: 'fox', label: 'Tilki' },
  { key: 'cat', label: 'Kedi' },
  { key: 'robot', label: 'Robot' },
];

export const PRESET_BANNERS: readonly PresetBannerOption[] = [
  { id: 'violet-solid', label: 'Mor', background: 'violet', pattern: 'solid' },
  { id: 'cyan-diagonal', label: 'Turkuaz', background: 'cyan', pattern: 'diagonal' },
  { id: 'pink-dots', label: 'Pembe', background: 'pink', pattern: 'dots' },
  { id: 'ocean-rings', label: 'Okyanus', background: 'ocean', pattern: 'rings' },
];

export const ProfileAvatarCatalog = {
  characters: ['astronaut', 'fox', 'cat', 'robot', 'owl', 'alien'] as const,
  backgrounds: ['violet', 'cyan', 'pink', 'sunset', 'ocean', 'graphite'] as const,
  patterns: ['solid', 'diagonal', 'dots', 'rings'] as const,
  badges: ['none', 'spark', 'star', 'bolt', 'crown', 'moon'] as const,

  defaultCharacter: 'astronaut' as AvatarCharacter,
  defaultBackground: 'violet' as AvatarBackground,
  defaultPattern: 'solid' as AvatarPattern,
  defaultBadge: 'none' as ProfileBadge,

  containsSelection({
    character,
    background,
    pattern,
    badge,
  }: {
    character: string;
    background: string;
    pattern: string;
    badge: string;
  }): boolean {
    return (
      (ProfileAvatarCatalog.characters as readonly string[]).includes(character) &&
      (ProfileAvatarCatalog.backgrounds as readonly string[]).includes(background) &&
      (ProfileAvatarCatalog.patterns as readonly string[]).includes(pattern) &&
      (ProfileAvatarCatalog.badges as readonly string[]).includes(badge)
    );
  },
};

export const ProfileUsernamePolicy = {
  reserved: new Set([
    'admin',
    'api',
    'enano',
    'help',
    'info',
    'moderator',
    'null',
    'root',
    'settings',
    'support',
    'undefined',
  ]),

  pattern: /^[a-z0-9][a-z0-9._]{1,22}[a-z0-9]$/,

  normalize(input: string | null | undefined): string | null {
    const username = (input ?? '').trim().replace(/^@/, '').toLowerCase();
    return username.length === 0 ? null : username;
  },

  isValid(username: string | null | undefined): boolean {
    return (
      typeof username === 'string' &&
      ProfileUsernamePolicy.pattern.test(username) &&
      !ProfileUsernamePolicy.reserved.has(username)
    );
  },
};

export function getUsernameCooldownRemainingMs(
  usernameChangedAt: Date | null | undefined,
  nowMs: number = Date.now(),
): number {
  if (!usernameChangedAt) return 0;
  const remaining = usernameChangedAt.getTime() + USERNAME_COOLDOWN_MS - nowMs;
  return remaining > 0 ? remaining : 0;
}

export function isUsernameCooldownActive(
  usernameChangedAt: Date | null | undefined,
  nowMs: number = Date.now(),
): boolean {
  return getUsernameCooldownRemainingMs(usernameChangedAt, nowMs) > 0;
}

export function formatUsernameCooldown(remainingMs: number): string {
  if (remainingMs <= 0) {
    return 'Kullanıcı adı değiştirilebilir. Sunucu doğrulaması uygulanır.';
  }
  const totalSeconds = Math.ceil(remainingMs / 1000);
  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;

  if (hours > 0) {
    return `${hours}s ${minutes}dk sonra tekrar değiştirilebilir`;
  }
  if (minutes > 0) {
    return `${minutes}dk ${seconds}sn sonra tekrar değiştirilebilir`;
  }
  return `${seconds}sn sonra tekrar değiştirilebilir`;
}

export interface ProfileDetailsInput {
  displayName: string;
  bio: string;
  avatarCharacter: string;
  avatarBackground: string;
  avatarPattern: string;
  profileBadge: string;
}

export interface ProfileDetailsPayload {
  displayName: string;
  bio: string;
  avatarCharacter: string;
  avatarBackground: string;
  avatarPattern: string;
  profileBadge: string;
}

export function buildProfileDetailsPayload(
  input: ProfileDetailsInput,
): ProfileDetailsPayload {
  const cleanName = input.displayName.trim();
  const cleanBio = input.bio.trim();

  if (cleanName.length === 0 || cleanName.length > 48) {
    throw new Error('Görünen ad 1-48 karakter arasında olmalıdır.');
  }
  if (cleanBio.length > 160) {
    throw new Error('Biyografi en fazla 160 karakter olabilir.');
  }
  if (
    !ProfileAvatarCatalog.containsSelection({
      character: input.avatarCharacter,
      background: input.avatarBackground,
      pattern: input.avatarPattern,
      badge: input.profileBadge,
    })
  ) {
    throw new Error('Avatar seçimi desteklenmiyor.');
  }

  return {
    displayName: cleanName,
    bio: cleanBio,
    avatarCharacter: input.avatarCharacter,
    avatarBackground: input.avatarBackground,
    avatarPattern: input.avatarPattern,
    profileBadge: input.profileBadge,
  };
}

export type UsernameChangeDecision =
  | { status: 'unchanged' }
  | { status: 'cannot_remove' }
  | { status: 'invalid' }
  | { status: 'locked'; remainingMs: number }
  | { status: 'change'; normalizedUsername: string; previousUsername: string | null };

export function evaluateUsernameChange({
  currentUsername,
  requestedUsername,
  usernameChangedAt,
  nowMs = Date.now(),
}: {
  currentUsername: string | null;
  requestedUsername: string | null | undefined;
  usernameChangedAt: Date | null | undefined;
  nowMs?: number;
}): UsernameChangeDecision {
  const normalizedCurrent = ProfileUsernamePolicy.normalize(currentUsername);
  const normalizedRequested = ProfileUsernamePolicy.normalize(requestedUsername);

  if (normalizedRequested === normalizedCurrent) {
    return { status: 'unchanged' };
  }
  if (normalizedCurrent !== null && normalizedRequested === null) {
    return { status: 'cannot_remove' };
  }
  if (normalizedRequested !== null && !ProfileUsernamePolicy.isValid(normalizedRequested)) {
    return { status: 'invalid' };
  }
  if (normalizedCurrent !== null) {
    const remainingMs = getUsernameCooldownRemainingMs(usernameChangedAt, nowMs);
    if (remainingMs > 0) {
      return { status: 'locked', remainingMs };
    }
  }
  return {
    status: 'change',
    normalizedUsername: normalizedRequested!,
    previousUsername: normalizedCurrent,
  };
}

export interface ProfileSavePlan {
  detailsPayload: ProfileDetailsPayload;
  usernameDecision: UsernameChangeDecision;
  shouldRunUsernameBatch: boolean;
}

export function planProfileSave({
  details,
  currentUsername,
  requestedUsername,
  usernameChangedAt,
  nowMs = Date.now(),
}: {
  details: ProfileDetailsInput;
  currentUsername: string | null;
  requestedUsername: string | null | undefined;
  usernameChangedAt: Date | null | undefined;
  nowMs?: number;
}): ProfileSavePlan {
  const detailsPayload = buildProfileDetailsPayload(details);
  const usernameDecision = evaluateUsernameChange({
    currentUsername,
    requestedUsername,
    usernameChangedAt,
    nowMs,
  });

  return {
    detailsPayload,
    usernameDecision,
    shouldRunUsernameBatch: usernameDecision.status === 'change',
  };
}
