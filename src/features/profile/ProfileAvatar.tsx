import {
  Award,
  Bot,
  Cat,
  Moon,
  PawPrint,
  Rocket,
  Sparkles,
  Star,
  Zap,
} from 'lucide-react';
import { ProfileAvatarCatalog } from './profileRules';

export const AVATAR_BACKGROUNDS: Record<string, [string, string]> = {
  violet: ['#512C9B', '#B13A88'],
  cyan: ['#075A80', '#1DB7B8'],
  pink: ['#762750', '#E44A9D'],
  sunset: ['#B36A35', '#D83D70'],
  ocean: ['#073C67', '#317CC4'],
  graphite: ['#292D42', '#596179'],
};

function CharacterIcon({ character, size }: { character: string; size: number }) {
  const props = { size, strokeWidth: 2, className: 'text-white/95' };
  switch (character) {
    case 'fox':
      return <PawPrint {...props} />;
    case 'cat':
      return <Cat {...props} />;
    case 'robot':
      return <Bot {...props} />;
    case 'owl':
      return <Moon {...props} />;
    case 'alien':
      return <Sparkles {...props} />;
    case 'astronaut':
    default:
      return <Rocket {...props} />;
  }
}

function BadgeIcon({ badge, size }: { badge: string; size: number }) {
  const props = { size, strokeWidth: 2.2, className: 'text-white' };
  switch (badge) {
    case 'spark':
      return <Sparkles {...props} />;
    case 'star':
      return <Star {...props} fill="currentColor" />;
    case 'bolt':
      return <Zap {...props} fill="currentColor" />;
    case 'crown':
      return <Award {...props} />;
    case 'moon':
      return <Moon {...props} fill="currentColor" />;
    default:
      return null;
  }
}

export function BannerPatternOverlay({
  pattern,
  width = 320,
  height = 120,
}: {
  pattern: string;
  width?: number;
  height?: number;
}) {
  if (pattern === 'solid') return null;

  if (pattern === 'diagonal') {
    const step = 18;
    const lines: number[] = [];
    for (let x = -height; x < width + height; x += step) {
      lines.push(x);
    }
    return (
      <svg
        aria-hidden="true"
        viewBox={`0 0 ${width} ${height}`}
        preserveAspectRatio="xMidYMid slice"
        className="pointer-events-none absolute inset-0 h-full w-full"
      >
        {lines.map((x) => (
          <line
            key={x}
            x1={x}
            y1={height}
            x2={x + height}
            y2={0}
            stroke="rgba(255,255,255,0.16)"
            strokeWidth="1.5"
          />
        ))}
      </svg>
    );
  }

  if (pattern === 'dots') {
    const step = 16;
    const circles: Array<{ cx: number; cy: number }> = [];
    for (let x = step / 2; x < width; x += step) {
      for (let y = step / 2; y < height; y += step) {
        circles.push({ cx: x, cy: y });
      }
    }
    return (
      <svg
        aria-hidden="true"
        viewBox={`0 0 ${width} ${height}`}
        preserveAspectRatio="xMidYMid slice"
        className="pointer-events-none absolute inset-0 h-full w-full"
      >
        {circles.map((c, idx) => (
          <circle key={idx} cx={c.cx} cy={c.cy} r="1.6" fill="rgba(255,255,255,0.22)" />
        ))}
      </svg>
    );
  }

  if (pattern === 'rings') {
    const cx = width * 0.78;
    const cy = height * 0.5;
    const radii = [24, 44, 64, 84, 108, 136];
    return (
      <svg
        aria-hidden="true"
        viewBox={`0 0 ${width} ${height}`}
        preserveAspectRatio="xMidYMid slice"
        className="pointer-events-none absolute inset-0 h-full w-full"
      >
        {radii.map((r) => (
          <circle
            key={r}
            cx={cx}
            cy={cy}
            r={r}
            fill="none"
            stroke="rgba(255,255,255,0.16)"
            strokeWidth="1.5"
          />
        ))}
      </svg>
    );
  }

  return null;
}

