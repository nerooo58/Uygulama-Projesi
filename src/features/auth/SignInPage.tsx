import { useState, type FormEvent } from 'react';
import {
  ArrowRight,
  AtSign,
  Eye,
  EyeOff,
  KeyRound,
  LockKeyhole,
  LogIn,
  RotateCcw,
  ShieldCheck,
  UserPlus,
} from 'lucide-react';

import { authErrorMessage, isFirebaseAuthError } from '../../core/auth/authErrorMessage';
import { type AuthService } from '../../core/auth/authService';
import {
  PremiumBackground,
  PremiumBrandHeader,
  PremiumGlassPanel,
  PremiumGradientButton,
  StatusNotice,
} from '../../core/theme/PremiumUI';

export function SignInPage({ auth }: { auth: AuthService }) {
  const [registering, setRegistering] = useState(false);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [obscurePassword, setObscurePassword] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [fieldErrors, setFieldErrors] = useState<{
    email?: string;
    password?: string;
    confirmPassword?: string;
  }>({});

  function validateEmail(value: string): string | undefined {
    const trimmed = value.trim();
    if (!trimmed || !trimmed.includes('@') || trimmed.endsWith('@')) {
      return 'Geçerli bir e-posta adresi girin.';
    }
    return undefined;
  }

  function validatePassword(value: string): string | undefined {
    if (!value) return 'Parolanızı girin.';
    if (registering && value.length < 8) {
      return 'Parola en az 8 karakter olmalıdır.';
    }
    return undefined;
  }

  function changeMode(nextRegistering: boolean) {
    if (busy) return;
    setRegistering(nextRegistering);
    setError(null);
    setMessage(null);
    setFieldErrors({});
  }

  async function handleSubmit(event: FormEvent) {
    event.preventDefault();
    if (busy) return;

    const nextErrors: typeof fieldErrors = {};
    const emailErr = validateEmail(email);
    const passErr = validatePassword(password);
    if (emailErr) nextErrors.email = emailErr;
    if (passErr) nextErrors.password = passErr;
    if (registering && confirmPassword !== password) {
      nextErrors.confirmPassword = 'Parolalar eşleşmiyor.';
    }

    setFieldErrors(nextErrors);
    if (Object.keys(nextErrors).length > 0) return;

    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      if (registering) {
        await auth.createAccount(email, password);
        setMessage('Hesabınız oluşturuldu. E-posta adresinizi doğrulayın.');
      } else {
        await auth.signIn(email, password);
      }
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

  async function handlePasswordReset() {
    if (busy) return;
    const emailErr = validateEmail(email);
    if (emailErr) {
      setError(emailErr);
      setMessage(null);
      return;
    }

    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      await auth.sendPasswordResetEmail(email);
      setMessage('Adres kayıtlıysa parola sıfırlama e-postası gönderildi.');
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
            Uygulama Projesi
          </span>
        </header>

        <main className="flex flex-1 items-center justify-center px-5 pt-2 pb-10">
          <div className="premium-entrance w-full max-w-[520px]">
            <PremiumGlassPanel className="p-6 sm:p-7">
              <form onSubmit={handleSubmit} noValidate>
                <PremiumBrandHeader
                  icon={<LockKeyhole className="h-9 w-9" />}
                  eyebrow="GÜVENLİ ERİŞİM"
                  title={registering ? 'Hesap oluşturun' : 'Giriş yapın'}
                  subtitle="Kişisel alanınıza güvenle devam edin."
                />

                <div
                  role="tablist"
                  aria-label="Oturum modu"
                  className="mt-6 grid grid-cols-2 rounded-2xl border border-white/15 bg-white/[0.04] p-1"
                >
                  <button
                    type="button"
                    role="tab"
                    aria-selected={!registering}
                    disabled={busy}
                    onClick={() => changeMode(false)}
                    className={`flex min-h-[42px] cursor-pointer items-center justify-center gap-2 rounded-xl text-sm font-semibold transition-colors duration-150 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none ${
                      !registering
                        ? 'bg-[#55E6E0]/20 text-[#55E6E0]'
                        : 'text-[#B7BED7] hover:text-[#F4F5FF]'
                    }`}
                  >
                    <LogIn className="h-4 w-4" />
                    <span>Giriş</span>
                  </button>
                  <button
                    type="button"
                    role="tab"
                    aria-selected={registering}
                    disabled={busy}
                    onClick={() => changeMode(true)}
                    className={`flex min-h-[42px] cursor-pointer items-center justify-center gap-2 rounded-xl text-sm font-semibold transition-colors duration-150 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none ${
                      registering
                        ? 'bg-[#55E6E0]/20 text-[#55E6E0]'
                        : 'text-[#B7BED7] hover:text-[#F4F5FF]'
                    }`}
                  >
                    <UserPlus className="h-4 w-4" />
                    <span>Kayıt</span>
                  </button>
                </div>

                <div className="mt-5 space-y-3.5">
                  <div>
                    <label htmlFor="auth-email" className="sr-only">
                      E-posta
                    </label>
                    <div className="relative">
                      <AtSign className="pointer-events-none absolute top-1/2 left-4 h-4 w-4 -translate-y-1/2 text-[#B7BED7]" />
                      <input
                        id="auth-email"
                        type="email"
                        autoComplete="email"
                        value={email}
                        onChange={(e) => setEmail(e.target.value)}
                        placeholder="E-posta"
                        className={`w-full rounded-2xl border bg-white/[0.055] py-4 pr-4 pl-11 text-sm text-[#F4F5FF] placeholder:text-[#B7BED7] focus:outline-none ${
                          fieldErrors.email
                            ? 'border-[#FF718A] focus:border-[#FF718A]'
                            : 'border-white/15 focus:border-[#55E6E0]'
                        }`}
                      />
                    </div>
                    {fieldErrors.email && (
                      <p className="mt-1.5 text-xs text-[#FFA3B2]">{fieldErrors.email}</p>
                    )}
                  </div>

                  <div>
                    <label htmlFor="auth-password" className="sr-only">
                      Parola
                    </label>
                    <div className="relative">
                      <KeyRound className="pointer-events-none absolute top-1/2 left-4 h-4 w-4 -translate-y-1/2 text-[#B7BED7]" />
                      <input
                        id="auth-password"
                        type={obscurePassword ? 'password' : 'text'}
                        autoComplete={registering ? 'new-password' : 'current-password'}
                        value={password}
                        onChange={(e) => setPassword(e.target.value)}
                        placeholder="Parola"
                        className={`w-full rounded-2xl border bg-white/[0.055] py-4 pr-12 pl-11 text-sm text-[#F4F5FF] placeholder:text-[#B7BED7] focus:outline-none ${
                          fieldErrors.password
                            ? 'border-[#FF718A] focus:border-[#FF718A]'
                            : 'border-white/15 focus:border-[#55E6E0]'
                        }`}
                      />
                      <button
                        type="button"
                        onClick={() => setObscurePassword((prev) => !prev)}
                        aria-label={obscurePassword ? 'Parolayı göster' : 'Parolayı gizle'}
                        className="absolute top-1/2 right-3 flex h-8 w-8 -translate-y-1/2 cursor-pointer items-center justify-center rounded-lg text-[#B7BED7] transition-colors hover:text-[#F4F5FF] focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none"
                      >
                        {obscurePassword ? (
                          <Eye className="h-4 w-4" />
                        ) : (
                          <EyeOff className="h-4 w-4" />
                        )}
                      </button>
                    </div>
                    {fieldErrors.password && (
                      <p className="mt-1.5 text-xs text-[#FFA3B2]">
                        {fieldErrors.password}
                      </p>
                    )}
                  </div>

                  {registering && (
                    <div>
                      <label htmlFor="auth-confirm-password" className="sr-only">
                        Parolayı doğrulayın
                      </label>
                      <div className="relative">
                        <ShieldCheck className="pointer-events-none absolute top-1/2 left-4 h-4 w-4 -translate-y-1/2 text-[#B7BED7]" />
                        <input
                          id="auth-confirm-password"
                          type={obscurePassword ? 'password' : 'text'}
                          autoComplete="new-password"
                          value={confirmPassword}
                          onChange={(e) => setConfirmPassword(e.target.value)}
                          placeholder="Parolayı doğrulayın"
                          className={`w-full rounded-2xl border bg-white/[0.055] py-4 pr-4 pl-11 text-sm text-[#F4F5FF] placeholder:text-[#B7BED7] focus:outline-none ${
                            fieldErrors.confirmPassword
                              ? 'border-[#FF718A] focus:border-[#FF718A]'
                              : 'border-white/15 focus:border-[#55E6E0]'
                          }`}
                        />
                      </div>
                      {fieldErrors.confirmPassword && (
                        <p className="mt-1.5 text-xs text-[#FFA3B2]">
                          {fieldErrors.confirmPassword}
                        </p>
                      )}
                    </div>
                  )}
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

                <div className="mt-5">
                  <PremiumGradientButton type="submit" loading={busy}>
                    {registering ? (
                      <>
                        <UserPlus className="h-5 w-5" />
                        <span>Kayıt ol</span>
                      </>
                    ) : (
                      <>
                        <ArrowRight className="h-5 w-5" />
                        <span>Giriş yap</span>
                      </>
                    )}
                  </PremiumGradientButton>
                </div>

                {!registering && (
                  <div className="mt-3 flex justify-center">
                    <button
                      type="button"
                      disabled={busy}
                      onClick={handlePasswordReset}
                      className="inline-flex cursor-pointer items-center gap-2 rounded-xl px-3.5 py-2.5 text-sm font-semibold text-[#55E6E0] transition-colors hover:bg-[#55E6E0]/10 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:opacity-50"
                    >
                      <RotateCcw className="h-4 w-4" />
                      <span>Parolamı unuttum</span>
                    </button>
                  </div>
                )}

                <p className="mt-3 text-center text-xs leading-relaxed text-[#B7BED7]">
                  Uygulamaya erişmek için e-posta adresi doğrulanmış olmalıdır.
                </p>
              </form>
            </PremiumGlassPanel>
          </div>
        </main>
      </div>
    </PremiumBackground>
  );
}
