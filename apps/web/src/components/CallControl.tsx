import type { LucideIcon } from 'lucide-react';

const TONES = {
  neutral: 'bg-white/20 hover:bg-white/30',
  danger: 'bg-red-500 hover:bg-red-600',
  answer: 'bg-emerald-600 hover:bg-emerald-700',
};

interface CallControlProps {
  label: string;
  icon: LucideIcon;
  onClick: () => void;
  tone?: keyof typeof TONES;
  disabled?: boolean;
  /** For buttons that switch something on and off. On is white. */
  pressed?: boolean;
}

/** A round call button with its name written underneath. */
export function CallControl({
  label,
  icon: Icon,
  onClick,
  tone = 'neutral',
  disabled,
  pressed,
}: CallControlProps) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      aria-pressed={pressed}
      className="flex min-w-[4.5rem] flex-col items-center gap-2 text-sm font-semibold text-white disabled:opacity-40"
    >
      <span
        className={`flex h-16 w-16 items-center justify-center rounded-full ${
          pressed ? 'bg-white text-navy hover:bg-white/90' : TONES[tone]
        }`}
      >
        <Icon className="h-7 w-7" aria-hidden />
      </span>
      {label}
    </button>
  );
}
