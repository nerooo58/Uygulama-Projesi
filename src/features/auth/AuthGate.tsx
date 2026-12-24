import { useEffect, useMemo, useState } from 'react';
import type { User } from 'firebase/auth';
import { CloudOff, Loader2, RefreshCw } from 'lucide-react';

import { AuthAccess, authAccessFor } from '../../core/auth/authAccess';
import { AuthService } from '../../core/auth/authService';
import { PremiumBackground, PremiumGlassPanel } from '../../core/theme/PremiumUI';
import { APP_VERSION, initializeFirebaseServices } from '../../lib/firebase';
import { HomePage } from '../home/HomePage';
import { ProfileRepository } from '../profile/profileRepository';
import { EmailVerificationPage } from './EmailVerificationPage';
import { SignInPage } from './SignInPage';

function CenteredSpinner() {
  return (
    <PremiumBackground>
      <div className="flex min-h-screen items-center justify-center">
        <Loader2 className="h-8 w-8 animate-spin text-[#55E6E0]" />
      </div>
    </PremiumBackground>
  );
}

function CenteredError({
  message,
  onRetry,
}: {
  message: string;
  onRetry: () => void;
}) {
  return (
    <PremiumBackground>
      <div className="flex min-h-screen items-center justify-center p-6">
        <PremiumGlassPanel className="flex max-w-md flex-col items-center gap-4 p-6 text-center">
          <CloudOff className="h-12 w-12 text-[#FF4FCB]" />
          <p className="text-sm leading-relaxed text-[#E6E9F8]">{message}</p>
          <button
            type="button"
            onClick={onRetry}
            className="inline-flex min-h-[44px] cursor-pointer items-center gap-2 rounded-2xl bg-[#55E6E0] px-5 py-2.5 text-sm font-bold text-[#090B1B] transition-opacity hover:opacity-90 focus-visible:ring-2 focus-visible:ring-white focus-visible:outline-none"
          >
            <RefreshCw className="h-4 w-4" />
            Yeniden dene
          </button>
        </PremiumGlassPanel>
      </div>
    </PremiumBackground>
  );
}

export function AuthGate() {
  const [initAttempt, setInitAttempt] = useState(0);
  const [streamAttempt, setStreamAttempt] = useState(0);

  const bootstrap = useMemo(() => {
    try {
      const services = initializeFirebaseServices();
      return {
        ok: true as const,
        authService: new AuthService(services.auth),
        profileRepository: new ProfileRepository(services.db),
      };
    } catch {
      return { ok: false as const };
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initAttempt]);

  const [userState, setUserState] = useState<{
    loading: boolean;
    error: boolean;
    user: User | null;
  }>({ loading: true, error: false, user: null });

  useEffect(() => {
    if (!bootstrap.ok) return;
    setUserState({ loading: true, error: false, user: null });

    const unsubscribe = bootstrap.authService.subscribeUserChanges(
      (user) => {
        setUserState({ loading: false, error: false, user });
      },
      () => {
        setUserState({ loading: false, error: true, user: null });
      },
    );

    const handleVisibilityChange = () => {
      if (document.visibilityState === 'visible') {
        void bootstrap.authService.refreshCurrentUser().catch(() => {
          // Keep cached session gated; verification page offers manual retry.
        });
      }
    };
    document.addEventListener('visibilitychange', handleVisibilityChange);

    return () => {
      unsubscribe();
      document.removeEventListener('visibilitychange', handleVisibilityChange);
    };
  }, [bootstrap, streamAttempt]);

  if (!bootstrap.ok) {
    return (
      <CenteredError
        message="Firebase başlatılamadı. Bağlantınızı kontrol edip yeniden deneyin."
        onRetry={() => setInitAttempt((n) => n + 1)}
      />
    );
  }

  if (userState.loading) {
    return <CenteredSpinner />;
  }

  if (userState.error) {
    return (
      <CenteredError
        message="Oturum bilgisi doğrulanamadı. Güvenliğiniz için erişim kapalı."
        onRetry={() => setStreamAttempt((n) => n + 1)}
      />
    );
  }

  const user = userState.user;
  const access = authAccessFor({
    isSignedIn: user !== null,
    emailVerified: user?.emailVerified ?? false,
  });

  if (access === AuthAccess.signIn) {
    return <SignInPage auth={bootstrap.authService} />;
  }

  if (access === AuthAccess.verifyEmail) {
    return <EmailVerificationPage auth={bootstrap.authService} />;
  }

  return (
    <HomePage
      uid={user!.uid}
      email={user!.email ?? ''}
      version={APP_VERSION}
      repository={bootstrap.profileRepository}
      onSignOut={() => bootstrap.authService.signOut()}
    />
  );
}
