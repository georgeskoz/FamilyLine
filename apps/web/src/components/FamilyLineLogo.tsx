'use client';

interface FamilyLineLogoProps {
  size?: 'sm' | 'md' | 'lg';
  showText?: boolean;
  className?: string;
}

const sizes = {
  sm: { icon: 'h-8 w-8', text: 'text-lg' },
  md: { icon: 'h-12 w-12', text: 'text-2xl' },
  lg: { icon: 'h-16 w-16', text: 'text-3xl' },
};

export function FamilyLineLogo({ size = 'md', showText = true, className = '' }: FamilyLineLogoProps) {
  const s = sizes[size];

  return (
    <div className={`flex flex-col items-center gap-3 ${className}`}>
      <div
        className={`${s.icon} flex items-center justify-center rounded-2xl bg-brand shadow-lg shadow-brand/25`}
      >
        <svg viewBox="0 0 32 32" className="h-[55%] w-[55%]" fill="none" aria-hidden>
          <circle cx="16" cy="8" r="3.5" fill="white" />
          <circle cx="8" cy="22" r="3" fill="white" />
          <circle cx="24" cy="22" r="3" fill="white" />
          <path
            d="M16 11.5v4M16 15.5l-6 4.5M16 15.5l6 4.5"
            stroke="white"
            strokeWidth="1.5"
            strokeLinecap="round"
          />
        </svg>
      </div>
      {showText && (
        <span className={`${s.text} font-bold tracking-tight text-brand`}>FamilyLine</span>
      )}
    </div>
  );
}
