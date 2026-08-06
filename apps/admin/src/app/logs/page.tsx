'use client';

import { useEffect, useMemo, useState } from 'react';
import { collection, onSnapshot, orderBy, query, limit } from 'firebase/firestore';
import { getDb, AdminLog, CallSession } from '@familyline/shared';
import { Search, ScrollText, Users } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Input } from '@/components/ui/input';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { useDebouncedValue } from '@/hooks/useDebouncedValue';
import { usePagination } from '@/hooks/usePagination';
import { EmptyState } from '@/components/admin/EmptyState';
import { Pagination } from '@/components/admin/Pagination';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { safeLower, formatDateTime, displayField } from '@/lib/normalize';

type LogView = 'admin' | 'family_calls';

export default function LogsPage() {
  const [logs, setLogs] = useState<AdminLog[]>([]);
  const [familyCallAttempts, setFamilyCallAttempts] = useState<CallSession[]>([]);
  const [search, setSearch] = useState('');
  const [targetFilter, setTargetFilter] = useState('all');
  const [view, setView] = useState<LogView>('admin');
  const [loading, setLoading] = useState(true);

  const debouncedSearch = useDebouncedValue(search);

  useEffect(() => {
    const unsubLogs = onSnapshot(
      query(collection(getDb(), 'adminLogs'), orderBy('timestamp', 'desc')),
      (snap) => {
        setLogs(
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
        setLoading(false);
      }
    );

    const unsubCalls = onSnapshot(
      query(collection(getDb(), 'callSessions'), orderBy('startedAt', 'desc'), limit(200)),
      (snap) => {
        setFamilyCallAttempts(
          snap.docs
            .map((d) => {
              const data = d.data();
              return {
                id: d.id,
                queueSessionId: data.queueSessionId ? String(data.queueSessionId) : undefined,
                groupId: String(data.groupId ?? ''),
                callerUid: String(data.callerUid ?? ''),
                callerName: String(data.callerName ?? ''),
                receiverUid: data.receiverUid ? String(data.receiverUid) : undefined,
                receiverName: data.receiverName ? String(data.receiverName) : undefined,
                receiverUids: Array.isArray(data.receiverUids) ? data.receiverUids : [],
                type: data.type ?? 'voice',
                status: data.status ?? 'ended',
                startedAt: Number(data.startedAt ?? 0),
                endedAt: data.endedAt != null ? Number(data.endedAt) : null,
                answeredAt: data.answeredAt != null ? Number(data.answeredAt) : null,
                sequentialFamilyCall: Boolean(data.sequentialFamilyCall),
              } as CallSession;
            })
            .filter((c) => Boolean(c.queueSessionId || c.sequentialFamilyCall))
        );
      },
      () => setFamilyCallAttempts([])
    );

    return () => {
      unsubLogs();
      unsubCalls();
    };
  }, []);

  const targetTypes = useMemo(() => {
    const types = new Set(logs.map((l) => l.targetType).filter(Boolean));
    return Array.from(types).sort();
  }, [logs]);

  const filtered = useMemo(() => {
    const q = safeLower(debouncedSearch);
    return logs.filter((log) => {
      const matchesSearch =
        safeLower(log.adminName).includes(q) ||
        safeLower(log.action).includes(q) ||
        safeLower(log.details).includes(q);
      const matchesTarget = targetFilter === 'all' || log.targetType === targetFilter;
      return matchesSearch && matchesTarget;
    });
  }, [logs, debouncedSearch, targetFilter]);

  const filteredFamilyCalls = useMemo(() => {
    const q = safeLower(debouncedSearch);
    return familyCallAttempts.filter((call) => {
      if (!q) return true;
      return (
        safeLower(call.callerName).includes(q) ||
        safeLower(call.receiverName).includes(q) ||
        safeLower(call.queueSessionId).includes(q) ||
        safeLower(call.status).includes(q)
      );
    });
  }, [familyCallAttempts, debouncedSearch]);

  const adminPagination = usePagination(filtered);
  const familyPagination = usePagination(filteredFamilyCalls);

  useEffect(() => {
    adminPagination.resetPage();
    familyPagination.resetPage();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [debouncedSearch, targetFilter, view]);

  return (
    <AdminGuard>
      <AdminShell title="Admin Logs">
        <div className="mb-4 flex gap-2">
          <button
            type="button"
            onClick={() => setView('admin')}
            className={`rounded-md px-3 py-2 text-sm font-medium ${
              view === 'admin' ? 'bg-slate-900 text-white' : 'bg-white border text-slate-700'
            }`}
          >
            Admin Actions
          </button>
          <button
            type="button"
            onClick={() => setView('family_calls')}
            className={`inline-flex items-center gap-2 rounded-md px-3 py-2 text-sm font-medium ${
              view === 'family_calls' ? 'bg-slate-900 text-white' : 'bg-white border text-slate-700'
            }`}
          >
            <Users className="h-4 w-4" />
            Family Calls
          </button>
        </div>

        <div className="mb-6 flex flex-col gap-4 sm:flex-row sm:items-center">
          <div className="relative max-w-sm flex-1">
            <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
            <Input
              placeholder={
                view === 'admin'
                  ? 'Search by admin or action...'
                  : 'Search family calls by caller or status...'
              }
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="pl-10"
            />
          </div>
          {view === 'admin' && (
            <select
              value={targetFilter}
              onChange={(e) => setTargetFilter(e.target.value)}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            >
              <option value="all">All target types</option>
              {targetTypes.map((t) => (
                <option key={t} value={t}>
                  {t}
                </option>
              ))}
            </select>
          )}
        </div>

        {loading ? (
          <TableSkeleton rows={8} cols={6} />
        ) : view === 'admin' ? (
          filtered.length === 0 ? (
            <EmptyState
              title="No logs found"
              description="Admin actions will appear here."
              icon={ScrollText}
            />
          ) : (
            <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Admin</TableHead>
                    <TableHead>Action</TableHead>
                    <TableHead>Target Type</TableHead>
                    <TableHead>Target ID</TableHead>
                    <TableHead>Timestamp</TableHead>
                    <TableHead>Notes</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                {adminPagination.paginatedItems.map((log) => (
                  <TableRow key={log.id}>
                    <TableCell>{log.adminName}</TableCell>
                    <TableCell>
                      <code className="rounded bg-gray-100 px-2 py-1 text-xs">{log.action}</code>
                    </TableCell>
                    <TableCell>{log.targetType}</TableCell>
                    <TableCell className="font-mono text-xs">{log.targetId.slice(0, 12)}…</TableCell>
                    <TableCell className="whitespace-nowrap text-sm">
                      {formatDateTime(log.timestamp)}
                    </TableCell>
                    <TableCell className="max-w-xs truncate text-sm text-gray-500">
                      {log.notes || log.details || '—'}
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
            <Pagination
              page={adminPagination.page}
              totalPages={adminPagination.totalPages}
              totalItems={adminPagination.totalItems}
              pageSize={adminPagination.pageSize}
              onPageChange={adminPagination.setPage}
            />
            </div>
          )
        ) : filteredFamilyCalls.length === 0 ? (
          <EmptyState
            title="No family calls yet"
            description="Sequential family call attempts will appear here."
            icon={Users}
          />
        ) : (
          <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Tag</TableHead>
                  <TableHead>Caller</TableHead>
                  <TableHead>Receiver</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Type</TableHead>
                  <TableHead>Started</TableHead>
                  <TableHead>Queue ID</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {familyPagination.paginatedItems.map((call) => (
                  <TableRow key={call.id}>
                    <TableCell>
                      <span className="inline-flex rounded-full bg-orange-50 px-2 py-1 text-xs font-semibold text-orange-700">
                        Family Call
                      </span>
                    </TableCell>
                    <TableCell>{call.callerName}</TableCell>
                    <TableCell>{call.receiverName ?? call.receiverUid ?? '—'}</TableCell>
                    <TableCell>
                      <code className="rounded bg-gray-100 px-2 py-1 text-xs">{call.status}</code>
                    </TableCell>
                    <TableCell>{call.type}</TableCell>
                    <TableCell className="whitespace-nowrap text-sm">
                      {formatDateTime(call.startedAt)}
                    </TableCell>
                    <TableCell className="font-mono text-xs">
                      {(call.queueSessionId ?? '').slice(0, 16)}…
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
            <Pagination
              page={familyPagination.page}
              totalPages={familyPagination.totalPages}
              totalItems={familyPagination.totalItems}
              pageSize={familyPagination.pageSize}
              onPageChange={familyPagination.setPage}
            />
          </div>
        )}
      </AdminShell>
    </AdminGuard>
  );
}
