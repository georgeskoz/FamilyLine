'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { Home, Phone, MessageCircle, Images, Settings, Bell } from 'lucide-react';
import { useAuthContext } from '@/components/AuthProvider';
import { Avatar } from '@/components/Avatar';

const navItems = [
  { href: '/', label: 'Home', icon: Home },
  { href: '/calls', label: 'Calls', icon: Phone },
  { href: '/chat', label: 'Messages', icon: MessageCircle },
  { href: '/moments', label: 'Moments', icon: Images },
  { href: '/settings', label: 'Settings', icon: Settings },
];

const authRoutes = ['/login', '/join', '/welcome'];

export function BottomNav() {
  const pathname = usePathname();

  if (authRoutes.some((r) => pathname.startsWith(r))) return null;

  return (
    <nav className="fixed bottom-0 left-0 right-0 z-50 border-t border-navy/10 bg-white/95 backdrop-blur-sm safe-area-bottom">
      <div className="mx-auto flex max-w-lg items-end justify-around px-1 pb-2 pt-1">
        {navItems.map(({ href, label, icon: Icon }) => {
          const isActive =
            pathname === href || (href !== '/' && pathname.startsWith(href));
          return (
            <Link
              key={href}
              href={href}
              className={`flex min-h-touch flex-col items-center justify-center gap-0.5 px-1.5 py-2 text-[11px] font-medium transition-all sm:px-3 sm:text-xs ${
                isActive
                  ? '-mt-3 rounded-full bg-accent px-3 py-3 text-amber-950 shadow-md sm:px-5'
                  : 'text-navy/50 hover:text-navy'
              }`}
            >
              <Icon className="h-5 w-5 sm:h-6 sm:w-6" strokeWidth={isActive ? 2.5 : 2} />
              <span className={isActive ? 'font-bold' : ''}>{label}</span>
            </Link>
          );
        })}
      </div>
    </nav>
  );
}

export function AppHeader() {
  const { userProfile } = useAuthContext();
  const pathname = usePathname();

  if (authRoutes.some((r) => pathname.startsWith(r))) return null;

  return (
    <header className="sticky top-0 z-40 border-b border-navy/10 bg-white/95 backdrop-blur-sm">
      <div className="mx-auto flex max-w-lg items-center justify-between px-4 py-3">
        <Link href="/settings" className="shrink-0">
          <Avatar
            name={userProfile?.displayName ?? 'U'}
            photoURL={userProfile?.photoURL}
            size="sm"
            className="bg-brand/10 text-brand ring-2 ring-brand/20"
          />
        </Link>
        <Link href="/" className="text-lg font-bold text-brand">
          FamilyLine
        </Link>
        <button
          type="button"
          className="flex min-h-touch min-w-touch items-center justify-center text-brand"
          aria-label="Notifications"
        >
          <Bell className="h-6 w-6" />
        </button>
      </div>
    </header>
  );
}
