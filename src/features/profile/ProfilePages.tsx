import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import {
  AlignLeft,
  ArrowLeft,
  AtSign,
  Check,
  CloudOff,
  IdCard,
  Loader2,
  Lock,
  LogOut,
  Pencil,
  RefreshCw,
  Settings,
  User,
} from 'lucide-react';

import {
  EnanoWordmark,
  PremiumBackground,
  PremiumGlassPanel,
  PremiumGradientButton,
  StatusNotice,
} from '../../core/theme/PremiumUI';
import { ProfileAvatar, ProfileBanner } from './ProfileAvatar';
import {
  PRESET_AVATARS,
  PRESET_BANNERS,
  type PrivateProfileSettings,
  ProfileAvatarCatalog,
  type ProfileRecord,
  ProfileUsernamePolicy,
  formatUsernameCooldown,
  getUsernameCooldownRemainingMs,
} from './profileModel';
import { type ProfileRepository } from './profileRepository';

function ProfileScaffold({
  title,
  onBack,
  trailing,
  children,
}: {
  title: string;
  onBack: () => void;
  trailing?: ReactNode;
  children: ReactNode;
}) {
  return (
    <PremiumBackground>
      <div className="flex min-h-screen flex-col">
        <header className="grid h-16 shrink-0 grid-cols-[1fr_auto_1fr] items-center gap-3 px-4 sm:px-6">
          <div className="flex items-center justify-start">
            <button
              type="button"
              onClick={onBack}
              aria-label="Geri dön"
              className="flex h-10 w-10 cursor-pointer items-center justify-center rounded-full border border-white/15 bg-white/[0.055] text-[#F4F5FF] transition-colors duration-150 hover:bg-white/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
            >
              <ArrowLeft className="h-5 w-5" />
            </button>
          </div>
          <h1 className="truncate text-center text-lg font-bold text-[#F4F5FF]">
            {title}
          </h1>
          <div className="flex items-center justify-end">
            {trailing ?? <div className="w-10 shrink-0" />}
          </div>
        </header>
        <main className="flex-1 overflow-y-auto px-4 pt-3 pb-10 sm:px-7">
          {children}
        </main>
      </div>
    </PremiumBackground>
  );
}

function LoadingState({ label }: { label: string }) {
  return (
    <div className="flex min-h-[55vh] flex-col items-center justify-center gap-3.5 text-[#B7BED7]">
      <Loader2 className="h-7 w-7 animate-spin text-[#55E6E0]" />
      <p className="text-sm">{label}</p>
    </div>
  );
}

function ErrorState({ message, onRetry }: { message: string; onRetry: () => void }) {
  return (
    <div className="flex min-h-[55vh] items-center justify-center">
      <PremiumGlassPanel className="flex max-w-md flex-col items-center gap-3 p-6 text-center">
        <CloudOff className="h-9 w-9 text-[#FF4FCB]" />
        <p className="text-sm text-[#E6E9F8]">{message}</p>
        <button
          type="button"
          onClick={onRetry}
          className="mt-1 inline-flex cursor-pointer items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold text-[#55E6E0] transition-colors hover:bg-[#55E6E0]/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
        >
          <RefreshCw className="h-4 w-4" />
          Yeniden dene
        </button>
      </PremiumGlassPanel>
    </div>
  );
}

