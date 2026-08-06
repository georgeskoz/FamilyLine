'use client';

import { useEffect, useMemo, useState } from 'react';
import { collection, onSnapshot, doc, updateDoc, deleteDoc } from 'firebase/firestore';
import { getDb, User, FamilyGroup, UserRole, UserStatus } from '@familyline/shared';
import { Search, UserX, Eye, Trash2, UserPlus } from 'lucide-react';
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
  normalizeUser,
  normalizeGroup,
  safeLower,
  formatDate,
  calcAge,
  displayField,
} from '@/lib/normalize';
import { createUserAccount, getFirebaseAuthErrorMessage } from '@/lib/createUser';

interface UserWithGroups extends User {
  groupsCount: number;
}

const emptyAddUserForm = {
  displayName: '',
  email: '',
  phone: '',
  password: '',
  role: 'member' as UserRole,
  dateOfBirth: '',
  status: 'active' as UserStatus,
};

export default function UsersPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [users, setUsers] = useState<UserWithGroups[]>([]);
  const [search, setSearch] = useState('');
  const [roleFilter, setRoleFilter] = useState<'all' | UserRole>('all');
  const [statusFilter, setStatusFilter] = useState<'all' | UserStatus>('all');
  const [loading, setLoading] = useState(true);
  const [selectedUser, setSelectedUser] = useState<UserWithGroups | null>(null);
  const [confirmAction, setConfirmAction] = useState<{
    type: 'suspend' | 'remove';
    user: UserWithGroups;
  } | null>(null);
  const [actionLoading, setActionLoading] = useState(false);
  const [addUserOpen, setAddUserOpen] = useState(false);
  const [addUserForm, setAddUserForm] = useState(emptyAddUserForm);
  const [addUserLoading, setAddUserLoading] = useState(false);

  const debouncedSearch = useDebouncedValue(search);

  useEffect(() => {
    let groups: FamilyGroup[] = [];

    const unsubGroups = onSnapshot(collection(getDb(), 'familyGroups'), (snap) => {
      groups = snap.docs.map((d) => normalizeGroup(d.id, d.data() as Record<string, unknown>));
      setUsers((prev) =>
        prev.map((u) => ({
          ...u,
          groupsCount: groups.filter((g) => g.memberUids.includes(u.uid)).length,
        }))
      );
    });

    const unsubUsers = onSnapshot(collection(getDb(), 'users'), (snap) => {
      const userList = snap.docs.map((d) => {
        const user = normalizeUser(d.id, d.data() as Record<string, unknown>);
        const groupsCount = groups.filter((g) => g.memberUids.includes(user.uid)).length;
        return { ...user, groupsCount };
      });
      setUsers(userList);
      setLoading(false);
    });

    return () => {
      unsubGroups();
      unsubUsers();
    };
  }, []);

  const filtered = useMemo(() => {
    const q = safeLower(debouncedSearch);
    return users.filter((u) => {
      const matchesSearch =
        safeLower(u.displayName).includes(q) ||
        safeLower(u.email).includes(q) ||
        safeLower(u.phone).includes(q);
      const status = u.status ?? 'active';
      const matchesRole = roleFilter === 'all' || u.role === roleFilter;
      const matchesStatus = statusFilter === 'all' || status === statusFilter;
      return matchesSearch && matchesRole && matchesStatus;
    });
  }, [users, debouncedSearch, roleFilter, statusFilter]);

  const { page, setPage, totalPages, paginatedItems, resetPage, pageSize, totalItems } =
    usePagination(filtered);

  useEffect(() => {
    resetPage();
  }, [debouncedSearch, roleFilter, statusFilter, resetPage]);

  const handleSuspend = async (user: UserWithGroups) => {
    setActionLoading(true);
    const newStatus: UserStatus = (user.status ?? 'active') === 'suspended' ? 'active' : 'suspended';
    try {
      await updateDoc(doc(getDb(), 'users', user.uid), {
        status: newStatus,
        suspended: newStatus === 'suspended',
      });
      await logAdminAction(
        adminUid,
        adminName,
        newStatus === 'suspended' ? 'suspend_user' : 'unsuspend_user',
        user.uid,
        'user',
        `${newStatus === 'suspended' ? 'Suspended' : 'Unsuspended'} ${user.displayName}`
      );
      toast(newStatus === 'suspended' ? 'User suspended' : 'User reactivated');
    } catch {
      toast('Failed to update user status', 'error');
    } finally {
      setActionLoading(false);
      setConfirmAction(null);
    }
  };

  const handleRemove = async (user: UserWithGroups) => {
    setActionLoading(true);
    try {
      await deleteDoc(doc(getDb(), 'users', user.uid));
      await logAdminAction(adminUid, adminName, 'remove_user', user.uid, 'user', `Removed ${user.displayName}`);
      toast('User removed successfully');
    } catch {
      toast('Failed to remove user', 'error');
    } finally {
      setActionLoading(false);
      setConfirmAction(null);
    }
  };

  const isMinor = (user: User) => {
    if (user.isMinor) return true;
    const age = calcAge(user.dateOfBirth ?? '');
    return age !== null && age < 18;
  };

  const computedAge = calcAge(addUserForm.dateOfBirth);
  const computedIsMinor = computedAge !== null && computedAge < 18;

  const handleAddUser = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!addUserForm.displayName.trim() || !addUserForm.email.trim() || !addUserForm.password) {
      toast('Please fill in all required fields', 'error');
      return;
    }
    if (addUserForm.password.length < 6) {
      toast('Password must be at least 6 characters', 'error');
      return;
    }

    setAddUserLoading(true);
    try {
      const uid = await createUserAccount({
        displayName: addUserForm.displayName,
        email: addUserForm.email,
        phone: addUserForm.phone,
        password: addUserForm.password,
        role: addUserForm.role,
        dateOfBirth: addUserForm.dateOfBirth,
        status: addUserForm.status,
      });

      await logAdminAction(
        adminUid,
        adminName,
        'create_user',
        uid,
        'user',
        `Created user ${addUserForm.displayName.trim()} (${addUserForm.email.trim()})`
      );

      toast(`User created successfully. UID: ${uid}`);
      setAddUserOpen(false);
      setAddUserForm(emptyAddUserForm);
    } catch (err: unknown) {
      const code = err && typeof err === 'object' && 'code' in err ? String(err.code) : '';
      toast(getFirebaseAuthErrorMessage(code), 'error');
    } finally {
      setAddUserLoading(false);
    }
  };

  return (
    <AdminGuard>
      <AdminShell title="Users">
        <div className="mb-6 flex flex-col gap-4 sm:flex-row sm:items-center">
          <div className="relative max-w-sm flex-1">
            <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
            <Input
              placeholder="Search by name, email, or phone..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="pl-10"
            />
          </div>
          <Button onClick={() => setAddUserOpen(true)}>
            <UserPlus className="mr-2 h-4 w-4" />
            Add User
          </Button>
          <select
            value={roleFilter}
            onChange={(e) => setRoleFilter(e.target.value as typeof roleFilter)}
            className="h-10 rounded-md border border-input bg-background px-3 text-sm"
          >
            <option value="all">All roles</option>
            <option value="member">Member</option>
            <option value="admin">Admin</option>
            <option value="super_admin">Super Admin</option>
          </select>
          <select
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value as typeof statusFilter)}
            className="h-10 rounded-md border border-input bg-background px-3 text-sm"
          >
            <option value="all">All statuses</option>
            <option value="active">Active</option>
            <option value="suspended">Suspended</option>
          </select>
        </div>

        {loading ? (
          <TableSkeleton rows={8} cols={9} />
        ) : filtered.length === 0 ? (
          <EmptyState title="No users found" description="Try adjusting your search or filters." />
        ) : (
          <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Email</TableHead>
                  <TableHead>Phone</TableHead>
                  <TableHead>Role</TableHead>
                  <TableHead>Groups</TableHead>
                  <TableHead>Minor</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Joined</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {paginatedItems.map((user) => (
                  <TableRow key={user.uid}>
                    <TableCell className="font-medium">{user.displayName}</TableCell>
                    <TableCell className="text-sm text-muted-foreground">{user.email}</TableCell>
                    <TableCell className="text-sm text-muted-foreground">
                      {displayField(user.phone)}
                    </TableCell>
                    <TableCell>
                      <Badge variant={user.role === 'super_admin' ? 'default' : 'secondary'}>
                        {user.role}
                      </Badge>
                    </TableCell>
                    <TableCell>{user.groupsCount}</TableCell>
                    <TableCell>
                      {isMinor(user) ? <Badge variant="warning">Minor</Badge> : '—'}
                    </TableCell>
                    <TableCell>
                      {(user.status ?? 'active') === 'suspended' ? (
                        <Badge variant="destructive">Suspended</Badge>
                      ) : (
                        <Badge variant="success">Active</Badge>
                      )}
                    </TableCell>
                    <TableCell>{formatDate(user.createdAt)}</TableCell>
                    <TableCell className="text-right">
                      {user.role !== 'super_admin' && (
                        <div className="flex justify-end gap-2">
                          <Button variant="outline" size="sm" onClick={() => setSelectedUser(user)}>
                            <Eye className="h-4 w-4" />
                          </Button>
                          <Button
                            variant="outline"
                            size="sm"
                            onClick={() => setConfirmAction({ type: 'suspend', user })}
                          >
                            <UserX className="h-4 w-4" />
                          </Button>
                          <Button
                            variant="destructive"
                            size="sm"
                            onClick={() => setConfirmAction({ type: 'remove', user })}
                          >
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        </div>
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

        <Dialog open={!!selectedUser} onOpenChange={(open) => !open && setSelectedUser(null)}>
          <DialogContent>
            <DialogHeader>
              <DialogTitle>User Details</DialogTitle>
            </DialogHeader>
            {selectedUser && (
              <dl className="space-y-3 text-sm">
                <div className="flex justify-between">
                  <dt className="text-gray-500">Name</dt>
                  <dd className="font-medium">{selectedUser.displayName}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">Email</dt>
                  <dd>{selectedUser.email}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">Phone</dt>
                  <dd>{selectedUser.phone}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">Role</dt>
                  <dd>{selectedUser.role}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">Status</dt>
                  <dd>{selectedUser.status ?? 'active'}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">Groups</dt>
                  <dd>{selectedUser.groupsCount}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">Date of Birth</dt>
                  <dd>{displayField(selectedUser.dateOfBirth)}</dd>
                </div>
                <div className="flex justify-between">
                  <dt className="text-gray-500">UID</dt>
                  <dd className="font-mono text-xs">{selectedUser.uid}</dd>
                </div>
              </dl>
            )}
          </DialogContent>
        </Dialog>

        <Dialog
          open={addUserOpen}
          onOpenChange={(open) => {
            setAddUserOpen(open);
            if (!open) setAddUserForm(emptyAddUserForm);
          }}
        >
          <DialogContent className="max-w-md">
            <DialogHeader>
              <DialogTitle>Add User</DialogTitle>
            </DialogHeader>
            <form onSubmit={handleAddUser} className="space-y-4">
              <div>
                <label className="mb-1 block text-sm font-medium">Display Name</label>
                <Input
                  value={addUserForm.displayName}
                  onChange={(e) => setAddUserForm((f) => ({ ...f, displayName: e.target.value }))}
                  placeholder="Jane Doe"
                  required
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Email</label>
                <Input
                  type="email"
                  value={addUserForm.email}
                  onChange={(e) => setAddUserForm((f) => ({ ...f, email: e.target.value }))}
                  placeholder="user@example.com"
                  required
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Phone Number</label>
                <Input
                  type="tel"
                  value={addUserForm.phone}
                  onChange={(e) => setAddUserForm((f) => ({ ...f, phone: e.target.value }))}
                  placeholder="+1 555 123 4567"
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Password</label>
                <Input
                  type="password"
                  value={addUserForm.password}
                  onChange={(e) => setAddUserForm((f) => ({ ...f, password: e.target.value }))}
                  placeholder="Minimum 6 characters"
                  minLength={6}
                  required
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Role</label>
                <select
                  value={addUserForm.role}
                  onChange={(e) =>
                    setAddUserForm((f) => ({ ...f, role: e.target.value as UserRole }))
                  }
                  className="h-10 w-full rounded-md border border-input bg-background px-3 text-sm"
                >
                  <option value="member">Member</option>
                  <option value="super_admin">Super Admin</option>
                </select>
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Date of Birth</label>
                <Input
                  type="date"
                  value={addUserForm.dateOfBirth}
                  onChange={(e) => setAddUserForm((f) => ({ ...f, dateOfBirth: e.target.value }))}
                />
                {addUserForm.dateOfBirth && (
                  <p className="mt-1 text-xs text-gray-500">
                    Age: {computedAge ?? '—'} · Minor: {computedIsMinor ? 'Yes' : 'No'}
                  </p>
                )}
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Status</label>
                <select
                  value={addUserForm.status}
                  onChange={(e) =>
                    setAddUserForm((f) => ({ ...f, status: e.target.value as UserStatus }))
                  }
                  className="h-10 w-full rounded-md border border-input bg-background px-3 text-sm"
                >
                  <option value="active">Active</option>
                  <option value="suspended">Suspended</option>
                </select>
              </div>
              <div className="flex justify-end gap-2 pt-2">
                <Button type="button" variant="outline" onClick={() => setAddUserOpen(false)}>
                  Cancel
                </Button>
                <Button type="submit" disabled={addUserLoading}>
                  {addUserLoading ? 'Creating...' : 'Create User'}
                </Button>
              </div>
            </form>
          </DialogContent>
        </Dialog>

        <ConfirmDialog
          open={!!confirmAction}
          title={
            confirmAction?.type === 'remove'
              ? 'Remove user?'
              : (confirmAction?.user.status ?? 'active') === 'suspended'
                ? 'Reactivate user?'
                : 'Suspend user?'
          }
          description={
            confirmAction?.type === 'remove'
              ? `This will permanently remove ${confirmAction?.user.displayName} from the platform.`
              : (confirmAction?.user.status ?? 'active') === 'suspended'
                ? `Reactivate ${confirmAction?.user.displayName}?`
                : `Suspend ${confirmAction?.user.displayName}? They will lose access to the platform.`
          }
          confirmLabel={
            confirmAction?.type === 'remove'
              ? 'Remove'
              : (confirmAction?.user.status ?? 'active') === 'suspended'
                ? 'Reactivate'
                : 'Suspend'
          }
          destructive={confirmAction?.type !== 'suspend' || (confirmAction?.user.status ?? 'active') !== 'suspended'}
          loading={actionLoading}
          onConfirm={() => {
            if (!confirmAction) return;
            if (confirmAction.type === 'remove') handleRemove(confirmAction.user);
            else handleSuspend(confirmAction.user);
          }}
          onCancel={() => setConfirmAction(null)}
        />
      </AdminShell>
    </AdminGuard>
  );
}
