import { useState } from 'react';
import { Loader2, LogOut, Mail, MailCheck, RefreshCw, Send } from 'lucide-react';

import { authErrorMessage, isFirebaseAuthError } from '../../core/auth/authErrorMessage';
import { type AuthService } from '../../core/auth/authService';
import {
  PremiumBackground,
  PremiumBrandHeader,
  PremiumGlassPanel,
  PremiumGradientButton,
  StatusNotice,
} from '../../core/theme/PremiumUI';

export function EmailVerificationPage({ auth }: { auth: AuthService }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  const email = auth.currentUser?.email ?? 'e-posta adresiniz';

  async function run(operation: () => Promise<void>, successMessage: string) {
    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      await operation();
      setMessage(successMessage);
    } catch (err: unknown) {
      if (isFirebaseAuthError(err)) {
        setError(authErrorMessage(err.code));
      } else {
        setError('İşlem tamamlanamadı. Bağlantınızı kontrol edip yeniden deneyin.');
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <PremiumBackground>
      <div className="flex min-h-screen flex-col">
        <header className="flex h-16 shrink-0 items-center justify-center px-4">
          <span className="text-lg font-bold tracking-tight text-[#F4F5FF]">
            E-posta doğrulama
          </span>
        </header>

        <main className="flex flex-1 items-center justify-center px-5 pt-2 pb-10">
          <div className="premium-entrance w-full max-w-[560px]">
            <PremiumGlassPanel className="p-6 sm:p-7">
              <PremiumBrandHeader
                icon={<MailCheck className="h-9 w-9" />}
                eyebrow="SON BİR ADIM"
                title="E-posta adresinizi doğrulayın"
                subtitle="Hesabınızı etkinleştirmek üzeresiniz."
              />

              <div className="mt-6 flex items-start gap-3 rounded-2xl border border-white/10 bg-white/[0.045] p-4">
                <Mail className="mt-0.5 h-5 w-5 shrink-0 text-[#55E6E0]" />
                <p className="text-sm leading-relaxed text-[#B7BED7]">
                  <span className="font-semibold text-[#F4F5FF]">{email}</span> adresine
                  gönderilen doğrulama bağlantısını açın. Doğrulama tamamlanana kadar
                  uygulama özelliklerine erişim kapalıdır.
                </p>
              </div>

              {error && (
                <div className="mt-4">
                  <StatusNotice text={error} isError />
                </div>
              )}
              {message && (
                <div className="mt-4">
                  <StatusNotice text={message} />
                </div>
              )}

              <div className="mt-6 space-y-2.5">
                <PremiumGradientButton
                  disabled={busy}
                  onClick={() =>
                    run(() => auth.refreshCurrentUser(), 'Hesap durumu yenilendi.')
                  }
                >
                  <RefreshCw className="h-4 w-4 shrink-0" />
                  <span>Doğruladım, yeniden kontrol et</span>
                </PremiumGradientButton>

                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    run(
                      () => auth.sendVerificationEmail(),
                      'Doğrulama e-postası gönderildi. Gelen kutunuzu kontrol edin.',
                    )
                  }
                  className="flex min-h-[52px] w-full cursor-pointer items-center justify-center gap-2 rounded-2xl border border-white/24 px-4 py-3 text-sm font-semibold text-[#F4F5FF] transition-colors hover:bg-white/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:opacity-50"
                >
                  <Send className="h-4 w-4 shrink-0" />
                  <span>Doğrulama e-postasını yeniden gönder</span>
                </button>

                <div className="flex justify-center pt-1">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => run(() => auth.signOut(), 'Oturum kapatıldı.')}
                    className="inline-flex cursor-pointer items-center gap-2 rounded-xl px-4 py-2.5 text-sm font-semibold text-[#55E6E0] transition-colors hover:bg-[#55E6E0]/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:opacity-50"
                  >
                    <LogOut className="h-4 w-4" />
                    <span>Çıkış yap</span>
                  </button>
                </div>

                {busy && (
                  <div className="flex justify-center pt-2">
                    <Loader2 className="h-5 w-5 animate-spin text-[#55E6E0]" />
                  </div>
                )}
              </div>
            </PremiumGlassPanel>
          </div>
        </main>
      </div>
    </PremiumBackground>
  );
}