export function ProfileViewPage({
  uid,
  repository,
  onBack,
  onOpenEdit,
  onOpenSettings,
}: {
  uid: string;
  repository: ProfileRepository;
  onBack: () => void;
  onOpenEdit: () => void;
  onOpenSettings: () => void;
}) {
  const [profile, setProfile] = useState<ProfileRecord | null | undefined>(undefined);
  const [error, setError] = useState(false);
  const [retryKey, setRetryKey] = useState(0);

  useEffect(() => {
    setProfile(undefined);
    setError(false);
    const unsubscribe = repository.watchProfile(
      uid,
      (record) => {
        setProfile(record);
        setError(false);
      },
      () => {
        setError(true);
      },
    );
    return unsubscribe;
  }, [uid, repository, retryKey]);

  return (
    <ProfileScaffold title="Profilim" onBack={onBack}>
      {error ? (
        <ErrorState
          message="Profil bilgileri alınamadı."
          onRetry={() => setRetryKey((k) => k + 1)}
        />
      ) : profile === undefined ? (
        <LoadingState label="Profil yükleniyor…" />
      ) : profile === null ? (
        <div className="flex min-h-[55vh] items-center justify-center">
          <PremiumGlassPanel className="flex max-w-md flex-col items-center gap-3 p-6 text-center">
            <User className="h-11 w-11 text-[#55E6E0]" />
            <h2 className="text-xl font-bold text-[#F4F5FF]">
              Profiliniz henüz oluşturulmadı
            </h2>
            <p className="text-sm text-[#B7BED7]">
              Görünen adınızı ekleyerek profilinizi oluşturun.
            </p>
            <button
              type="button"
              onClick={onOpenEdit}
              className="mt-2 inline-flex cursor-pointer items-center gap-2 rounded-2xl bg-[#55E6E0] px-5 py-2.5 text-sm font-bold text-[#090B1B] transition-opacity hover:opacity-90 focus-visible:ring-2 focus-visible:ring-white focus-visible:outline-none"
            >
              <Pencil className="h-4 w-4" />
              Profil oluştur
            </button>
          </PremiumGlassPanel>
        </div>
      ) : (
        <div className="mx-auto max-w-[720px] pt-2">
          <PremiumGlassPanel className="overflow-hidden p-0">
            <ProfileBanner
              background={profile.avatarBackground}
              pattern={profile.avatarPattern}
              className="h-28 w-full sm:h-36"
            />
            <div className="px-6 pb-6">
              <div className="-mt-12 flex items-end justify-between gap-4">
                <div
                  className="rounded-full border-[5px] border-[#171A35]"
                  style={{ boxShadow: '0 0 24px rgba(85, 230, 224, 0.18)' }}
                >
                  <ProfileAvatar
                    character={profile.avatarCharacter}
                    background={profile.avatarBackground}
                    pattern={profile.avatarPattern}
                    badge={profile.profileBadge}
                    size={96}
                    circular
                  />
                </div>
              </div>

              <h2 className="mt-4 text-2xl font-bold tracking-[-0.4px] text-[#F4F5FF]">
                {profile.displayName || 'Görünen ad ekleyin'}
              </h2>
              <p className="mt-1 text-sm font-semibold text-[#55E6E0]">
                {profile.username ? `@${profile.username}` : 'Kullanıcı adı eklenmedi'}
              </p>
              {profile.bio && (
                <p className="mt-3.5 text-[15px] leading-relaxed text-[#E6E9F8] whitespace-pre-wrap">
                  {profile.bio}
                </p>
              )}
              <div className="mt-5 flex flex-wrap gap-2.5">
                <button
                  type="button"
                  onClick={onOpenEdit}
                  className="inline-flex min-h-[44px] cursor-pointer items-center gap-2 rounded-2xl bg-[#55E6E0] px-5 py-2.5 text-sm font-bold text-[#090B1B] transition-opacity hover:opacity-90 focus-visible:ring-2 focus-visible:ring-white focus-visible:outline-none"
                >
                  <Pencil className="h-4 w-4" />
                  Profili Düzenle
                </button>
                <button
                  type="button"
                  onClick={onOpenSettings}
                  className="inline-flex min-h-[44px] cursor-pointer items-center gap-2 rounded-2xl border border-white/25 px-5 py-2.5 text-sm font-semibold text-[#F4F5FF] transition-colors hover:bg-white/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
                >
                  <Settings className="h-4 w-4" />
                  Hesap ve gizlilik
                </button>
              </div>
            </div>
          </PremiumGlassPanel>
        </div>
      )}
    </ProfileScaffold>
  );
}

