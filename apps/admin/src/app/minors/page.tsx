'use client';

import { useState } from 'react';
import {
  approveMinorJoinRequest,
  calcAge,
  MinorJoinRequest,
  rejectMinorJoinRequest,
} from '@familyline/shared';
import { Baby } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { Column, DataList } from '@/components/admin/DataList';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { useAdminAction } from '@/hooks/useAdminAction';
import { useChildRequests } from '@/hooks/useAdminData';
import { formatDate } from '@/lib/normalize';

const childColumns: Column<MinorJoinRequest>[] = [
  {
    label: 'Child',
    cell: (r) => (
      <>
        <span className="font-medium">{r.userName}</span>
        <span className="block break-all text-sm text-gray-500">{r.userEmail}</span>
      </>
    ),
  },
  { label: 'Age', cell: (r) => calcAge(r.dateOfBirth ?? '') ?? 'Not given' },
  { label: 'Family', cell: (r) => r.groupName },
  { label: 'Asked on', cell: (r) => formatDate(r.requestedAt) },
];

export default function MinorsPage() {
  const requests = useChildRequests();
  const { busy, run } = useAdminAction();
  const [review, setReview] = useState<{ request: MinorJoinRequest; approve: boolean } | null>(
    null
  );
  const [notes, setNotes] = useState('');

  const newestFirst = [...(requests.data ?? [])].sort((a, b) => b.requestedAt - a.requestedAt);
  const waiting = newestFirst.filter((r) => r.status === 'pending');
  const decided = newestFirst.filter((r) => r.status !== 'pending');

  const close = () => {
    setReview(null);
    setNotes('');
  };

  const confirm = async () => {
    if (!review) return;
    const { request, approve } = review;
    await run({
      work: (adminUid) =>
        approve
          ? approveMinorJoinRequest(request, adminUid, notes.trim())
          : rejectMinorJoinRequest(request.id, adminUid, notes.trim()),
      success: approve ? `${request.userName} is now in ${request.groupName}` : 'Request declined',
      failure: 'That didn’t work. Please try again.',
      action: approve ? 'approved_minor_request' : 'rejected_minor_request',
      targetType: 'minorJoinRequest',
      targetId: request.id,
      details: approve
        ? `Let ${request.userName} join ${request.groupName}`
        : `Declined ${request.userName} joining ${request.groupName}`,
      notes: notes.trim(),
    });
    close();
  };

  const ask = (request: MinorJoinRequest, approve: boolean) => {
    setNotes('');
    setReview({ request, approve });
  };

  return (
    <AdminGuard>
      <AdminShell
        title="Children waiting to join"
        intro="Children can’t join a family until you say yes. Check with the family before you approve."
      >
        <DataState sources={[requests]} skeleton={<TableSkeleton rows={6} cols={5} />}>
          <div className="space-y-8">
            {waiting.length === 0 ? (
              <EmptyState title="No children are waiting" icon={Baby} />
            ) : (
              <DataList
                items={waiting}
                itemKey={(r) => r.id}
                columns={childColumns}
                actions={(r) => (
                  <>
                    <Button size="sm" onClick={() => ask(r, true)}>
                      Approve
                    </Button>
                    <Button variant="outline" size="sm" onClick={() => ask(r, false)}>
                      Decline
                    </Button>
                  </>
                )}
              />
            )}
            {decided.length > 0 && (
              <section>
                <h2 className="mb-3 text-lg font-semibold text-gray-900">Past decisions</h2>
                <DataList
                  items={decided}
                  itemKey={(r) => r.id}
                  columns={[
                    ...childColumns,
                    {
                      label: 'Decision',
                      cell: (r) => (
                        <>
                          <Badge variant={r.status === 'approved' ? 'success' : 'secondary'}>
                            {r.status === 'approved' ? 'Approved' : 'Declined'}
                          </Badge>
                          {!!r.reviewedAt && (
                            <span className="mt-1 block text-xs text-gray-500">
                              {formatDate(r.reviewedAt)}
                            </span>
                          )}
                        </>
                      ),
                    },
                    { label: 'Notes', cell: (r) => r.notes || '—' },
                  ]}
                />
              </section>
            )}
          </div>
        </DataState>

        <ConfirmDialog
          open={!!review}
          title={review?.approve ? 'Let this child join?' : 'Decline this request?'}
          description={
            review?.approve
              ? `${review.request.userName} will be able to call, message and see photos in ${review.request.groupName}.`
              : `${review?.request.userName ?? ''} will not join ${review?.request.groupName ?? ''}. They can ask again.`
          }
          confirmLabel={review?.approve ? 'Approve' : 'Decline'}
          loading={busy}
          onConfirm={confirm}
          onCancel={close}
        >
          <label htmlFor="notes" className="mb-1 block text-sm font-medium">
            Notes (optional)
          </label>
          <textarea
            id="notes"
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            className="w-full rounded-md border border-input px-3 py-2 text-sm"
            rows={3}
            placeholder="For example: spoke to the mother"
          />
        </ConfirmDialog>
      </AdminShell>
    </AdminGuard>
  );
}
