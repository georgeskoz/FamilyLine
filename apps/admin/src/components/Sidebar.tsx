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
  Flag,
  Menu,
  X,
} from 'lucide-react';
import { signOut } from 'firebase/auth';
import { getAuthInstance } from '@familyline/shared';
import { useRouter } from 'next/navigation';
import { cn } from '@/lib/utils';
import { useWaiting } from '@/hooks/useAdminData';
import { useState } from 'react';

type WaitingKey = 'children' | 'connections' | 'reports' | 'flagged';

const navItems: {
  href: string;
  label: string;
  icon: typeof Users;
  waitingKey?: WaitingKey;
}[] = [
  { href: '/', label: 'Home', icon: LayoutDashboard },
  { href: '/groups', label: 'Families', icon: UsersRound },
  { href: '/users', label: 'People', icon: Users },
  { href: '/minors', label: 'Children waiting', icon: Baby, waitingKey: 'children' },
  { href: '/connections', label: 'Linked families', icon: Link2, waitingKey: 'connections' },
  { href: '/reports', label: 'Reports', icon: Flag, waitingKey: 'reports' },
  { href: '/moderation', label: 'Flagged content', icon: ShieldAlert, waitingKey: 'flagged' },
  { href: '/moments', label: 'Photos and posts', icon: Heart },
  { href: '/analytics', label: 'Activity', icon: BarChart3 },
  { href: '/logs', label: 'History', icon: ScrollText },
  { href: '/settings', label: 'Settings', icon: Settings },
];

function SidebarNav({ onNavigate }: { onNavigate?: () => void }) {
  const pathname = usePathname();
  const router = useRouter();
  const waiting = useWaiting();

  const handleLogout = async () => {
    await signOut(getAuthInstance());
    router.replace('/login');
  };

  return (
    <>
      <nav className="flex-1 space-y-1 overflow-y-auto px-3 py-4">
        {navItems.map(({ href, label, icon: Icon, waitingKey }) => {
          const isActive = pathname === href;
          const count = waitingKey ? waiting[waitingKey] : 0;
          return (
            <Link
              key={href}
              href={href}
              onClick={onNavigate}
              aria-current={isActive ? 'page' : undefined}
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
                  <span className="sr-only"> waiting</span>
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

function SidebarPanel({ onNavigate }: { onNavigate?: () => void }) {
  return (
    <>
      <div className="flex h-16 shrink-0 items-center justify-between border-b border-white/10 px-6">
        <span className="text-lg font-bold">FamilyLine Admin</span>
        {onNavigate && (
          <button type="button" onClick={onNavigate} className="p-2" aria-label="Close menu">
            <X className="h-5 w-5" />
          </button>
        )}
      </div>
      <SidebarNav onNavigate={onNavigate} />
    </>
  );
}

interface AdminShellProps {
  children: React.ReactNode;
  title: string;
  /** One plain sentence on what this page is for. */
  intro?: string;
}

export function AdminShell({ children, title, intro }: AdminShellProps) {
  const [menuOpen, setMenuOpen] = useState(false);

  return (
    <div className="min-h-screen bg-gray-50">
      <aside className="fixed left-0 top-0 z-40 hidden h-screen w-64 flex-col bg-sidebar text-sidebar-foreground lg:flex">
        <SidebarPanel />
      </aside>
      {menuOpen && (
        <div className="fixed inset-0 z-50 lg:hidden">
          <div className="absolute inset-0 bg-black/50" onClick={() => setMenuOpen(false)} />
          <aside className="absolute left-0 top-0 flex h-full w-72 flex-col bg-sidebar text-sidebar-foreground">
            <SidebarPanel onNavigate={() => setMenuOpen(false)} />
          </aside>
        </div>
      )}
      <div className="lg:pl-64">
        <header className="sticky top-0 z-30 flex items-center gap-3 border-b bg-white px-4 py-3 lg:px-8 lg:py-4">
          <button
            type="button"
            onClick={() => setMenuOpen(true)}
            className="rounded-lg bg-sidebar p-2.5 text-white lg:hidden"
            aria-label="Open menu"
          >
            <Menu className="h-5 w-5" />
          </button>
          <h1 className="text-xl font-bold text-gray-900 lg:text-2xl">{title}</h1>
        </header>
        <main className="p-4 lg:p-8">
          {intro && <p className="mb-6 max-w-3xl text-gray-600">{intro}</p>}
          {children}
        </main>
      </div>
    </div>
  );
}
