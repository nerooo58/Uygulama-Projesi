import { useEffect, useState } from 'react';
import {
  ChevronRight,
  LogOut,
  Menu,
  MessageCircle,
  Pencil,
  Plus,
  Settings,
  UserPlus,
  Users,
  X,
} from 'lucide-react';

import {
  EnanoWordmark,
  PremiumBackground,
  PremiumGlassPanel,
} from '../../core/theme/PremiumUI';
import { ProfileAvatar } from '../profile/ProfileAvatar';
import { ProfileAvatarCatalog, type ProfileRecord } from '../profile/profileModel';
import {
  ProfileEditPage,
  ProfileSettingsPage,
  ProfileViewPage,
} from '../profile/ProfilePages';
import { type ProfileRepository } from '../profile/profileRepository';

type ActiveRoute = 'home' | 'profile' | 'editProfile' | 'settings';

function PanelHeading({ children }: { children: string }) {
  return (
    <p className="text-[10px] font-bold tracking-[0.125em] text-[#B7BED7] uppercase">
      {children}
    </p>
  );
}

function RoundIconButton({
  title,
  onClick,
  disabled = false,
  size = 42,
  children,
}: {
  title: string;
  onClick?: () => void;
  disabled?: boolean;
  size?: number;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      title={title}
      aria-label={title}
      disabled={disabled || !onClick}
      onClick={onClick}
      style={{ width: size, height: size }}
      className="flex shrink-0 cursor-pointer items-center justify-center rounded-full border border-white/13 bg-white/[0.055] text-[#55E6E0] transition-colors duration-150 hover:bg-white/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:cursor-default disabled:text-[#55E6E0]/75 disabled:hover:bg-white/[0.055]"
    >
      {children}
    </button>
  );
}

