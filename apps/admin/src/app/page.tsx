'use client';

import { useEffect, useState } from 'react';
import {
  collection,
  onSnapshot,
  query,
  where,
  orderBy,
  limit,
} from 'firebase/firestore';
import { getDb, AdminLog } from '@familyline/shared';
import { UsersRound, Users, Baby, ShieldAlert, Link2, Activity } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { StatCard } from '@/components/admin/StatCard';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { formatDateTime, displayField } from '@/lib/normalize';

export default function DashboardPage() {
  const [stats, setStats] = useState({
    totalGroups: 0,
    totalUsers: 0,
    pendingMinors: 0,
    flaggedContent: 0,
    activeConnections: 0,
  });
  const [recentLogs, setRecentLogs] = useState<AdminLog[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let db;
    try {
      db = getDb();
    } catch {
      setLoading(false);
      return;
    }

    const markReady = () => setLoading(false);
    const readyTimer = setTimeout(markReady, 2000);

    const onError = () => markReady();

    const unsubs = [
      onSnapshot(
        collection(db, 'familyGroups'),
        (snap) => {
          setStats((s) => ({ ...s, totalGroups: snap.size }));
          markReady();
        },
        onError
      ),
      onSnapshot(
        collection(db, 'users'),
        (snap) => {
          setStats((s) => ({ ...s, totalUsers: snap.size }));
          markReady();
        },
        onError
      ),
      onSnapshot(
        query(collection(db, 'minorJoinRequests'), where('status', '==', 'pending')),
        (snap) => {
          setStats((s) => ({ ...s, pendingMinors: snap.size }));
          markReady();
        },
        onError
      ),
      onSnapshot(
        query(collection(db, 'moments'), where('flagged', '==', true)),
        (snap) => {
          setStats((s) => ({ ...s, flaggedContent: snap.size }));
          markReady();
        },
        onError
      ),
      onSnapshot(
        query(collection(db, 'connectRequests'), where('status', '==', 'accepted')),
        (snap) => {
          setStats((s) => ({ ...s, activeConnections: snap.size }));
          markReady();
        },
        onError
      ),
      onSnapshot(
        query(collection(db, 'adminLogs'), orderBy('timestamp', 'desc'), limit(5)),
        (snap) => {
          setRecentLogs(
            snap.docs.map((d) => {
              const data = d.data();
              return {
                id: d.id,
                action: String(data.action ?? ''),
                adminUid: String(data.adminUid ?? ''),
                adminName: displayField(data.adminName as string | undefined, 'Admin'),
                targetId: String(data.targetId ?? ''),
                targetType: String(data.targetType ?? ''),
                details: String(data.details ?? ''),
                notes: String(data.notes ?? ''),
                timestamp: Number(data.timestamp ?? 0),
              };
            })
          );
          markReady();
        },
        () => {
          onSnapshot(collection(db, 'adminLogs'), (snap) => {
            const logs = snap.docs
              .map((d) => {
                const data = d.data();
                return {
                  id: d.id,
                  action: String(data.action ?? ''),
                  adminUid: String(data.adminUid ?? ''),
                  adminName: displayField(data.adminName as string | undefined, 'Admin'),
                  targetId: String(data.targetId ?? ''),
                  targetType: String(data.targetType ?? ''),
                  details: String(data.details ?? ''),
                  notes: String(data.notes ?? ''),
                  timestamp: Number(data.timestamp ?? 0),
                };
              })
              .sort((a, b) => b.timestamp - a.timestamp)
              .slice(0, 5);
            setRecentLogs(logs);
            markReady();
          }, onError);
        }
      ),
    ];

    return () => {
      clearTimeout(readyTimer);
      unsubs.forEach((u) => u());
    };
  }, []);

  return (
    <AdminGuard>
      <AdminShell title="Dashboard">
        {loading ? (
          <CardSkeletonGrid count={6} />
        ) : (
          <div className="space-y-8">
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
              <StatCard label="Total Family Groups" value={stats.totalGroups} icon={UsersRound} accent="blue" />
              <StatCard label="Total Users" value={stats.totalUsers} icon={Users} accent="green" />
              <StatCard label="Pending Minor Requests" value={stats.pendingMinors} icon={Baby} accent="orange" />
              <StatCard label="Flagged Content" value={stats.flaggedContent} icon={ShieldAlert} accent="red" />
              <StatCard label="Active Connections" value={stats.activeConnections} icon={Link2} accent="purple" />
              <StatCard
                label="Moderation Queue"
                value={stats.flaggedContent}
                icon={Activity}
                accent="pink"
              />
            </div>

            <div className="rounded-xl border bg-white shadow-sm">
              <div className="border-b px-6 py-4">
                <h2 className="text-lg font-semibold text-gray-900">Recent Admin Actions</h2>
              </div>
              {recentLogs.length === 0 ? (
                <p className="px-6 py-8 text-sm text-gray-500">No admin actions logged yet.</p>
              ) : (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Admin</TableHead>
                      <TableHead>Action</TableHead>
                      <TableHead>Target</TableHead>
                      <TableHead>Timestamp</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {recentLogs.map((log) => (
                      <TableRow key={log.id}>
                        <TableCell>{log.adminName}</TableCell>
                        <TableCell>
                          <code className="rounded bg-gray-100 px-2 py-1 text-xs">{log.action}</code>
                        </TableCell>
                        <TableCell className="text-sm text-gray-500">
                          {log.targetType}/{log.targetId.slice(0, 8)}…
                        </TableCell>
                        <TableCell className="text-sm">{formatDateTime(log.timestamp)}</TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )}
            </div>
          </div>
        )}
      </AdminShell>
    </AdminGuard>
  );
}
