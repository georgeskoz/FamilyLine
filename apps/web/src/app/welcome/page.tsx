'use client';

import Link from 'next/link';
import { ArrowRight, Lock, Users } from 'lucide-react';
import { AuthPageLayout } from '@/components/AuthPageLayout';

export default function WelcomePage() {
  return (
    <AuthPageLayout tagline="Stay close, wherever you are.">
      <div className="flex flex-1 flex-col items-center justify-center">
        <div className="mb-10 w-full space-y-4">
          <Link href="/login" className="btn-navy flex w-full py-4 text-lg">
            Connect Now
            <ArrowRight className="h-5 w-5" />
          </Link>
          <Link href="/join" className="btn-secondary flex w-full py-4 text-lg">
            Join a Family Circle
          </Link>
        </div>

        <div className="mb-10 flex items-center gap-3 rounded-full bg-white px-5 py-3 shadow-sm">
          <div className="flex -space-x-2">
            {['bg-blue-200', 'bg-emerald-200', 'bg-amber-200'].map((color) => (
              <div
                key={color}
                className={`h-9 w-9 rounded-full border-2 border-white ${color}`}
              />
            ))}
          </div>
          <div className="text-sm">
            <p className="text-navy/60">Trusted by</p>
            <p className="font-bold text-brand">12,000+ Families</p>
          </div>
        </div>

        <p className="flex items-center gap-2 text-xs text-navy/50">
          <Lock className="h-3.5 w-3.5" />
          Private &amp; Secure Encryption
        </p>
      </div>

      <div className="mt-auto flex justify-center pb-4">
        <Users className="h-4 w-4 text-navy/30" aria-hidden />
      </div>
    </AuthPageLayout>
  );
}