export function ProfileEditPage({
  uid,
  repository,
  onBack,
  onSaved: _onSaved,
}: {
  uid: string;
  repository: ProfileRepository;
  onBack: () => void;
  onSaved?: () => void;
}) {
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);
  const [retryKey, setRetryKey] = useState(0);
  const [initialProfile, setInitialProfile] = useState<ProfileRecord | null>(null);

  const [displayName, setDisplayName] = useState('');
  const [username, setUsername] = useState('');
  const [bio, setBio] = useState('');
  const [avatarCharacter, setAvatarCharacter] = useState<string>(
    ProfileAvatarCatalog.defaultCharacter,
  );
  const [avatarBackground, setAvatarBackground] = useState<string>(
    ProfileAvatarCatalog.defaultBackground,
  );
  const [avatarPattern, setAvatarPattern] = useState<string>(
    ProfileAvatarCatalog.defaultPattern,
  );
  const [profileBadge, setProfileBadge] = useState<string>(
    ProfileAvatarCatalog.defaultBadge,
  );

  const [nowMs, setNowMs] = useState(() => Date.now());
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [successMessage, setSuccessMessage] = useState<string | null>(null);
  const [fieldErrors, setFieldErrors] = useState<{
    displayName?: string;
    username?: string;
    bio?: string;
  }>({});

  useEffect(() => {
    let active = true;
    setLoading(true);
    setLoadError(false);

    repository
      .getProfile(uid)
      .then((profile) => {
        if (!active) return;
        setInitialProfile(profile);
        setDisplayName(profile?.displayName ?? '');
        setUsername(profile?.username ?? '');
        setBio(profile?.bio ?? '');
        setAvatarCharacter(
          profile?.avatarCharacter ?? ProfileAvatarCatalog.defaultCharacter,
        );
        setAvatarBackground(
          profile?.avatarBackground ?? ProfileAvatarCatalog.defaultBackground,
        );
        setAvatarPattern(
          profile?.avatarPattern ?? ProfileAvatarCatalog.defaultPattern,
        );
        setProfileBadge(profile?.profileBadge ?? ProfileAvatarCatalog.defaultBadge);
        setNowMs(Date.now());
        setLoading(false);
      })
      .catch(() => {
        if (!active) return;
        setLoadError(true);
        setLoading(false);
      });

    return () => {
      active = false;
    };
  }, [uid, repository, retryKey]);

  const cooldownRemainingMs =
    initialProfile?.username && initialProfile.usernameChangedAt
      ? getUsernameCooldownRemainingMs(initialProfile.usernameChangedAt, nowMs)
      : 0;
  const isUsernameLocked = cooldownRemainingMs > 0;

  // Keep the remaining cooldown countdown updating live while locked.
  useEffect(() => {
    if (!isUsernameLocked) return;
    const intervalId = window.setInterval(() => {
      setNowMs(Date.now());
    }, 1000);
    return () => window.clearInterval(intervalId);
  }, [isUsernameLocked]);

  const normalizedDraftUsername = ProfileUsernamePolicy.normalize(username);
  const hasDetailsChange =
    displayName.trim() !== (initialProfile?.displayName ?? '').trim() ||
    bio.trim() !== (initialProfile?.bio ?? '').trim() ||
    avatarCharacter !==
      (initialProfile?.avatarCharacter ?? ProfileAvatarCatalog.defaultCharacter) ||
    avatarBackground !==
      (initialProfile?.avatarBackground ?? ProfileAvatarCatalog.defaultBackground) ||
    avatarPattern !==
      (initialProfile?.avatarPattern ?? ProfileAvatarCatalog.defaultPattern) ||
    profileBadge !== (initialProfile?.profileBadge ?? ProfileAvatarCatalog.defaultBadge);
  const hasUsernameChange =
    !isUsernameLocked &&
    (normalizedDraftUsername ?? '') !== (initialProfile?.username ?? '');
  const hasChanges = initialProfile === null || hasDetailsChange || hasUsernameChange;

  const previewDisplayName = displayName.trim() || 'Görünen Ad';
  const previewUsername = isUsernameLocked
    ? initialProfile?.username ?? ''
    : normalizedDraftUsername ?? '';
  const previewBio = bio.trim();

  async function handleSubmit(event: FormEvent) {
    event.preventDefault();
    if (saving || !hasChanges) return;

    const nextFieldErrors: typeof fieldErrors = {};
    const trimmedName = displayName.trim();
    if (trimmedName.length === 0) {
      nextFieldErrors.displayName = 'Görünen ad gerekli.';
    } else if (trimmedName.length > 48) {
      nextFieldErrors.displayName = 'En fazla 48 karakter kullanın.';
    }

    if (!isUsernameLocked) {
      if (normalizedDraftUsername === null && initialProfile?.username) {
        nextFieldErrors.username =
          'Mevcut kullanıcı adınızı silmeyin; yeni bir ad girin.';
      } else if (
        normalizedDraftUsername !== null &&
        !ProfileUsernamePolicy.isValid(normalizedDraftUsername)
      ) {
        nextFieldErrors.username =
          '3-24 karakter kullanın; a-z, 0-9, nokta ve alt çizgi geçerlidir. Ayrılmış adlar kullanılamaz.';
      }
    }

    if (bio.trim().length > 160) {
      nextFieldErrors.bio = 'En fazla 160 karakter kullanın.';
    }

    setFieldErrors(nextFieldErrors);
    setSuccessMessage(null);
    if (Object.keys(nextFieldErrors).length > 0) return;

    setSaving(true);
    setError(null);
    try {
      const effectiveUsername = isUsernameLocked
        ? initialProfile?.username ?? null
        : normalizedDraftUsername;

      const result = await repository.saveProfile({
        uid,
        displayName,
        bio,
        username: effectiveUsername,
        avatarCharacter,
        avatarBackground,
        avatarPattern,
        profileBadge,
      });

      setInitialProfile(result.savedProfile);
      setDisplayName(result.savedProfile.displayName);
      setBio(result.savedProfile.bio);
      setUsername(result.savedProfile.username ?? '');
      setAvatarCharacter(result.savedProfile.avatarCharacter);
      setAvatarBackground(result.savedProfile.avatarBackground);
      setAvatarPattern(result.savedProfile.avatarPattern);
      setProfileBadge(result.savedProfile.profileBadge);
      setNowMs(Date.now());

      if (result.usernameError) {
        setError(result.usernameError);
        setSuccessMessage('Görünen ad, biyografi ve görünüm değişiklikleri kaydedildi.');
      } else {
        setSuccessMessage('Değişiklikler başarıyla kaydedildi.');
      }
    } catch (err: unknown) {
      setError(
        err instanceof Error && err.message
          ? err.message
          : 'Profil kaydedilemedi. Bağlantınızı kontrol edip yeniden deneyin.',
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <ProfileScaffold
      title="Profili Düzenle"
      onBack={onBack}
      trailing={<EnanoWordmark className="text-[18px]" />}
    >
      {loading ? (
        <LoadingState label="Profil hazırlanıyor…" />
      ) : loadError ? (
        <ErrorState
          message="Profil bilgileri alınamadı."
          onRetry={() => setRetryKey((k) => k + 1)}
        />
      ) : (
        <form
          onSubmit={handleSubmit}
          className="mx-auto max-w-[720px] space-y-5 pt-1 pb-6"
          noValidate
        >
          {/* Canlı Kart Önizlemesi */}
          <section aria-labelledby="card-preview-heading">
            <p
              id="card-preview-heading"
              className="mb-2.5 text-[11px] font-bold tracking-[0.14em] text-[#B7BED7] uppercase"
            >
              KART ÖNİZLEMESİ
            </p>
            <PremiumGlassPanel className="overflow-hidden p-0">
              <ProfileBanner
                background={avatarBackground}
                pattern={avatarPattern}
                className="h-28 w-full sm:h-32"
              />
              <div className="px-5 pb-5">
                <div className="flex items-end gap-4">
                  <div className="-mt-10 shrink-0 rounded-full border-[4px] border-[#171A35]">
                    <ProfileAvatar
                      character={avatarCharacter}
                      background={avatarBackground}
                      pattern={avatarPattern}
                      badge={profileBadge}
                      size={76}
                      circular
                    />
                  </div>
                  <div className="min-w-0 flex-1 pt-2.5">
                    <p className="truncate text-lg font-bold text-[#F4F5FF]">
                      {previewDisplayName}
                    </p>
                    <p className="truncate text-sm font-semibold text-[#55E6E0]">
                      {previewUsername ? `@${previewUsername}` : 'Kullanıcı adı yok'}
                    </p>
                  </div>
                </div>
                {previewBio && (
                  <p className="mt-3.5 text-sm leading-relaxed text-[#E6E9F8] whitespace-pre-wrap">
                    {previewBio}
                  </p>
                )}
              </div>
            </PremiumGlassPanel>
          </section>

          {/* Hazır Avatar Seçimi (4 seçenek) */}
          <PremiumGlassPanel className="space-y-5 p-5 sm:p-6">
            <section aria-labelledby="preset-avatar-heading">
              <p
                id="preset-avatar-heading"
                className="mb-3 text-sm font-semibold text-[#F4F5FF]"
              >
                Hazır Avatar Seçimi
              </p>
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                {PRESET_AVATARS.map((preset) => {
                  const selected = avatarCharacter === preset.key;
                  return (
                    <button
                      key={preset.key}
                      type="button"
                      aria-pressed={selected}
                      onClick={() => {
                        setAvatarCharacter(preset.key);
                        setSuccessMessage(null);
                      }}
                      className={`relative flex cursor-pointer flex-col items-center gap-2 rounded-2xl border p-3 transition-colors duration-150 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none ${
                        selected
                          ? 'border-[#55E6E0] bg-[#55E6E0]/14 text-[#F4F5FF]'
                          : 'border-white/13 bg-white/[0.03] text-[#B7BED7] hover:bg-white/[0.08] hover:text-[#F4F5FF]'
                      }`}
                    >
                      {selected && (
                        <span
                          aria-hidden="true"
                          className="absolute top-2 right-2 flex h-5 w-5 items-center justify-center rounded-full bg-[#55E6E0] text-[#090B1B]"
                        >
                          <Check className="h-3 w-3 stroke-[3]" />
                        </span>
                      )}
                      <ProfileAvatar
                        character={preset.key}
                        background={avatarBackground}
                        pattern={avatarPattern}
                        badge="none"
                        size={52}
                        circular
                      />
                      <span className="text-xs font-semibold">{preset.label}</span>
                    </button>
                  );
                })}
              </div>
            </section>

            {/* Hazır Banner Seçimi (4 seçenek) */}
            <section
              aria-labelledby="preset-banner-heading"
              className="border-t border-white/10 pt-5"
            >
              <p
                id="preset-banner-heading"
                className="mb-3 text-sm font-semibold text-[#F4F5FF]"
              >
                Hazır Banner Seçimi
              </p>
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                {PRESET_BANNERS.map((banner) => {
                  const selected =
                    avatarBackground === banner.background &&
                    avatarPattern === banner.pattern;
                  return (
                    <button
                      key={banner.id}
                      type="button"
                      aria-pressed={selected}
                      onClick={() => {
                        setAvatarBackground(banner.background);
                        setAvatarPattern(banner.pattern);
                        setSuccessMessage(null);
                      }}
                      className={`group relative overflow-hidden rounded-2xl border text-left transition-colors duration-150 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none cursor-pointer ${
                        selected
                          ? 'border-[#55E6E0] bg-[#55E6E0]/14'
                          : 'border-white/13 bg-white/[0.03] hover:border-white/25'
                      }`}
                    >
                      <ProfileBanner
                        background={banner.background}
                        pattern={banner.pattern}
                        className="h-14 w-full"
                      />
                      <div className="flex items-center justify-between px-2.5 py-2">
                        <span
                          className={`text-xs font-semibold ${
                            selected ? 'text-[#F4F5FF]' : 'text-[#B7BED7]'
                          }`}
                        >
                          {banner.label}
                        </span>
                        {selected && (
                          <Check className="h-3.5 w-3.5 shrink-0 stroke-[3] text-[#55E6E0]" />
                        )}
                      </div>
                    </button>
                  );
                })}
              </div>
            </section>

            {/* Form Alanları */}
            <div className="space-y-4 border-t border-white/10 pt-5">
              {/* Görünen Ad */}
              <div>
                <label
                  htmlFor="profile-display-name"
                  className="mb-1.5 block text-xs font-medium text-[#B7BED7]"
                >
                  Görünen Ad
                </label>
                <div className="relative">
                  <IdCard className="pointer-events-none absolute top-1/2 left-4 h-4 w-4 -translate-y-1/2 text-[#B7BED7]" />
                  <input
                    id="profile-display-name"
                    type="text"
                    maxLength={48}
                    value={displayName}
                    onChange={(e) => {
                      setDisplayName(e.target.value);
                      setSuccessMessage(null);
                    }}
                    placeholder="Görünen ad"
                    className={`w-full rounded-2xl border bg-white/[0.055] py-3.5 pr-4 pl-11 text-sm text-[#F4F5FF] placeholder:text-[#B7BED7]/70 focus:outline-none ${
                      fieldErrors.displayName
                        ? 'border-[#FF718A] focus:border-[#FF718A]'
                        : 'border-white/15 focus:border-[#55E6E0]'
                    }`}
                  />
                </div>
                <div className="mt-1.5 flex items-start justify-between gap-2">
                  <p className="text-xs text-[#FFA3B2]">
                    {fieldErrors.displayName ?? ''}
                  </p>
                  <span className="shrink-0 text-xs text-[#B7BED7] tabular-nums">
                    {displayName.length}/48
                  </span>
                </div>
              </div>

              {/* Kullanıcı Adı */}
              <div>
                <label
                  htmlFor="profile-username"
                  className="mb-1.5 flex items-center gap-1.5 text-xs font-medium text-[#B7BED7]"
                >
                  <span>Kullanıcı Adı</span>
                  {isUsernameLocked && (
                    <Lock className="h-3.5 w-3.5 text-[#55E6E0]" aria-hidden="true" />
                  )}
                </label>
                <div className="relative">
                  <AtSign className="pointer-events-none absolute top-1/2 left-4 h-4 w-4 -translate-y-1/2 text-[#B7BED7]" />
                  <input
                    id="profile-username"
                    type="text"
                    maxLength={24}
                    readOnly={isUsernameLocked}
                    aria-readonly={isUsernameLocked}
                    value={isUsernameLocked ? initialProfile?.username ?? '' : username}
                    onChange={(e) => {
                      if (isUsernameLocked) return;
                      setUsername(e.target.value);
                      setSuccessMessage(null);
                    }}
                    placeholder="kullanici_adi"
                    className={`w-full rounded-2xl border py-3.5 pr-10 pl-11 text-sm focus:outline-none ${
                      isUsernameLocked
                        ? 'cursor-not-allowed border-white/10 bg-white/[0.03] text-[#B7BED7]'
                        : fieldErrors.username
                          ? 'border-[#FF718A] bg-white/[0.055] text-[#F4F5FF] placeholder:text-[#B7BED7]/70 focus:border-[#FF718A]'
                          : 'border-white/15 bg-white/[0.055] text-[#F4F5FF] placeholder:text-[#B7BED7]/70 focus:border-[#55E6E0]'
                    }`}
                  />
                  {isUsernameLocked && (
                    <Lock
                      aria-hidden="true"
                      className="pointer-events-none absolute top-1/2 right-4 h-4 w-4 -translate-y-1/2 text-[#B7BED7]"
                    />
                  )}
                </div>
                <div className="mt-1.5 flex items-start justify-between gap-2">
                  <div className="text-xs">
                    {isUsernameLocked ? (
                      <p className="font-medium text-[#55E6E0] tabular-nums">
                        {formatUsernameCooldown(cooldownRemainingMs)}
                      </p>
                    ) : fieldErrors.username ? (
                      <p className="text-[#FFA3B2]">{fieldErrors.username}</p>
                    ) : (
                      <p className="text-[#B7BED7]">
                        3-24 karakter; a-z, 0-9, nokta ve alt çizgi.
                      </p>
                    )}
                  </div>
                  <span className="shrink-0 text-xs text-[#B7BED7] tabular-nums">
                    {(isUsernameLocked ? initialProfile?.username ?? '' : username).length}/24
                  </span>
                </div>
              </div>

              {/* Biyografi */}
              <div>
                <label
                  htmlFor="profile-bio"
                  className="mb-1.5 block text-xs font-medium text-[#B7BED7]"
                >
                  Biyografi
                </label>
                <div className="relative">
                  <AlignLeft className="pointer-events-none absolute top-4 left-4 h-4 w-4 text-[#B7BED7]" />
                  <textarea
                    id="profile-bio"
                    rows={3}
                    maxLength={160}
                    value={bio}
                    onChange={(e) => {
                      setBio(e.target.value);
                      setSuccessMessage(null);
                    }}
                    placeholder="Kendinizden kısaca bahsedin"
                    className={`w-full resize-y rounded-2xl border bg-white/[0.055] py-3.5 pr-4 pl-11 text-sm text-[#F4F5FF] placeholder:text-[#B7BED7]/70 focus:outline-none ${
                      fieldErrors.bio
                        ? 'border-[#FF718A] focus:border-[#FF718A]'
                        : 'border-white/15 focus:border-[#55E6E0]'
                    }`}
                  />
                </div>
                <div className="mt-1.5 flex items-start justify-between gap-2">
                  <p className="text-xs text-[#FFA3B2]">{fieldErrors.bio ?? ''}</p>
                  <span className="shrink-0 text-xs text-[#B7BED7] tabular-nums">
                    {bio.length}/160
                  </span>
                </div>
              </div>
            </div>

            {error && <StatusNotice text={error} isError />}
            {successMessage && <StatusNotice text={successMessage} />}

            <PremiumGradientButton
              type="submit"
              disabled={!hasChanges}
              loading={saving}
            >
              Değişiklikleri Kaydet
            </PremiumGradientButton>
          </PremiumGlassPanel>
        </form>
      )}
    </ProfileScaffold>
  );
}

function SettingsRow({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col gap-0.5 py-1.5 sm:flex-row sm:items-start">
      <span className="w-28 shrink-0 text-xs font-medium text-[#B7BED7]">{label}</span>
      <span className="break-all text-sm text-[#E6E9F8]">
        {value || 'Oturum açık'}
      </span>
    </div>
  );
}

export function ProfileSettingsPage({
  uid,
  email,
  repository,
  onSignOut,
  onBack,
}: {
  uid: string;
  email: string;
  repository: ProfileRepository;
  onSignOut: () => Promise<void>;
  onBack: () => void;
}) {
  const [settings, setSettings] = useState<PrivateProfileSettings | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);
  const [retryKey, setRetryKey] = useState(0);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    setLoading(true);
    setLoadError(false);

    repository
      .getOrCreatePrivateSettings(uid, email)
      .then((result) => {
        if (!active) return;
        setSettings(result);
        setLoading(false);
      })
      .catch(() => {
        if (!active) return;
        setLoadError(true);
        setLoading(false);
      });

    return () => {
      active = false;
    };
  }, [uid, email, repository, retryKey]);

  async function toggleVisibility(nextPublic: boolean) {
    if (saving || !settings) return;
    setSaving(true);
    setError(null);
    try {
      await repository.setProfileVisibility(uid, email, nextPublic);
      setSettings({ ...settings, isPublic: nextPublic });
    } catch (err: unknown) {
      setError(
        err instanceof Error && err.message
          ? err.message
          : 'Ayar kaydedilemedi. Bağlantınızı kontrol edin.',
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <ProfileScaffold title="Hesap ve gizlilik" onBack={onBack}>
      {loading ? (
        <LoadingState label="Ayarlar yükleniyor…" />
      ) : loadError || !settings ? (
        <ErrorState
          message="Hesap ayarları alınamadı."
          onRetry={() => setRetryKey((k) => k + 1)}
        />
      ) : (
        <div className="mx-auto max-w-[720px] space-y-4 pt-2">
          <PremiumGlassPanel className="p-5 sm:p-6">
            <h2 className="text-xl font-bold text-[#F4F5FF]">Hesap</h2>
            <div className="mt-3.5 divide-y divide-white/5">
              <SettingsRow label="Firebase UID" value={uid} />
              <SettingsRow label="E-posta" value={settings.email} />
              <SettingsRow label="Doğrulama" value="E-posta doğrulandı" />
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={onSignOut}
              className="mt-4 inline-flex min-h-[48px] cursor-pointer items-center gap-2 rounded-2xl border border-white/25 px-5 py-2.5 text-sm font-semibold text-[#F4F5FF] transition-colors hover:bg-white/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:opacity-50"
            >
              <LogOut className="h-4 w-4" />
              Çıkış yap
            </button>
          </PremiumGlassPanel>

          <PremiumGlassPanel className="p-5 sm:p-6">
            <h2 className="text-xl font-bold text-[#F4F5FF]">Gizlilik</h2>
            <div className="mt-3 flex items-start justify-between gap-4">
              <div>
                <p className="text-sm font-semibold text-[#F4F5FF]">
                  {settings.isPublic ? 'Herkese açık profil' : 'Gizli profil'}
                </p>
                <p className="mt-1 text-xs leading-relaxed text-[#B7BED7]">
                  {settings.isPublic
                    ? 'Doğrulanmış kullanıcılar profilinizi ve avatarınızı görebilir.'
                    : 'Profilinizi ve avatarınızı yalnızca siz görebilirsiniz.'}
                </p>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={settings.isPublic}
                aria-label="Profil görünürlüğü"
                disabled={saving}
                onClick={() => toggleVisibility(!settings.isPublic)}
                className={`relative mt-0.5 inline-flex h-7 w-12 shrink-0 cursor-pointer items-center rounded-full border transition-colors duration-150 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:opacity-50 ${
                  settings.isPublic
                    ? 'border-[#55E6E0] bg-[#55E6E0]'
                    : 'border-white/25 bg-white/10'
                }`}
              >
                <span
                  className={`inline-block h-5 w-5 transform rounded-full bg-[#090B1B] transition-transform duration-150 ${
                    settings.isPublic ? 'translate-x-6' : 'translate-x-1'
                  }`}
                />
              </button>
            </div>
            {saving && (
              <div className="mt-3 h-1 w-full overflow-hidden rounded-full bg-white/10">
                <div className="h-full w-1/2 animate-pulse rounded-full bg-[#55E6E0]" />
              </div>
            )}
            {error && (
              <div className="mt-3">
                <StatusNotice text={error} isError />
              </div>
            )}
            <p className="mt-4 text-xs text-[#B7BED7]">
              E-posta ve özel hesap bilgileri herkese açık profil belgesinde tutulmaz.
            </p>
          </PremiumGlassPanel>
        </div>
      )}
    </ProfileScaffold>
  );
}
