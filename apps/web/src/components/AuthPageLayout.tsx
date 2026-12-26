'use client';

import { ReactNode } from 'react';
import { FamilyLineLogo } from './FamilyLineLogo';

/** The public pages in `site/`. */
const INFO_SITE = 'https://familyline-51af8.web.app';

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
          By using FamilyLine you agree to our{' '}
          <a className="underline" href={`${INFO_SITE}/terms`}>
            terms
          </a>{' '}
          and{' '}
          <a className="underline" href={`${INFO_SITE}/privacy`}>
            privacy policy
          </a>
          .
        </p>
      </div>
    </div>
  );
}
