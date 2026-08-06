'use client';

import { ToastProvider } from './ToastProvider';

export function AdminProviders({ children }: { children: React.ReactNode }) {
  return <ToastProvider>{children}</ToastProvider>;
}
