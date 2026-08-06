'use client';

import { useEffect, useMemo, useState } from 'react';
import {
  collection,
  onSnapshot,
  doc,
  updateDoc,
  deleteDoc,
  orderBy,
  query,
} from 'firebase/firestore';
import { getDb, FamilyGroup, FamilyMember, User, formatGroupRosterCount, getFamilyMemberRole, GROUP_ROLE_LABELS } from '@familyline/shared';
import { Search, Archive, Trash2, Users } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Input } from '@/components/ui/input';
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
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { logAdminAction } from '@/lib/adminLog';
import { useAdminUser } from '@/hooks/useAdminUser';
import { useDebouncedValue } from '@/hooks/useDebouncedValue';
import { usePagination } from '@/hooks/usePagination';
import { useToast } from '@/components/providers/ToastProvider';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { EmptyState } from '@/components/admin/EmptyState';
import { Pagination } from '@/components/admin/Pagination';
import { TableSkeleton } from '@/components/admin/Skeletons';
import {
  normalizeGroup,
  normalizeFamilyMember,
  normalizeUser,
  safeLower,
  formatDate,
  getInitials,
  displayField,
} from '@/lib/normalize';

type StatusFilter = 'all' | 'active' | 'archived';

export default function GroupsPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [groups, setGroups] = useState<FamilyGroup[]>([]);
  const [groupMembers, setGroupMembers] = useState<FamilyMember[]>([]);
  const [usersMap, setUsersMap] = useState<Map<string, User>>(new Map());
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState<StatusFilter>('all');
  const [loading, setLoading] = useState(true);
  const [selectedGroup, setSelectedGroup] = useState<FamilyGroup | null>(null);
  const [confirmAction, setConfirmAction] = useState<{
    type: 'archive' | 'delete';
    group: FamilyGroup;
  } | null>(null);
  const [actionLoading, setActionLoading] = useState(false);

  const debouncedSearch = useDebouncedValue(search);

  useEffect(() => {
    const unsubs = [
      onSnapshot(query(collection(getDb(), 'familyGroups'), orderBy('createdAt', 'desc')), (snap) => {
        setGroups(snap.docs.map((d) => normalizeGroup(d.id, d.data() as Record<string, unknown>)));
        setLoading(false);
      }),
      onSnapshot(collection(getDb(), 'users'), (snap) => {
        const map = new Map<string, User>();
        snap.docs.forEach((d) => map.set(d.id, normalizeUser(d.id, d.data() as Record<string, unknown>)));
        setUsersMap(map);
      }),
      onSnapshot(collection(getDb(), 'familyMembers'), (snap) => {
        setGroupMembers(
          snap.docs.map((d) => normalizeFamilyMember(d.id, d.data() as Record<string, unknown>))
        );
      }),
    ];
    return () => unsubs.forEach((u) => u());
  }, []);

  const filtered = useMemo(() => {
    const q = safeLower(debouncedSearch);
    return groups.filter((g) => {
      const matchesSearch = safeLower(g.name).includes(q);
      const matchesStatus =
        statusFilter === 'all' ||
        (statusFilter === 'archived' && g.archived) ||
        (statusFilter === 'active' && !g.archived);
      return matchesSearch && matchesStatus;
    });
  }, [groups, debouncedSearch, statusFilter]);

  const { page, setPage, totalPages, paginatedItems, resetPage, pageSize, totalItems } =
    usePagination(filtered);

  useEffect(() => {
    resetPage();
  }, [debouncedSearch, statusFilter, resetPage]);

  const getAdminName = (group: FamilyGroup) => {
    const userName = usersMap.get(group.adminUid)?.displayName?.trim();
    if (userName) return userName;

    const adminMember = groupMembers.find(
      (member) =>
        member.groupId === group.id &&
        getFamilyMemberRole(member, group.adminUid) === 'admin'
    );
    return displayField(adminMember?.displayName);
  };

  const getGroupMembers = (groupId: string, adminUid: string) =>
    groupMembers
      .filter((member) => member.groupId === groupId)
      .sort((a, b) => {
        const roleA = getFamilyMemberRole(a, adminUid);
        const roleB = getFamilyMemberRole(b, adminUid);
        if (roleA !== roleB) return roleA === 'admin' ? -1 : 1;
        return a.displayName.localeCompare(b.displayName);
      });

  const handleArchive = async (group: FamilyGroup) => {
    setActionLoading(true);
    try {
      await updateDoc(doc(getDb(), 'familyGroups', group.id), { archived: true });
      await logAdminAction(adminUid, adminName, 'archive_group', group.id, 'familyGroup', `Archived ${group.name}`);
      toast('Group archived successfully');
    } catch {
      toast('Failed to archive group', 'error');
    } finally {
      setActionLoading(false);
      setConfirmAction(null);
    }
  };

  const handleDelete = async (group: FamilyGroup) => {
    setActionLoading(true);
    try {
      await deleteDoc(doc(getDb(), 'familyGroups', group.id));
      await logAdminAction(adminUid, adminName, 'delete_group', group.id, 'familyGroup', `Deleted ${group.name}`);
      toast('Group deleted successfully');
    } catch {
      toast('Failed to delete group', 'error');
    } finally {
      setActionLoading(false);
      setConfirmAction(null);
    }
  };

  const selectedGroupMembers = selectedGroup
    ? getGroupMembers(selectedGroup.id, selectedGroup.adminUid)
    : [];

  return (
    <AdminGuard>
      <AdminShell title="Family Groups">
        <div className="mb-6 flex flex-col gap-4 sm:flex-row sm:items-center">
          <div className="relative max-w-sm flex-1">
            <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
            <Input
              placeholder="Search groups..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="pl-10"
            />
          </div>
          <select
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value as StatusFilter)}
            className="h-10 rounded-md border border-input bg-background px-3 text-sm"
          >
            <option value="all">All statuses</option>
            <option value="active">Active</option>
            <option value="archived">Archived</option>
          </select>
        </div>

        {loading ? (
          <TableSkeleton rows={8} cols={7} />
        ) : filtered.length === 0 ? (
          <EmptyState title="No groups found" description="Try adjusting your search or filters." icon={Users} />
        ) : (
          <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>People</TableHead>
                  <TableHead>Group Admin</TableHead>
                  <TableHead>Invite Code</TableHead>
                  <TableHead>Created</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {paginatedItems.map((group) => (
                  <TableRow key={group.id}>
                    <TableCell className="font-medium">{group.name}</TableCell>
                    <TableCell>{formatGroupRosterCount(group.memberUids)}</TableCell>
                    <TableCell className="font-medium">{getAdminName(group)}</TableCell>
                    <TableCell>
                      <code className="rounded bg-gray-100 px-2 py-1 text-xs">{group.inviteCode}</code>
                    </TableCell>
                    <TableCell>{formatDate(group.createdAt)}</TableCell>
                    <TableCell>
                      {group.archived ? (
                        <Badge variant="warning">Archived</Badge>
                      ) : (
                        <Badge variant="success">Active</Badge>
                      )}
                    </TableCell>
                    <TableCell className="text-right">
                      <div className="flex justify-end gap-2">
                        <Button variant="outline" size="sm" onClick={() => setSelectedGroup(group)}>
                          <Users className="h-4 w-4" />
                        </Button>
                        {!group.archived && (
                          <Button
                            variant="outline"
                            size="sm"
                            onClick={() => setConfirmAction({ type: 'archive', group })}
                          >
                            <Archive className="h-4 w-4" />
                          </Button>
                        )}
                        <Button
                          variant="destructive"
                          size="sm"
                          onClick={() => setConfirmAction({ type: 'delete', group })}
                        >
                          <Trash2 className="h-4 w-4" />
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

        <Dialog open={!!selectedGroup} onOpenChange={(open) => !open && setSelectedGroup(null)}>
          <DialogContent className="max-w-md">
            <DialogHeader>
              <DialogTitle>{selectedGroup?.name} — People</DialogTitle>
            </DialogHeader>
            {selectedGroupMembers.length === 0 ? (
              <p className="text-sm text-gray-500">No one in this group yet.</p>
            ) : (
              <ul className="max-h-80 space-y-3 overflow-y-auto">
                {selectedGroupMembers.map((member) => {
                  const role = getFamilyMemberRole(member, selectedGroup!.adminUid);
                  const user = usersMap.get(member.uid);
                  return (
                    <li key={member.id} className="flex items-center gap-3">
                      <div className="flex h-10 w-10 items-center justify-center rounded-full bg-blue-100 text-sm font-semibold text-blue-700">
                        {getInitials(member.displayName)}
                      </div>
                      <div className="flex-1">
                        <div className="flex items-center gap-2">
                          <p className="font-medium">{member.displayName}</p>
                          <Badge variant={role === 'admin' ? 'default' : 'secondary'}>
                            {GROUP_ROLE_LABELS[role]}
                          </Badge>
                        </div>
                        <p className="text-sm text-gray-500">
                          {displayField(user?.email || user?.phone)}
                          {member.relationshipPending
                            ? ' · Pending relationship'
                            : ` · ${member.relationship.replace('_', ' ')}`}
                        </p>
                      </div>
                    </li>
                  );
                })}
              </ul>
            )}
          </DialogContent>
        </Dialog>

        <ConfirmDialog
          open={!!confirmAction}
          title={confirmAction?.type === 'delete' ? 'Delete group?' : 'Archive group?'}
          description={
            confirmAction?.type === 'delete'
              ? `This will permanently delete "${confirmAction?.group.name}". This action cannot be undone.`
              : `Archive "${confirmAction?.group.name}"? People in this group will no longer be able to use it.`
          }
          confirmLabel={confirmAction?.type === 'delete' ? 'Delete' : 'Archive'}
          destructive
          loading={actionLoading}
          onConfirm={() => {
            if (!confirmAction) return;
            if (confirmAction.type === 'delete') handleDelete(confirmAction.group);
            else handleArchive(confirmAction.group);
          }}
          onCancel={() => setConfirmAction(null)}
        />
      </AdminShell>
    </AdminGuard>
  );
}