export function ProfileBanner({
  background,
  pattern,
  className = '',
}: {
  background: string;
  pattern: string;
  className?: string;
}) {
  const safeBackground = Object.prototype.hasOwnProperty.call(
    AVATAR_BACKGROUNDS,
    background,
  )
    ? background
    : ProfileAvatarCatalog.defaultBackground;
  const [fromColor, toColor] = AVATAR_BACKGROUNDS[safeBackground];

  return (
    <div
      className={`relative overflow-hidden select-none ${className}`}
      style={{
        background: `linear-gradient(135deg, ${fromColor}, ${toColor})`,
      }}
    >
      <BannerPatternOverlay pattern={pattern} />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-0"
        style={{
          background:
            'linear-gradient(to bottom, rgba(9,11,27,0.04) 0%, rgba(9,11,27,0.34) 100%)',
        }}
      />
    </div>
  );
}

function AvatarPatternOverlay({ pattern, size }: { pattern: string; size: number }) {
  if (pattern === 'solid') return null;

  if (pattern === 'diagonal') {
    const step = 14;
    const lines: number[] = [];
    for (let x = -size; x < size * 2; x += step) {
      lines.push(x);
    }
    return (
      <svg
        aria-hidden="true"
        viewBox={`0 0 ${size} ${size}`}
        className="pointer-events-none absolute inset-0 h-full w-full"
      >
        {lines.map((x) => (
          <line
            key={x}
            x1={x}
            y1={size}
            x2={x + size}
            y2={0}
            stroke="rgba(255,255,255,0.17)"
            strokeWidth="1.3"
          />
        ))}
      </svg>
    );
  }

  if (pattern === 'dots') {
    const step = 12;
    const circles: Array<{ cx: number; cy: number }> = [];
    for (let x = step / 2; x < size; x += step) {
      for (let y = step / 2; y < size; y += step) {
        circles.push({ cx: x, cy: y });
      }
    }
    return (
      <svg
        aria-hidden="true"
        viewBox={`0 0 ${size} ${size}`}
        className="pointer-events-none absolute inset-0 h-full w-full"
      >
        {circles.map((c, idx) => (
          <circle key={idx} cx={c.cx} cy={c.cy} r="1.4" fill="rgba(255,255,255,0.23)" />
        ))}
      </svg>
    );
  }

  if (pattern === 'rings') {
    const center = size / 2;
    const radii: number[] = [];
    for (let r = size * 0.18; r < size; r += 12) {
      radii.push(r);
    }
    return (
      <svg
        aria-hidden="true"
        viewBox={`0 0 ${size} ${size}`}
        className="pointer-events-none absolute inset-0 h-full w-full"
      >
        {radii.map((r) => (
          <circle
            key={r}
            cx={center}
            cy={center}
            r={r}
            fill="none"
            stroke="rgba(255,255,255,0.17)"
            strokeWidth="1.3"
          />
        ))}
      </svg>
    );
  }

  return null;
}

export function ProfileAvatar({
  character,
  background,
  pattern,
  badge,
  size,
  circular = false,
}: {
  character: string;
  background: string;
  pattern: string;
  badge: string;
  size: number;
  circular?: boolean;
}) {
  const safeBackground = Object.prototype.hasOwnProperty.call(
    AVATAR_BACKGROUNDS,
    background,
  )
    ? background
    : ProfileAvatarCatalog.defaultBackground;
  const safeCharacter = (ProfileAvatarCatalog.characters as readonly string[]).includes(
    character,
  )
    ? character
    : ProfileAvatarCatalog.defaultCharacter;
  const [fromColor, toColor] = AVATAR_BACKGROUNDS[safeBackground];
  const showBadge =
    badge !== 'none' && ['spark', 'star', 'bolt', 'crown', 'moon'].includes(badge);
  const radius = circular ? size / 2 : size * 0.32;
  const badgeSize = size * 0.3;

  return (
    <div
      className="relative shrink-0 overflow-hidden select-none"
      style={{
        width: size,
        height: size,
        borderRadius: radius,
        background: `linear-gradient(135deg, ${fromColor}, ${toColor})`,
      }}
    >
      <AvatarPatternOverlay pattern={pattern} size={size} />
      <div className="absolute inset-0 flex items-center justify-center">
        <CharacterIcon character={safeCharacter} size={Math.round(size * 0.48)} />
      </div>
      {showBadge && (
        <div
          className="absolute flex items-center justify-center rounded-full border border-white/80"
          style={{
            right: size * 0.06,
            bottom: size * 0.06,
            width: badgeSize,
            height: badgeSize,
            backgroundColor: 'rgba(9, 11, 27, 0.85)',
          }}
        >
          <BadgeIcon badge={badge} size={Math.round(size * 0.17)} />
        </div>
      )}
    </div>
  );
}