function NavigationPanel({
  version,
  profile,
  profileError,
  profileLoading,
  onSignOut,
  onOpenProfile,
  onOpenEditProfile,
  onCloseDrawer,
}: {
  version: string;
  profile: ProfileRecord | null;
  profileError: boolean;
  profileLoading: boolean;
  onSignOut: () => Promise<void>;
  onOpenProfile: () => void;
  onOpenEditProfile: () => void;
  onCloseDrawer?: () => void;
}) {
  const displayName = profile?.displayName.trim() ?? '';
  const subtitle = profileError
    ? ''
    : profileLoading && !profile
      ? 'Yükleniyor…'
      : profile?.username
        ? `@${profile.username}`
        : profile === null
          ? 'Profili oluştur'
          : 'Kullanıcı adı ekle';

  return (
    <PremiumGlassPanel className="flex h-full flex-col px-4 pt-5 pb-4">
      <div className="flex items-center justify-between">
        <PanelHeading>GEZİNTİ</PanelHeading>
        {onCloseDrawer && (
          <button
            type="button"
            onClick={onCloseDrawer}
            aria-label="Menüyü kapat"
            className="flex h-8 w-8 cursor-pointer items-center justify-center rounded-full text-[#B7BED7] hover:bg-white/10 hover:text-[#F4F5FF] md:hidden"
          >
            <X className="h-4 w-4" />
          </button>
        )}
      </div>

      <button
        type="button"
        disabled
        className="mt-3 flex w-full items-center gap-2.5 rounded-[15px] bg-[#55E6E0]/12 px-3.5 py-3 text-left text-sm font-semibold text-[#55E6E0]"
      >
        <MessageCircle className="h-[19px] w-[19px] shrink-0" />
        <span>Sohbetler</span>
      </button>

      <div className="mt-6">
        <PanelHeading>SUNUCULAR VE GRUPLAR</PanelHeading>
      </div>

      <div className="flex-1" />

      <div className="grid grid-cols-2 gap-2">
        <button
          type="button"
          disabled
          className="flex min-h-[68px] flex-col items-center justify-center gap-1.5 rounded-[14px] border border-white/14 px-1 py-2 text-center text-[10px] leading-tight font-medium text-[#B7BED7]"
        >
          <UserPlus className="h-[19px] w-[19px] text-[#55E6E0]" />
          <span>Arkadaş ekle</span>
        </button>
        <button
          type="button"
          disabled
          className="flex min-h-[68px] flex-col items-center justify-center gap-1.5 rounded-[14px] border border-white/14 px-1 py-2 text-center text-[10px] leading-tight font-medium text-[#B7BED7]"
        >
          <Plus className="h-[19px] w-[19px] text-[#55E6E0]" />
          <span>Sunucu oluştur</span>
        </button>
      </div>

      <hr className="my-4 border-white/12" />

      <PanelHeading>PROFİL</PanelHeading>

      <button
        type="button"
        onClick={onOpenProfile}
        className="mt-2.5 flex w-full cursor-pointer items-center gap-2.5 rounded-2xl py-1 text-left transition-colors hover:bg-white/[0.04] focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
      >
        <ProfileAvatar
          character={profile?.avatarCharacter ?? ProfileAvatarCatalog.defaultCharacter}
          background={profile?.avatarBackground ?? ProfileAvatarCatalog.defaultBackground}
          pattern={profile?.avatarPattern ?? ProfileAvatarCatalog.defaultPattern}
          badge={profile?.profileBadge ?? ProfileAvatarCatalog.defaultBadge}
          size={42}
        />
        <div className="min-w-0 flex-1">
          {profileError ? (
            <p className="truncate text-xs text-[#B7BED7]">Profil yüklenemedi</p>
          ) : (
            <>
              <p className="truncate text-xs font-semibold text-[#F4F5FF]">
                {displayName || 'Profilini oluştur'}
              </p>
              <p className="mt-0.5 truncate text-[10px] text-[#B7BED7]">{subtitle}</p>
            </>
          )}
        </div>
        <ChevronRight className="h-[18px] w-[18px] shrink-0 text-[#B7BED7]" />
      </button>

      <div className="mt-2 flex items-center justify-between gap-2">
        <button
          type="button"
          onClick={onOpenEditProfile}
          className="inline-flex flex-1 cursor-pointer items-center gap-1.5 rounded-xl px-2 py-2 text-left text-xs font-semibold text-[#B7BED7] transition-colors hover:bg-white/[0.06] hover:text-[#F4F5FF] focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
        >
          <Pencil className="h-4 w-4 shrink-0" />
          <span className="truncate">Profili düzenle</span>
        </button>
        <button
          type="button"
          title="Çıkış yap"
          aria-label="Çıkış yap"
          onClick={onSignOut}
          className="flex h-9 w-9 shrink-0 cursor-pointer items-center justify-center rounded-xl text-[#FF4FCB] transition-colors hover:bg-[#FF4FCB]/12 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
        >
          <LogOut className="h-4 w-4" />
        </button>
      </div>

      <p className="mt-1 px-2 text-[10px] text-[#B7BED7] tabular-nums">
        Sürüm {version}
      </p>
    </PremiumGlassPanel>
  );
}

