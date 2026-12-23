'use client';

import { useState } from 'react';
import { collection, limit, orderBy, query } from 'firebase/firestore';
import { getDb } from '@familyline/shared';
import { ScrollText, Search, Users } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { DataList } from '@/components/admin/DataList';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { useCollection } from '@/hooks/useCollection';
import {
  describeLog,
  displayField,
  formatDateTime,
  normalizeLog,
  safeLower,
} from '@/lib/normalize';

type View = 'actions' | 'calls';

const SUBJECTS: Record<string, string> = {
  user: 'People',
  familyGroup: 'Families',
  minorJoinRequest: 'Children',
  connectRequest: 'Linked families',
  moment: 'Flagged content',
  appConfig: 'Settings',
};

const normalizeCall = (id: string, data: Record<string, unknown>) => ({
  id,
  isFamilyCall: Boolean(data.queueSessionId || data.sequentialFamilyCall),
  callerName: displayField(data.callerName as string | undefined, 'Unknown'),
  receiverName: displayField(data.receiverName as string | undefined, 'Unknown'),
  type: data.type === 'video' ? 'Video' : 'Voice',
  result: callResult(String(data.status ?? ''), data.answeredAt != null),
  startedAt: Number(data.startedAt ?? 0),
});

function callResult(status: string, answered: boolean): string {
  switch (status) {
    case 'ringing':
      return 'Ringing';
    case 'active':
      return 'On the call';
    case 'skipped':
      return 'Skipped';
    default:
      return answered ? 'Answered' : 'No answer';
  }
}

export default function LogsPage() {
  const logs = useCollection(
    () => query(collection(getDb(), 'adminLogs'), orderBy('timestamp', 'desc')),
    normalizeLog
  );
  const calls = useCollection(
    () => query(collection(getDb(), 'callSessions'), orderBy('startedAt', 'desc'), limit(200)),
    normalizeCall
  );
  const [view, setView] = useState<View>('actions');
  const [search, setSearch] = useState('');
  const [subject, setSubject] = useState('all');

  const q = safeLower(search.trim());
  const shownLogs = (logs.data ?? []).filter(
    (log) =>
      (subject === 'all' || log.targetType === subject) &&
      [log.adminName, describeLog(log), log.notes].some((v) => safeLower(v).includes(q))
  );
  const shownCalls = (calls.data ?? []).filter(
    (call) =>
      call.isFamilyCall &&
      [call.callerName, call.receiverName, call.result].some((v) => safeLower(v).includes(q))
  );

  return (
    <AdminGuard>
      <AdminShell
        title="History"
        intro={
          view === 'actions'
            ? 'What was done in this admin panel, newest first.'
            : 'Times someone used “Call everyone”, with one line for each person who was rung.'
        }
      >
        <div className="mb-4 flex flex-wrap gap-2">
          <Button
            variant={view === 'actions' ? 'default' : 'outline'}
            aria-pressed={view === 'actions'}
            onClick={() => setView('actions')}
          >
            Admin actions
          </Button>
          <Button
            variant={view === 'calls' ? 'default' : 'outline'}
            aria-pressed={view === 'calls'}
            onClick={() => setView('calls')}
          >
            “Call everyone” calls
          </Button>
        </div>
        <DataState
          sources={[view === 'actions' ? logs : calls]}
          skeleton={<TableSkeleton rows={8} cols={4} />}
        >
          <div className="mb-6 flex flex-col gap-3 sm:flex-row sm:items-center">
            <div className="relative flex-1 sm:max-w-sm">
              <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
              <Input
                aria-label="Search history"
                placeholder="Search by name"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                className="pl-10"
              />
            </div>
            {view === 'actions' && (
              <select
                aria-label="About"
                value={subject}
                onChange={(e) => setSubject(e.target.value)}
                className="h-10 rounded-md border border-input bg-background px-3 text-sm"
              >
                <option value="all">About anything</option>
                {Object.entries(SUBJECTS).map(([value, label]) => (
                  <option key={value} value={value}>
                    {label}
                  </option>
                ))}
              </select>
            )}
          </div>

          {view === 'actions' ? (
            shownLogs.length === 0 ? (
              <EmptyState title="Nothing to show" icon={ScrollText} />
            ) : (
              <DataList
                key={`${subject}-${search}`}
                items={shownLogs}
                itemKey={(log) => log.id}
                columns={[
                  {
                    label: 'What happened',
                    cell: (log) => <span className="font-medium">{describeLog(log)}</span>,
                  },
                  { label: 'Done by', cell: (log) => log.adminName },
                  { label: 'When', cell: (log) => formatDateTime(log.timestamp) },
                  { label: 'Notes', cell: (log) => log.notes || '—' },
                ]}
              />
            )
          ) : shownCalls.length === 0 ? (
            <EmptyState title="No calls to show" icon={Users} />
          ) : (
            <DataList
              key={search}
              items={shownCalls}
              itemKey={(call) => call.id}
              columns={[
                {
                  label: 'Call',
                  cell: (call) => (
                    <span className="font-medium">
                      {call.callerName} rang {call.receiverName}
                    </span>
                  ),
                },
                { label: 'Result', cell: (call) => call.result },
                { label: 'Type', cell: (call) => call.type },
                { label: 'When', cell: (call) => formatDateTime(call.startedAt) },
              ]}
            />
          )}
        </DataState>
      </AdminShell>
    </AdminGuard>
  );
}
