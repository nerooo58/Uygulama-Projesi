import type { ReactNode, ButtonHTMLAttributes } from 'react';
import { Loader2 } from 'lucide-react';

export function PremiumBackground({ children }: { children: ReactNode }) {
  return (
    <div className="premium-bg relative min-h-screen w-full overflow-hidden">
      <div
        aria-hidden="true"
        className="pointer-events-none absolute -top-36 -right-24 h-80 w-80 rounded-full blur-[65px]"
        style={{ backgroundColor: 'rgba(255, 79, 203, 0.30)' }}
      />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute -bottom-40 -left-32 h-[350px] w-[350px] rounded-full blur-[65px]"
        style={{ backgroundColor: 'rgba(85, 230, 224, 0.25)' }}
      />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute top-[270px] left-[150px] h-56 w-56 rounded-full blur-[65px]"
        style={{ backgroundColor: 'rgba(135, 92, 255, 0.15)' }}
      />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-0"
        style={{
          background:
            'linear-gradient(to bottom, rgba(0,0,0,0.04), rgba(0,0,0,0.20))',
        }}
      />
      <div className="relative z-10 min-h-screen w-full">{children}</div>
    </div>
  );
}

export function PremiumGlassPanel({
  children,
  className = '',
}: {
  children: ReactNode;
  className?: string;
}) {
  return <div className={`premium-glass-panel ${className}`}>{children}</div>;
}

export function PremiumBrandHeader({
  icon,
  eyebrow,
  title,
  subtitle,
}: {
  icon: ReactNode;
  eyebrow?: string;
  title: string;
  subtitle?: string;
}) {
  return (
    <div className="flex flex-col items-center text-center">
      <div
        className="premium-accent-gradient flex h-[76px] w-[76px] items-center justify-center rounded-[24px] text-[#090B1B]"
        style={{ boxShadow: '0 9px 28px rgba(85, 230, 224, 0.22)' }}
      >
        {icon}
      </div>
      {eyebrow ? (
        <p className="mt-5 text-[11px] font-bold tracking-[0.2em] text-[#55E6E0] uppercase">
          {eyebrow}
        </p>
      ) : (
        <div className="mt-5" />
      )}
      <h1 className="mt-1 text-[25px] font-bold tracking-[-0.4px] text-[#F4F5FF] [text-wrap:balance]">
        {title}
      </h1>
      {subtitle && (
        <p className="mt-2 text-sm leading-relaxed text-[#B7BED7]">{subtitle}</p>
      )}
    </div>
  );
}

export function PremiumGradientButton({
  children,
  disabled,
  loading = false,
  className = '',
  type = 'button',
  ...props
}: ButtonHTMLAttributes<HTMLButtonElement> & { loading?: boolean }) {
  const isDisabled = disabled || loading;
  return (
    <button
      type={type}
      disabled={isDisabled}
      className={`premium-accent-gradient flex min-h-[54px] w-full cursor-pointer items-center justify-center gap-2.5 rounded-2xl px-5 py-3.5 text-sm font-extrabold text-[#090B1B] transition-opacity duration-150 focus-visible:ring-2 focus-visible:ring-[#55E6E0] focus-visible:outline-none disabled:cursor-not-allowed disabled:opacity-52 ${className}`}
      style={
        isDisabled ? undefined : { boxShadow: '0 8px 22px rgba(255, 79, 203, 0.20)' }
      }
      {...props}
    >
      {loading ? <Loader2 className="h-5 w-5 animate-spin text-[#090B1B]" /> : children}
    </button>
  );
}

export function StatusNotice({
  text,
  isError = false,
}: {
  text: string;
  isError?: boolean;
}) {
  return (
    <div
      role={isError ? 'alert' : 'status'}
      className={`w-full rounded-[14px] border px-3.5 py-3 text-center text-sm ${
        isError
          ? 'border-[#FF718A]/30 bg-[#FF718A]/10 text-[#FFA3B2]'
          : 'border-[#55E6E0]/30 bg-[#55E6E0]/10 text-[#9EF2E8]'
      }`}
    >
      {text}
    </div>
  );
}

export function EnanoWordmark({ className = '' }: { className?: string }) {
  return (
    <span className={`premium-wordmark select-none text-[22px] leading-none whitespace-nowrap shrink-0 ${className}`}>
      ENANO
    </span>
  );
}