export function HomePage({
  uid,
  email,
  version,
  repository,
  onSignOut,
}: {
  uid: string;
  email: string;
  version: string;
  repository: ProfileRepository;
  onSignOut: () => Promise<void>;
}) {
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [routeStack, setRouteStack] = useState<ActiveRoute[]>(['home']);
  const [profile, setProfile] = useState<ProfileRecord | null>(null);
  const [profileLoading, setProfileLoading] = useState(true);
  const [profileError, setProfileError] = useState(false);

  useEffect(() => {
    setProfileLoading(true);
    setProfileError(false);
    const unsubscribe = repository.watchProfile(
      uid,
      (record) => {
        setProfile(record);
        setProfileLoading(false);
        setProfileError(false);
      },
      () => {
        setProfileError(true);
        setProfileLoading(false);
      },
    );
    return unsubscribe;
  }, [uid, repository]);

  const currentRoute = routeStack[routeStack.length - 1];

  function pushRoute(route: ActiveRoute) {
    setDrawerOpen(false);
    setRouteStack((prev) => [...prev, route]);
  }

  function popRoute() {
    setRouteStack((prev) => (prev.length > 1 ? prev.slice(0, -1) : ['home']));
  }

  async function handleSignOut() {
    await onSignOut();
    setRouteStack(['home']);
  }

  if (currentRoute === 'profile') {
    return (
      <ProfileViewPage
        uid={uid}
        repository={repository}
        onBack={popRoute}
        onOpenEdit={() => pushRoute('editProfile')}
        onOpenSettings={() => pushRoute('settings')}
      />
    );
  }

  if (currentRoute === 'editProfile') {
    return (
      <ProfileEditPage
        uid={uid}
        repository={repository}
        onBack={popRoute}
        onSaved={popRoute}
      />
    );
  }

  if (currentRoute === 'settings') {
    return (
      <ProfileSettingsPage
        uid={uid}
        email={email}
        repository={repository}
        onSignOut={handleSignOut}
        onBack={popRoute}
      />
    );
  }

  return (
    <PremiumBackground>
      <div className="relative flex min-h-screen w-full">
        {/* Desktop / Tablet Persistent Navigation Sidebar */}
        <aside className="hidden w-[272px] shrink-0 p-3 pr-0 md:block">
          <div className="sticky top-3 h-[calc(100vh-24px)]">
            <NavigationPanel
              version={version}
              profile={profile}
              profileError={profileError}
              profileLoading={profileLoading}
              onSignOut={handleSignOut}
              onOpenProfile={() => pushRoute('profile')}
              onOpenEditProfile={() => pushRoute('editProfile')}
            />
          </div>
        </aside>

        {/* Mobile Drawer */}
        {drawerOpen && (
          <div className="fixed inset-0 z-50 flex md:hidden">
            <div
              aria-hidden="true"
              onClick={() => setDrawerOpen(false)}
              className="fixed inset-0 bg-black/62"
            />
            <div className="relative z-10 h-full w-[304px] max-w-[85vw] p-3">
              <NavigationPanel
                version={version}
                profile={profile}
                profileError={profileError}
                profileLoading={profileLoading}
                onSignOut={handleSignOut}
                onOpenProfile={() => pushRoute('profile')}
                onOpenEditProfile={() => pushRoute('editProfile')}
                onCloseDrawer={() => setDrawerOpen(false)}
              />
            </div>
          </div>
        )}

        {/* Main Workspace */}
        <main className="relative flex min-h-screen flex-1 flex-col">
          <div className="p-3">
            <div className="premium-entrance">
              <PremiumGlassPanel className="flex items-center justify-between gap-2 px-2 py-1.5">
                <div className="flex items-center gap-1.5">
                  <div className="md:hidden">
                    <RoundIconButton
                      title="Menüyü aç"
                      onClick={() => setDrawerOpen(true)}
                    >
                      <Menu className="h-[19px] w-[19px]" />
                    </RoundIconButton>
                  </div>
                  <EnanoWordmark className="px-1.5" />
                </div>

                <div className="flex items-center gap-1">
                  <RoundIconButton title="Arkadaş ekle" disabled>
                    <UserPlus className="h-[19px] w-[19px]" />
                  </RoundIconButton>
                  <RoundIconButton title="Grup oluştur" disabled>
                    <Users className="h-[19px] w-[19px]" />
                  </RoundIconButton>
                </div>
              </PremiumGlassPanel>
            </div>
          </div>

          <div className="flex-1" />

          <div className="fixed right-4 bottom-4 z-20">
            <RoundIconButton
              title="Ayarlar"
              size={44}
              onClick={() => pushRoute('settings')}
            >
              <Settings className="h-[19px] w-[19px]" />
            </RoundIconButton>
          </div>
        </main>
      </div>
    </PremiumBackground>
  );
}
