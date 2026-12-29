'use client';

import { ReactNode } from 'react';
import { PRIVACY_URL, RULES_URL, TERMS_URL } from '@/lib/site';
import { FamilyLineLogo } from './FamilyLineLogo';

interface AuthPageLayoutProps {
  children: ReactNode;
  tagline?: string;
  variant?: 'gradient' | 'plain';
}

export function AuthPageLayout({
  children,
  tagline = 'Stay close, wherever you are.',
  variant = 'gradient',
}: AuthPageLayoutProps) {
  return (
    <div
      className={
        variant === 'gradient'
          ? 'min-h-screen bg-gradient-to-br from-indigo-50 via-white to-emerald-50'
          : 'min-h-screen bg-surface'
      }
    >
      <div className="mx-auto flex min-h-screen w-full max-w-md flex-col px-5 py-10">
        <div className="mb-8 text-center">
          <FamilyLineLogo size="lg" />
          {tagline && <p className="mt-3 text-sm text-navy/60">{tagline}</p>}
        </div>
        {children}
        <p className="mt-auto pt-8 text-center text-sm text-navy/60">
          <a className="underline" href={TERMS_URL}>
            Terms
          </a>
          {' · '}
          <a className="underline" href={RULES_URL}>
            Community rules
          </a>
          {' · '}
          <a className="underline" href={PRIVACY_URL}>
            Privacy policy
          </a>
        </p>
      </div>
    </div>
  );
}
