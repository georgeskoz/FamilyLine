'use client';

import { collection, query } from 'firebase/firestore';
import { getDb } from '@familyline/shared';
import { Image as ImageIcon, Phone, UserPlus, Users } from 'lucide-react';
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { DataState } from '@/components/admin/DataState';
import { StatCard } from '@/components/admin/StatCard';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { useAlbumMedia, useFamilies, useMoments, usePeople } from '@/hooks/useAdminData';
import { useCollection } from '@/hooks/useCollection';

const DAYS = 30;

const normalizeCall = (_id: string, data: Record<string, unknown>) => ({
  groupId: String(data.groupId ?? ''),
  queueSessionId: data.queueSessionId ? String(data.queueSessionId) : '',
  startedAt: Number(data.startedAt ?? 0),
});

/** Midnight, local time, `days` days ago. */
function startOfDay(days = 0): Date {
  const date = new Date();
  date.setHours(0, 0, 0, 0);
  date.setDate(date.getDate() - days);
  return date;
}

export default function AnalyticsPage() {
  const calls = useCollection(() => query(collection(getDb(), 'callSessions')), normalizeCall);
  const moments = useMoments();
  const media = useAlbumMedia();
  const people = usePeople();
  const families = useFamilies();

  const since = startOfDay(DAYS - 1).getTime();
  const recentCalls = (calls.data ?? []).filter((c) => c.startedAt >= since);
  const callEveryone = new Set(recentCalls.map((c) => c.queueSessionId).filter(Boolean)).size;
  const shared =
    (moments.data ?? []).filter((m) => m.createdAt >= since).length +
    (media.data ?? []).filter((m) => m.uploadedAt >= since).length;
  const newPeople = (people.data ?? []).filter((p) => p.createdAt >= since).length;

  const daily = Array.from({ length: DAYS }, (_, i) => {
    const day = startOfDay(DAYS - 1 - i);
    const next = startOfDay(DAYS - 2 - i).getTime();
    return {
      date: day.toLocaleDateString('en-US', { month: 'short', day: 'numeric' }),
      calls: recentCalls.filter((c) => c.startedAt >= day.getTime() && c.startedAt < next).length,
    };
  });

  const byFamily = new Map<string, number>();
  recentCalls.forEach((c) => byFamily.set(c.groupId, (byFamily.get(c.groupId) ?? 0) + 1));
  const topFamilies = Array.from(byFamily.entries())
    .map(([id, count]) => ({
      name: families.data?.find((f) => f.id === id)?.name ?? 'Deleted family',
      calls: count,
    }))
    .sort((a, b) => b.calls - a.calls)
    .slice(0, 10);

  return (
    <AdminGuard>
      <AdminShell title="Activity" intro={`How FamilyLine was used in the last ${DAYS} days.`}>
        <DataState
          sources={[calls, moments, media, people, families]}
          skeleton={<CardSkeletonGrid count={4} />}
        >
          <div className="space-y-8">
            <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
              <StatCard label="Calls" value={recentCalls.length} icon={Phone} accent="blue" />
              <StatCard
                label="“Call everyone” used"
                value={callEveryone}
                icon={Users}
                accent="orange"
              />
              <StatCard
                label="Photos, videos and voice notes"
                value={shared}
                icon={ImageIcon}
                accent="green"
              />
              <StatCard label="New people" value={newPeople} icon={UserPlus} accent="purple" />
            </div>

            <Card className="shadow-sm">
              <CardHeader>
                <CardTitle className="text-lg">Calls each day</CardTitle>
              </CardHeader>
              <CardContent className="px-2 sm:px-6">
                <ResponsiveContainer width="100%" height={300}>
                  <BarChart data={daily} margin={{ left: -20 }}>
                    <CartesianGrid vertical={false} stroke="#e5e7eb" />
                    <XAxis dataKey="date" fontSize={12} tickMargin={8} minTickGap={24} />
                    <YAxis allowDecimals={false} fontSize={12} />
                    <Tooltip />
                    <Bar dataKey="calls" name="Calls" fill="#1e3a5f" radius={[3, 3, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </CardContent>
            </Card>

            <Card className="shadow-sm">
              <CardHeader>
                <CardTitle className="text-lg">Families that called the most</CardTitle>
              </CardHeader>
              <CardContent>
                {topFamilies.length === 0 ? (
                  <p className="text-sm text-gray-500">No calls yet.</p>
                ) : (
                  <ol className="space-y-3">
                    {topFamilies.map((family, i) => (
                      <li key={i} className="text-sm">
                        <div className="mb-1 flex justify-between gap-4">
                          <span className="font-medium">{family.name}</span>
                          <span className="shrink-0 text-gray-600">
                            {family.calls} {family.calls === 1 ? 'call' : 'calls'}
                          </span>
                        </div>
                        <div className="h-2 rounded-full bg-gray-100">
                          <div
                            className="h-2 rounded-full bg-[#1e3a5f]"
                            style={{ width: `${(family.calls / topFamilies[0].calls) * 100}%` }}
                          />
                        </div>
                      </li>
                    ))}
                  </ol>
                )}
              </CardContent>
            </Card>
          </div>
        </DataState>
      </AdminShell>
    </AdminGuard>
  );
}
