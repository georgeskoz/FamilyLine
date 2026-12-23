'use client';

import { useState } from 'react';
import { ConnectRequest, respondToConnectRequest } from '@familyline/shared';
import { Link2 } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { DataList } from '@/components/admin/DataList';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { useAdminAction } from '@/hooks/useAdminAction';
import { useConnectRequests, useFamilies, useMemberships } from '@/hooks/useAdminData';
import { unlinkFamilies } from '@/lib/adminActions';
import { ownPeople, peopleCount } from '@/lib/families';
import { formatDate } from '@/lib/normalize';

type Filter = 'all' | 'pending' | 'accepted' | 'rejected';
type Choice = 'link' | 'decline' | 'unlink';

const STATUS: Record<string, { label: string; variant: 'warning' | 'success' | 'secondary' }> = {
  pending: { label: 'Waiting for you', variant: 'warning' },
  accepted: { label: 'Linked', variant: 'success' },
  rejected: { label: 'Declined', variant: 'secondary' },
};

export default function ConnectionsPage() {
  const requests = useConnectRequests();
  const families = useFamilies();
  const memberships = useMemberships();
  const { busy, run } = useAdminAction();
  const [filter, setFilter] = useState<Filter>('all');
  const [choice, setChoice] = useState<{ type: Choice; request: ConnectRequest } | null>(null);

  const shown = (requests.data ?? [])
    .filter((r) => filter === 'all' || r.status === filter)
    .sort(
      (a, b) =>
        Number(b.status === 'pending') - Number(a.status === 'pending') || b.createdAt - a.createdAt
    );

  const size = (groupId: string) => {
    const family = families.data?.find((f) => f.id === groupId);
    return family ? ownPeople(family, memberships.data ?? []).size : 0;
  };

  const confirm = async () => {
    if (!choice) return;
    const { type, request: r } = choice;
    const both = `${r.fromGroupName} and ${r.toGroupName}`;
    const target = { targetType: 'connectRequest', targetId: r.id };
    const failure = 'That didn’t work. Please try again.';
    if (type === 'unlink') {
      await run({
        ...target,
        work: () => unlinkFamilies(r.fromGroupId, r.toGroupId),
        success: 'The families are no longer linked',
        failure,
        action: 'unlinked_families',
        details: `Unlinked ${both}`,
      });
    } else {
      const status = type === 'link' ? 'accepted' : 'rejected';
      await run({
        ...target,
        work: (adminUid) => respondToConnectRequest(r, status, adminUid),
        success: type === 'link' ? 'The families are now linked' : 'Request declined',
        failure,
        action: `${status}_connection`,
        details: `${type === 'link' ? 'Linked' : 'Declined to link'} ${both}`,
      });
    }
    setChoice(null);
  };

  const dialog = (() => {
    if (!choice) return { title: '', description: '', confirmLabel: '' };
    const { fromGroupId, fromGroupName: from, toGroupId, toGroupName: to } = choice.request;
    switch (choice.type) {
      case 'link':
        return {
          title: 'Link these two families?',
          description: `${from} (${peopleCount(size(fromGroupId))}) and ${to} (${peopleCount(
            size(toGroupId)
          )}) will see each other’s people, photos, videos and family news, including what was shared before. You can unlink them later.`,
          confirmLabel: 'Link families',
        };
      case 'decline':
        return {
          title: 'Decline this request?',
          description: `${from} and ${to} will stay separate. They can ask again.`,
          confirmLabel: 'Decline',
        };
      case 'unlink':
        return {
          title: 'Unlink these two families?',
          description: `People in ${from} and ${to} will no longer see each other’s family. Nothing they shared is deleted, and they can ask to link again.`,
          confirmLabel: 'Unlink families',
        };
    }
  })();

  return (
    <AdminGuard>
      <AdminShell
        title="Linked families"
        intro="When two families want to share with each other, you approve it here."
      >
        <DataState
          sources={[requests, families, memberships]}
          skeleton={<TableSkeleton rows={6} cols={5} />}
        >
          <select
            aria-label="Show"
            value={filter}
            onChange={(e) => setFilter(e.target.value as Filter)}
            className="mb-6 h-10 rounded-md border border-input bg-background px-3 text-sm"
          >
            <option value="all">Show all</option>
            <option value="pending">Waiting for you</option>
            <option value="accepted">Linked</option>
            <option value="rejected">Declined or unlinked</option>
          </select>
          {shown.length === 0 ? (
            <EmptyState
              title={filter === 'pending' ? 'Nothing is waiting' : 'Nothing to show'}
              description="Requests appear here when one family asks to link with another."
              icon={Link2}
            />
          ) : (
            <DataList
              key={filter}
              items={shown}
              itemKey={(r) => r.id}
              columns={[
                {
                  label: 'Families',
                  cell: (r) => (
                    <span className="font-medium">
                      {r.fromGroupName} and {r.toGroupName}
                    </span>
                  ),
                },
                {
                  label: 'Asked by',
                  cell: (r) => (
                    <>
                      {r.requestedByName}
                      <span className="block text-xs text-gray-500">{r.fromGroupName}</span>
                    </>
                  ),
                },
                { label: 'Date', cell: (r) => formatDate(r.createdAt) },
                {
                  label: 'Status',
                  cell: (r) => (
                    <Badge variant={STATUS[r.status]?.variant ?? 'secondary'}>
                      {r.disconnectedAt ? 'Unlinked' : (STATUS[r.status]?.label ?? r.status)}
                    </Badge>
                  ),
                },
              ]}
              actions={(r) =>
                r.status === 'pending' ? (
                  <>
                    <Button size="sm" onClick={() => setChoice({ type: 'link', request: r })}>
                      Link families
                    </Button>
                    <Button
                      variant="outline"
                      size="sm"
                      onClick={() => setChoice({ type: 'decline', request: r })}
                    >
                      Decline
                    </Button>
                  </>
                ) : r.status === 'accepted' ? (
                  <Button
                    variant="outline"
                    size="sm"
                    onClick={() => setChoice({ type: 'unlink', request: r })}
                  >
                    Unlink
                  </Button>
                ) : null
              }
            />
          )}
        </DataState>
        <ConfirmDialog
          open={!!choice}
          {...dialog}
          destructive={choice?.type === 'unlink'}
          loading={busy}
          onConfirm={confirm}
          onCancel={() => setChoice(null)}
        />
      </AdminShell>
    </AdminGuard>
  );
}
