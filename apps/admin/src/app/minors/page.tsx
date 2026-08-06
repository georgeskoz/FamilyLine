'use client';

import { useEffect, useMemo, useState } from 'react';
import {
  collection,
  onSnapshot,
  orderBy,
  query,
} from 'firebase/firestore';
import {
  getDb,
  MinorJoinRequest,
  approveMinorJoinRequest,
  rejectMinorJoinRequest,
} from '@familyline/shared';
import { Baby, Check, X } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { logAdminAction } from '@/lib/adminLog';
import { useAdminUser } from '@/hooks/useAdminUser';
import { usePagination } from '@/hooks/usePagination';
import { useToast } from '@/components/providers/ToastProvider';
import { EmptyState } from '@/components/admin/EmptyState';
import { Pagination } from '@/components/admin/Pagination';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { normalizeMinorRequest, formatDate, calcAge } from '@/lib/normalize';

export default function MinorsPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [requests, setRequests] = useState<MinorJoinRequest[]>([]);
  const [loading, setLoading] = useState(true);
  const [reviewTarget, setReviewTarget] = useState<{
    request: MinorJoinRequest;
    action: 'approved' | 'rejected';
  } | null>(null);
  const [notes, setNotes] = useState('');
  const [actionLoading, setActionLoading] = useState(false);

  useEffect(() => {
    return onSnapshot(
      query(collection(getDb(), 'minorJoinRequests'), orderBy('requestedAt', 'desc')),
      (snap) => {
        setRequests(
          snap.docs.map((d) => normalizeMinorRequest(d.id, d.data() as Record<string, unknown>))
        );
        setLoading(false);
      },
      () => {
        onSnapshot(collection(getDb(), 'minorJoinRequests'), (snap) => {
          setRequests(
            snap.docs.map((d) => normalizeMinorRequest(d.id, d.data() as Record<string, unknown>))
          );
          setLoading(false);
        });
      }
    );
  }, []);

  const pending = useMemo(() => requests.filter((r) => r.status === 'pending'), [requests]);

  const { page, setPage, totalPages, paginatedItems, pageSize, totalItems } = usePagination(pending);

  const handleReview = async () => {
    if (!reviewTarget) return;
    setActionLoading(true);
    const { request, action } = reviewTarget;
    try {
      if (action === 'approved') {
        await approveMinorJoinRequest(request, adminUid, notes.trim());
      } else {
        await rejectMinorJoinRequest(request.id, adminUid, notes.trim());
      }
      await logAdminAction(
        adminUid,
        adminName,
        `${action}_minor_request`,
        request.id,
        'minorJoinRequest',
        `${action} minor join request for ${request.userName}`,
        notes.trim()
      );
      toast(action === 'approved' ? 'Request approved and user added to group' : 'Request rejected');
    } catch (err) {
      toast(err instanceof Error ? err.message : 'Failed to update request', 'error');
    } finally {
      setActionLoading(false);
      setReviewTarget(null);
      setNotes('');
    }
  };

  return (
    <AdminGuard>
      <AdminShell title="Minor Join Requests">
        {loading ? (
          <TableSkeleton rows={6} cols={7} />
        ) : pending.length === 0 ? (
          <EmptyState
            title="No pending requests"
            description="All minor join requests have been reviewed."
            icon={Baby}
          />
        ) : (
          <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>User Name</TableHead>
                  <TableHead>Email</TableHead>
                  <TableHead>Date of Birth</TableHead>
                  <TableHead>Age</TableHead>
                  <TableHead>Requested Group</TableHead>
                  <TableHead>Requested At</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {paginatedItems.map((request) => (
                  <TableRow key={request.id}>
                    <TableCell className="font-medium">{request.userName}</TableCell>
                    <TableCell>{request.userEmail}</TableCell>
                    <TableCell>{request.dateOfBirth || '—'}</TableCell>
                    <TableCell>
                      {calcAge(request.dateOfBirth ?? '') ?? '—'}
                    </TableCell>
                    <TableCell>{request.groupName}</TableCell>
                    <TableCell>{formatDate(request.requestedAt)}</TableCell>
                    <TableCell className="text-right">
                      <div className="flex justify-end gap-2">
                        <Button
                          variant="outline"
                          size="sm"
                          onClick={() => {
                            setReviewTarget({ request, action: 'approved' });
                            setNotes('');
                          }}
                        >
                          <Check className="h-4 w-4 text-green-600" />
                        </Button>
                        <Button
                          variant="outline"
                          size="sm"
                          onClick={() => {
                            setReviewTarget({ request, action: 'rejected' });
                            setNotes('');
                          }}
                        >
                          <X className="h-4 w-4 text-red-600" />
                        </Button>
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
            <Pagination
              page={page}
              totalPages={totalPages}
              totalItems={totalItems}
              pageSize={pageSize}
              onPageChange={setPage}
            />
          </div>
        )}

        <Dialog
          open={!!reviewTarget}
          onOpenChange={(open) => {
            if (!open) {
              setReviewTarget(null);
              setNotes('');
            }
          }}
        >
          <DialogContent>
            <DialogHeader>
              <DialogTitle>
                {reviewTarget?.action === 'approved' ? 'Approve' : 'Reject'} Request
              </DialogTitle>
            </DialogHeader>
            <p className="text-sm text-gray-600">
              {reviewTarget?.action === 'approved'
                ? `Approve ${reviewTarget.request.userName} joining ${reviewTarget.request.groupName}?`
                : `Reject ${reviewTarget?.request.userName}'s request?`}
            </p>
            <div>
              <label className="mb-1 block text-sm font-medium">Notes (optional)</label>
              <textarea
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                className="w-full rounded-md border border-input px-3 py-2 text-sm"
                rows={3}
                placeholder="Add review notes..."
              />
            </div>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setReviewTarget(null)}>
                Cancel
              </Button>
              <Button
                variant={reviewTarget?.action === 'rejected' ? 'destructive' : 'default'}
                disabled={actionLoading}
                onClick={handleReview}
              >
                {actionLoading ? 'Saving...' : reviewTarget?.action === 'approved' ? 'Approve' : 'Reject'}
              </Button>
            </div>
          </DialogContent>
        </Dialog>
      </AdminShell>
    </AdminGuard>
  );
}
