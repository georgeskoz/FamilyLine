'use client';

import { useEffect, useMemo, useState } from 'react';
import { collection, onSnapshot, orderBy, query } from 'firebase/firestore';
import { getDb, ConnectRequest, respondToConnectRequest } from '@familyline/shared';
import { Check, X, Link2 } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { logAdminAction } from '@/lib/adminLog';
import { useAdminUser } from '@/hooks/useAdminUser';
import { usePagination } from '@/hooks/usePagination';
import { useToast } from '@/components/providers/ToastProvider';
import { EmptyState } from '@/components/admin/EmptyState';
import { Pagination } from '@/components/admin/Pagination';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { normalizeConnectRequest, formatDate, displayField } from '@/lib/normalize';

type StatusFilter = 'all' | 'pending' | 'accepted' | 'rejected';

export default function ConnectionsPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [requests, setRequests] = useState<ConnectRequest[]>([]);
  const [statusFilter, setStatusFilter] = useState<StatusFilter>('all');
  const [loading, setLoading] = useState(true);
  const [actionLoading, setActionLoading] = useState<string | null>(null);

  useEffect(() => {
    return onSnapshot(
      query(collection(getDb(), 'connectRequests'), orderBy('createdAt', 'desc')),
      (snap) => {
        setRequests(
          snap.docs.map((d) => normalizeConnectRequest(d.id, d.data() as Record<string, unknown>))
        );
        setLoading(false);
      }
    );
  }, []);

  const filtered = useMemo(() => {
    if (statusFilter === 'all') return requests;
    return requests.filter((r) => r.status === statusFilter);
  }, [requests, statusFilter]);

  const { page, setPage, totalPages, paginatedItems, resetPage, pageSize, totalItems } =
    usePagination(filtered);

  useEffect(() => {
    resetPage();
  }, [statusFilter, resetPage]);

  const handleAction = async (request: ConnectRequest, action: 'accepted' | 'rejected') => {
    setActionLoading(request.id);
    try {
      await respondToConnectRequest(request, action, adminUid);

      await logAdminAction(
        adminUid,
        adminName,
        `${action}_connection`,
        request.id,
        'connectRequest',
        `${action} connection between ${request.fromGroupName} and ${request.toGroupName}`
      );
      toast(action === 'accepted' ? 'Connection approved' : 'Connection rejected');
    } catch {
      toast('Failed to update connection', 'error');
    } finally {
      setActionLoading(null);
    }
  };

  const statusBadge = (status: string) => {
    switch (status) {
      case 'pending':
        return <Badge variant="warning">Pending</Badge>;
      case 'accepted':
        return <Badge variant="success">Accepted</Badge>;
      case 'rejected':
        return <Badge variant="destructive">Rejected</Badge>;
      default:
        return <Badge variant="secondary">{status}</Badge>;
    }
  };

  return (
    <AdminGuard>
      <AdminShell title="Connections">
        <div className="mb-6">
          <select
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value as StatusFilter)}
            className="h-10 rounded-md border border-input bg-background px-3 text-sm"
          >
            <option value="all">All statuses</option>
            <option value="pending">Pending</option>
            <option value="accepted">Accepted</option>
            <option value="rejected">Rejected</option>
          </select>
        </div>

        {loading ? (
          <TableSkeleton rows={6} cols={7} />
        ) : filtered.length === 0 ? (
          <EmptyState
            title={statusFilter === 'pending' ? 'No pending requests' : 'No connections found'}
            description={
              statusFilter === 'pending'
                ? 'All connection requests have been reviewed.'
                : 'Try changing the status filter.'
            }
            icon={Link2}
          />
        ) : (
          <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>From Group</TableHead>
                  <TableHead>To Group</TableHead>
                  <TableHead>Invite Code Used</TableHead>
                  <TableHead>Requested By</TableHead>
                  <TableHead>Date</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {paginatedItems.map((request) => (
                  <TableRow key={request.id}>
                    <TableCell>
                      <p className="font-medium">{request.fromGroupName}</p>
                      <p className="text-xs text-muted-foreground">Sending family</p>
                    </TableCell>
                    <TableCell>
                      <p className="font-medium">{request.toGroupName}</p>
                      <p className="text-xs text-muted-foreground">Target family</p>
                    </TableCell>
                    <TableCell>
                      <code className="rounded bg-gray-100 px-2 py-1 text-xs">
                        {displayField(request.targetInviteCode)}
                      </code>
                    </TableCell>
                    <TableCell>{displayField(request.requestedByName)}</TableCell>
                    <TableCell>{formatDate(request.createdAt)}</TableCell>
                    <TableCell>{statusBadge(request.status)}</TableCell>
                    <TableCell className="text-right">
                      {request.status === 'pending' ? (
                        <div className="flex justify-end gap-2">
                          <Button
                            variant="outline"
                            size="sm"
                            disabled={actionLoading === request.id}
                            onClick={() => handleAction(request, 'accepted')}
                          >
                            <Check className="mr-1 h-4 w-4 text-green-600" />
                            Approve
                          </Button>
                          <Button
                            variant="outline"
                            size="sm"
                            disabled={actionLoading === request.id}
                            onClick={() => handleAction(request, 'rejected')}
                          >
                            <X className="mr-1 h-4 w-4 text-red-600" />
                            Reject
                          </Button>
                        </div>
                      ) : (
                        '—'
                      )}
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
      </AdminShell>
    </AdminGuard>
  );
}
