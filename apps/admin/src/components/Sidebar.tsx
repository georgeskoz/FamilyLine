'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import {
  LayoutDashboard,
  Users,
  UsersRound,
  Link2,
  Heart,
  BarChart3,
  Settings,
  ScrollText,
  LogOut,
  ShieldAlert,
  Baby,
  Menu,
  X,
} from 'lucide-react';
import { signOut } from 'firebase/auth';
import { getAuthInstance } from '@familyline/shared';
import { useRouter } from 'next/navigation';
import { cn } from '@/lib/utils';
import { usePendingCounts } from '@/hooks/usePendingCounts';
import { useState } from 'react';

const navItems = [
  { href: '/', label: 'Dashboard', icon: LayoutDashboard },
  { href: '/groups', label: 'Groups', icon: UsersRound },
  { href: '/users', label: 'Users', icon: Users },
  { href: '/connections', label: 'Connections', icon: Link2 },
  { href: '/moderation', label: 'Moderation', icon: ShieldAlert, badgeKey: 'moderation' as const },
  { href: '/minors', label: 'Minors', icon: Baby, badgeKey: 'minors' as const },
  { href: '/moments', label: 'Moments', icon: Heart },
  { href: '/analytics', label: 'Analytics', icon: BarChart3 },
  { href: '/settings', label: 'Settings', icon: Settings },
  { href: '/logs', label: 'Logs', icon: ScrollText },
];

function SidebarNav({ onNavigate }: { onNavigate?: () => void }) {
  const pathname = usePathname();
  const router = useRouter();
  const { moderationCount, minorsCount } = usePendingCounts();

  const handleLogout = async () => {
    await signOut(getAuthInstance());
    router.replace('/login');
  };

  const badgeFor = (key?: 'moderation' | 'minors') => {
    if (key === 'moderation') return moderationCount;
    if (key === 'minors') return minorsCount;
    return 0;
  };

  return (
    <>
      <nav className="flex-1 space-y-1 overflow-y-auto px-3 py-4">
        {navItems.map(({ href, label, icon: Icon, badgeKey }) => {
          const isActive = pathname === href;
          const count = badgeFor(badgeKey);
          return (
            <Link
              key={href}
              href={href}
              onClick={onNavigate}
              className={cn(
                'flex items-center gap-3 rounded-lg px-3 py-2.5 text-sm font-medium transition-colors',
                isActive
                  ? 'bg-sidebar-accent text-white'
                  : 'text-sidebar-foreground/70 hover:bg-sidebar-accent hover:text-white'
              )}
            >
              <Icon className="h-5 w-5 shrink-0" />
              <span className="flex-1">{label}</span>
              {count > 0 && (
                <span className="rounded-full bg-red-500 px-2 py-0.5 text-xs font-bold text-white">
                  {count}
                </span>
              )}
            </Link>
          );
        })}
      </nav>

      <div className="border-t border-white/10 p-3">
        <button
          type="button"
          onClick={handleLogout}
          className="flex w-full items-center gap-3 rounded-lg px-3 py-2.5 text-sm font-medium text-sidebar-foreground/70 transition-colors hover:bg-sidebar-accent hover:text-white"
        >
          <LogOut className="h-5 w-5" />
          Log Out
        </button>
      </div>
    </>
  );
}

export function Sidebar() {
  const pathname = usePathname();
  const [mobileOpen, setMobileOpen] = useState(false);

  if (pathname === '/login') return null;

  return (
    <>
      <button
        type="button"
        onClick={() => setMobileOpen(true)}
        className="fixed left-4 top-4 z-50 rounded-lg bg-sidebar p-2 text-white lg:hidden"
        aria-label="Open menu"
      >
        <Menu className="h-5 w-5" />
      </button>

      {mobileOpen && (
        <div className="fixed inset-0 z-50 lg:hidden">
          <div className="absolute inset-0 bg-black/50" onClick={() => setMobileOpen(false)} />
          <aside className="absolute left-0 top-0 flex h-full w-64 flex-col bg-sidebar text-sidebar-foreground">
            <div className="flex h-16 items-center justify-between border-b border-white/10 px-6">
              <span className="text-lg font-bold">FamilyLine Admin</span>
              <button type="button" onClick={() => setMobileOpen(false)} aria-label="Close menu">
                <X className="h-5 w-5" />
              </button>
            </div>
            <SidebarNav onNavigate={() => setMobileOpen(false)} />
          </aside>
        </div>
      )}

      <aside className="fixed left-0 top-0 z-40 hidden h-screen w-64 flex-col bg-sidebar text-sidebar-foreground lg:flex">
        <div className="flex h-16 items-center border-b border-white/10 px-6">
          <span className="text-lg font-bold">FamilyLine Admin</span>
        </div>
        <SidebarNav />
      </aside>
    </>
  );
}

export function AdminShell({ children, title }: { children: React.ReactNode; title: string }) {
  return (
    <div className="min-h-screen bg-gray-50">
      <Sidebar />
      <div className="lg:pl-64">
        <header className="sticky top-0 z-30 border-b bg-white px-4 py-4 lg:px-8">
          <h1 className="text-xl font-bold text-gray-900 lg:ml-0 lg:text-2xl">{title}</h1>
        </header>
        <main className="p-4 lg:p-8">{children}</main>
      </div>
    </div>
  );
}
