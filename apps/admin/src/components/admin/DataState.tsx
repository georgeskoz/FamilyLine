'use client';

import { ReactNode } from 'react';
import { Button } from '@/components/ui/button';

interface Source {
  data: unknown[] | null;
  failed: boolean;
  retry: () => void;
}

interface DataStateProps {
  sources: Source[];
  skeleton: ReactNode;
  children: ReactNode;
}

/** Shows the page once every list has loaded, or a way to try again. */
export function DataState({ sources, skeleton, children }: DataStateProps) {
  const failed = sources.filter((s) => s.failed);
  if (failed.length > 0) {
    return (
      <div className="rounded-xl border bg-white px-6 py-12 text-center" role="alert">
        <h2 className="text-lg font-semibold text-gray-900">We couldn’t load this page</h2>
        <p className="mt-2 text-sm text-gray-600">
          Check your internet connection. If it keeps happening, log out and sign in again.
        </p>
        <Button className="mt-4" onClick={() => failed.forEach((s) => s.retry())}>
          Try again
        </Button>
      </div>
    );
  }
  if (sources.some((s) => s.data === null)) return <>{skeleton}</>;
  return <>{children}</>;
}
