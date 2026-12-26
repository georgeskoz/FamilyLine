'use client';

import Link from 'next/link';
import { collection, limit, orderBy, query } from 'firebase/firestore';
import { getDb } from '@familyline/shared';
import {
  Baby,
  CheckCircle2,
  ChevronRight,
  Flag,
  Link2,
  ShieldAlert,
  Users,
  UsersRound,
} from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { StatCard } from '@/components/admin/StatCard';
import { DataState } from '@/components/admin/DataState';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { useCollection } from '@/hooks/useCollection';
import { useFamilies, usePeople, useWaiting } from '@/hooks/useAdminData';
import { describeLog, formatDateTime, normalizeLog } from '@/lib/normalize';

export default function DashboardPage() {
  const waiting = useWaiting();
  const families = useFamilies();
  const people = usePeople();
  const recent = useCollection(
    () => query(collection(getDb(), 'adminLogs'), orderBy('timestamp', 'desc'), limit(5)),
    normalizeLog
  );

  const tasks = [
    {
      href: '/reports',
      icon: Flag,
      count: waiting.reports,
      label: waiting.reports === 1 ? 'report from a member' : 'reports from members',
    },
    {
      href: '/minors',
      icon: Baby,
      count: waiting.children,
      label: waiting.children === 1 ? 'child is waiting to join' : 'children are waiting to join',
    },
    {
      href: '/connections',
      icon: Link2,
      count: waiting.connections,
      label:
        waiting.connections === 1 ? 'request to link two families' : 'requests to link families',
    },
    {
      href: '/moderation',
      icon: ShieldAlert,
      count: waiting.flagged,
      label: waiting.flagged === 1 ? 'flagged item to check' : 'flagged items to check',
    },
  ].filter((task) => task.count > 0);

  return (
    <AdminGuard>
      <AdminShell title="Home">
        <DataState
          sources={[...waiting.sources, families, people, recent]}
          skeleton={<CardSkeletonGrid count={4} />}
        >
          <div className="space-y-8">
            <section>
              <h2 className="mb-3 text-lg font-semibold text-gray-900">Needs your attention</h2>
              {tasks.length === 0 ? (
                <p className="flex items-center gap-3 rounded-xl border bg-white p-5 text-gray-700 shadow-sm">
                  <CheckCircle2 className="h-6 w-6 shrink-0 text-green-600" />
                  Nothing is waiting for you.
                </p>
              ) : (
                <ul className="divide-y rounded-xl border bg-white shadow-sm">
                  {tasks.map(({ href, icon: Icon, count, label }) => (
                    <li key={href}>
                      <Link href={href} className="flex items-center gap-4 p-5 hover:bg-gray-50">
                        <Icon className="h-6 w-6 shrink-0 text-red-600" />
                        <span className="flex-1 text-gray-900">
                          <strong>{count}</strong> {label}
                        </span>
                        <ChevronRight className="h-5 w-5 text-gray-400" />
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
            </section>

            <section className="grid gap-4 sm:grid-cols-2">
              <StatCard
                label="Families"
                value={(families.data ?? []).filter((f) => !f.archived).length}
                icon={UsersRound}
                accent="blue"
                href="/groups"
              />
              <StatCard
                label="People"
                value={(people.data ?? []).filter((p) => !p.removedAt).length}
                icon={Users}
                accent="green"
                href="/users"
              />
            </section>

            <section className="rounded-xl border bg-white shadow-sm">
              <div className="flex items-center justify-between border-b px-5 py-4">
                <h2 className="text-lg font-semibold text-gray-900">What you did recently</h2>
                <Link href="/logs" className="text-sm font-medium text-blue-700 hover:underline">
                  See all
                </Link>
              </div>
              {recent.data?.length === 0 ? (
                <p className="px-5 py-8 text-sm text-gray-500">Nothing yet.</p>
              ) : (
                <ul className="divide-y">
                  {recent.data?.map((log) => (
                    <li
                      key={log.id}
                      className="flex flex-col gap-1 px-5 py-3 text-sm sm:flex-row sm:justify-between"
                    >
                      <span className="text-gray-900">{describeLog(log)}</span>
                      <span className="shrink-0 text-gray-500">
                        {formatDateTime(log.timestamp)}
                      </span>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          </div>
        </DataState>
      </AdminShell>
    </AdminGuard>
  );
}
