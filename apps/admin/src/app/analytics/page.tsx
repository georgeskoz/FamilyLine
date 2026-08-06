'use client';

import { useEffect, useMemo, useState } from 'react';
import { collection, onSnapshot, query, orderBy } from 'firebase/firestore';
import { getDb, CallSession, FamilyGroup, Moment } from '@familyline/shared';
import {
  LineChart,
  Line,
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
} from 'recharts';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { StatCard } from '@/components/admin/StatCard';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { Phone, Upload, UserPlus, Users } from 'lucide-react';
import { normalizeGroup } from '@/lib/normalize';

export default function AnalyticsPage() {
  const [calls, setCalls] = useState<CallSession[]>([]);
  const [moments, setMoments] = useState<Moment[]>([]);
  const [users, setUsers] = useState<{ createdAt: number }[]>([]);
  const [groups, setGroups] = useState<FamilyGroup[]>([]);
  const [loading, setLoading] = useState(true);
  const [mounted, setMounted] = useState(false);

  useEffect(() => {
    setMounted(true);
  }, []);

  useEffect(() => {
    const unsubs = [
      onSnapshot(collection(getDb(), 'callSessions'), (snap) => {
        setCalls(
          snap.docs.map((d) => {
            const data = d.data();
            return {
              id: d.id,
              groupId: String(data.groupId ?? ''),
              callerUid: String(data.callerUid ?? ''),
              callerName: String(data.callerName ?? ''),
              receiverUids: Array.isArray(data.receiverUids) ? data.receiverUids : [],
              receiverUid: data.receiverUid ? String(data.receiverUid) : undefined,
              queueSessionId: data.queueSessionId ? String(data.queueSessionId) : undefined,
              type: data.type ?? 'voice',
              status: data.status ?? 'ended',
              startedAt: Number(data.startedAt ?? 0),
              endedAt: Number(data.endedAt ?? 0),
              answeredAt: data.answeredAt != null ? Number(data.answeredAt) : null,
              sequentialFamilyCall: Boolean(data.sequentialFamilyCall),
            } as CallSession;
          })
        );
      }),
      onSnapshot(query(collection(getDb(), 'moments'), orderBy('createdAt', 'desc')), (snap) => {
        setMoments(
          snap.docs.map((d) => {
            const data = d.data();
            return { id: d.id, createdAt: Number(data.createdAt ?? 0) } as Moment;
          })
        );
      }, () => {
        onSnapshot(collection(getDb(), 'moments'), (snap) => {
          setMoments(snap.docs.map((d) => ({ id: d.id, createdAt: Number(d.data().createdAt ?? 0) } as Moment)));
        });
      }),
      onSnapshot(collection(getDb(), 'users'), (snap) => {
        setUsers(
          snap.docs.map((d) => ({ createdAt: Number(d.data().createdAt ?? 0) }))
        );
      }),
      onSnapshot(collection(getDb(), 'familyGroups'), (snap) => {
        setGroups(snap.docs.map((d) => normalizeGroup(d.id, d.data() as Record<string, unknown>)));
        setLoading(false);
      }),
    ];
    return () => unsubs.forEach((u) => u());
  }, []);

  const { dailyStats, topGroups, monthCalls, monthFamilyCalls, weekUsers, monthUploads } = useMemo(() => {
    const thirtyDaysAgo = Date.now() - 86400000 * 30;
    const monthStart = new Date();
    monthStart.setDate(1);
    monthStart.setHours(0, 0, 0, 0);
    const weekAgo = Date.now() - 86400000 * 7;

    const recentCalls = calls.filter((c) => c.startedAt >= thirtyDaysAgo);

    const dailyMap = new Map<string, number>();
    for (let i = 29; i >= 0; i--) {
      const date = new Date(Date.now() - i * 86400000);
      dailyMap.set(date.toISOString().split('T')[0], 0);
    }
    recentCalls.forEach((call) => {
      const key = new Date(call.startedAt).toISOString().split('T')[0];
      if (dailyMap.has(key)) dailyMap.set(key, (dailyMap.get(key) ?? 0) + 1);
    });

    const daily = Array.from(dailyMap.entries()).map(([date, count]) => ({
      date: new Date(date).toLocaleDateString('en-US', { month: 'short', day: 'numeric' }),
      count,
    }));

    const groupCallCounts = new Map<string, number>();
    recentCalls.forEach((call) => {
      groupCallCounts.set(call.groupId, (groupCallCounts.get(call.groupId) ?? 0) + 1);
    });

    const top = Array.from(groupCallCounts.entries())
      .map(([groupId, callCount]) => ({
        groupId,
        name: groups.find((g) => g.id === groupId)?.name ?? 'Unknown',
        callCount,
      }))
      .sort((a, b) => b.callCount - a.callCount)
      .slice(0, 10);

    const monthCallsList = calls.filter((c) => c.startedAt >= monthStart.getTime());
    const monthCallsCount = monthCallsList.length;
    const familyQueueIds = new Set(
      monthCallsList
        .map((c) => c.queueSessionId)
        .filter((id): id is string => Boolean(id))
    );
    const monthFamilyCallsCount = familyQueueIds.size;
    const monthUploadsCount = moments.filter((m) => m.createdAt >= monthStart.getTime()).length;

    const weekUsersCount = users.filter((u) => u.createdAt >= weekAgo).length;

    return {
      dailyStats: daily,
      topGroups: top,
      monthCalls: monthCallsCount,
      monthFamilyCalls: monthFamilyCallsCount,
      weekUsers: weekUsersCount,
      monthUploads: monthUploadsCount,
    };
  }, [calls, moments, groups, users]);

  return (
    <AdminGuard>
      <AdminShell title="Analytics">
        {loading ? (
          <CardSkeletonGrid count={3} />
        ) : (
          <div className="space-y-8">
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
              <StatCard label="Total Calls This Month" value={monthCalls} icon={Phone} accent="blue" />
              <StatCard
                label="Family Calls This Month"
                value={monthFamilyCalls}
                icon={Users}
                accent="orange"
              />
              <StatCard label="Total Media Uploads" value={monthUploads} icon={Upload} accent="green" />
              <StatCard label="New Users This Week" value={weekUsers} icon={UserPlus} accent="purple" />
            </div>

            <Card className="shadow-sm">
              <CardHeader>
                <CardTitle>Daily Calls (Last 30 Days)</CardTitle>
              </CardHeader>
              <CardContent>
                {!mounted ? (
                  <div className="h-[350px] animate-pulse rounded-md bg-gray-100" />
                ) : (
                  <ResponsiveContainer width="100%" height={350}>
                    <LineChart data={dailyStats}>
                      <CartesianGrid strokeDasharray="3 3" />
                      <XAxis dataKey="date" fontSize={12} tickMargin={8} />
                      <YAxis allowDecimals={false} />
                      <Tooltip />
                      <Line type="monotone" dataKey="count" stroke="#1e3a5f" strokeWidth={2} dot={false} />
                    </LineChart>
                  </ResponsiveContainer>
                )}
              </CardContent>
            </Card>

            <Card className="shadow-sm">
              <CardHeader>
                <CardTitle>Top 10 Most Active Groups</CardTitle>
              </CardHeader>
              <CardContent>
                {topGroups.length === 0 ? (
                  <p className="text-muted-foreground">No call data available yet.</p>
                ) : !mounted ? (
                  <div className="h-[350px] animate-pulse rounded-md bg-gray-100" />
                ) : (
                  <ResponsiveContainer width="100%" height={350}>
                    <BarChart data={topGroups} layout="vertical" margin={{ left: 80 }}>
                      <CartesianGrid strokeDasharray="3 3" />
                      <XAxis type="number" allowDecimals={false} />
                      <YAxis type="category" dataKey="name" fontSize={12} width={100} />
                      <Tooltip />
                      <Bar dataKey="callCount" fill="#1e3a5f" radius={[0, 4, 4, 0]} />
                    </BarChart>
                  </ResponsiveContainer>
                )}
              </CardContent>
            </Card>
          </div>
        )}
      </AdminShell>
    </AdminGuard>
  );
}
