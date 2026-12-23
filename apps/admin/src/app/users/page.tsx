'use client';

import { useEffect, useState } from 'react';
import {
  calcAge,
  DEFAULT_MINOR_AGE_THRESHOLD,
  getMinorAgeThreshold,
  isUserMinor,
  User,
  UserRole,
} from '@familyline/shared';
import { Search, UserPlus } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Input } from '@/components/ui/input';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { DataList } from '@/components/admin/DataList';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { TableSkeleton } from '@/components/admin/Skeletons';
import { useAdminAction } from '@/hooks/useAdminAction';
import { useFamilies, useMemberships, usePeople } from '@/hooks/useAdminData';
import { removePerson, setPersonPaused } from '@/lib/adminActions';
import { createUserAccount } from '@/lib/createUser';
import { displayField, formatDate, safeLower } from '@/lib/normalize';

type Filter = 'current' | 'active' | 'paused' | 'children' | 'owners' | 'removed';
type Choice = 'pause' | 'unpause' | 'remove' | 'restore';

const emptyForm = {
  displayName: '',
  email: '',
  phone: '',
  password: '',
  role: 'member' as UserRole,
  dateOfBirth: '',
};

const isPaused = (user: User) => user.suspended || user.status === 'suspended';

export default function UsersPage() {
  const people = usePeople();
  const families = useFamilies();
  const memberships = useMemberships();
  const { busy, run } = useAdminAction();
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<Filter>('current');
  const [childAge, setChildAge] = useState(DEFAULT_MINOR_AGE_THRESHOLD);
  const [viewing, setViewing] = useState<User | null>(null);
  const [choice, setChoice] = useState<{ type: Choice; user: User } | null>(null);
  const [newAdmins, setNewAdmins] = useState<Record<string, string>>({});
  const [adding, setAdding] = useState(false);
  const [form, setForm] = useState(emptyForm);

  useEffect(() => {
    void getMinorAgeThreshold().then(setChildAge);
  }, []);

  const isChild = (user: User) => isUserMinor(user, childAge);
  const familiesOf = (uid: string) =>
    (families.data ?? []).filter(
      (f) =>
        f.adminUid === uid || memberships.data?.some((m) => m.groupId === f.id && m.uid === uid)
    );

  const matchesFilter = (user: User) => {
    if (filter === 'removed') return !!user.removedAt;
    if (user.removedAt) return false;
    switch (filter) {
      case 'active':
        return !isPaused(user);
      case 'paused':
        return isPaused(user);
      case 'children':
        return isChild(user);
      case 'owners':
        return user.role === 'super_admin';
      default:
        return true;
    }
  };

  const q = safeLower(search.trim());
  const shown = (people.data ?? [])
    .filter(matchesFilter)
    .filter((u) => [u.displayName, u.email, u.phone].some((v) => safeLower(v).includes(q)))
    .sort((a, b) => a.displayName.localeCompare(b.displayName));

  // A family needs an admin, so whoever is removed has to hand theirs over.
  const handovers =
    choice?.type === 'remove'
      ? (families.data ?? [])
          .filter((f) => f.adminUid === choice.user.uid)
          .map((family) => ({
            family,
            candidates: (memberships.data ?? []).filter((m) => {
              const user = people.data?.find((p) => p.uid === m.uid);
              return (
                m.groupId === family.id && m.uid !== choice.user.uid && !!user && !isPaused(user)
              );
            }),
          }))
      : [];
  const missingHandover = handovers.some(
    ({ family, candidates }) => candidates.length > 0 && !newAdmins[family.id]
  );

  const choose = (type: Choice, user: User) => {
    setNewAdmins({});
    setChoice({ type, user });
  };

  const confirm = async () => {
    if (!choice) return;
    const { type, user } = choice;
    const name = user.displayName;
    const words = {
      pause: {
        action: 'suspend_user',
        success: `${name}’s account is paused`,
        details: `Paused ${name}`,
      },
      unpause: {
        action: 'unsuspend_user',
        success: `${name} can use FamilyLine again`,
        details: `Unpaused ${name}`,
      },
      remove: { action: 'remove_user', success: `${name} was removed`, details: `Removed ${name}` },
      restore: {
        action: 'restore_user',
        success: `${name} can sign in again`,
        details: `Restored ${name}`,
      },
    }[type];
    await run({
      work: () =>
        type === 'remove'
          ? removePerson(user.uid, newAdmins)
          : setPersonPaused(user.uid, type === 'pause'),
      failure: 'That didn’t work. Please try again.',
      targetType: 'user',
      targetId: user.uid,
      ...words,
    });
    setChoice(null);
  };

  const dialog = (() => {
    const name = choice?.user.displayName ?? '';
    switch (choice?.type) {
      case 'pause':
        return {
          title: `Pause ${name}’s account?`,
          description:
            'They will see “Your account is paused” and can’t call, message or see photos until you unpause them. They stay in their families.',
          confirmLabel: 'Pause account',
        };
      case 'unpause':
        return {
          title: `Unpause ${name}’s account?`,
          description: 'They can use FamilyLine again straight away.',
          confirmLabel: 'Unpause',
        };
      case 'remove':
        return {
          title: `Remove ${name}?`,
          description:
            'They will be taken out of their families and locked out of FamilyLine. What they already shared stays. You can restore the account later, but they will need new invites to their families.',
          confirmLabel: 'Remove person',
        };
      case 'restore':
        return {
          title: `Restore ${name}?`,
          description: 'They can sign in again, but need an invite code to rejoin a family.',
          confirmLabel: 'Restore',
        };
      default:
        return { title: '', description: '', confirmLabel: '' };
    }
  })();

  const addPerson = async (e: React.FormEvent) => {
    e.preventDefault();
    const done = await run({
      work: () => createUserAccount({ ...form, status: 'active' }),
      success: `${form.displayName.trim()} now has an account`,
      failure: 'We couldn’t create the account. Please try again.',
      action: 'create_user',
      targetType: 'user',
      targetId: '',
      details: `Added ${form.displayName.trim()} (${form.email.trim()})`,
    });
    if (done) {
      setAdding(false);
      setForm(emptyForm);
    }
  };

  const field = (key: keyof typeof emptyForm) => ({
    id: `new-${key}`,
    value: form[key],
    onChange: (e: React.ChangeEvent<HTMLInputElement>) =>
      setForm((f) => ({ ...f, [key]: e.target.value })),
  });
  const newAge = calcAge(form.dateOfBirth);

  const status = (user: User) =>
    user.removedAt ? (
      <Badge variant="secondary">Removed</Badge>
    ) : isPaused(user) ? (
      <Badge variant="destructive">Paused</Badge>
    ) : (
      <Badge variant="success">Active</Badge>
    );

  return (
    <AdminGuard>
      <AdminShell title="People" intro="Everyone with a FamilyLine account.">
        <DataState
          sources={[people, families, memberships]}
          skeleton={<TableSkeleton rows={8} cols={5} />}
        >
          <div className="mb-6 flex flex-col gap-3 sm:flex-row sm:items-center">
            <div className="relative flex-1 sm:max-w-sm">
              <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
              <Input
                aria-label="Search people"
                placeholder="Search by name, email or phone"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                className="pl-10"
              />
            </div>
            <select
              aria-label="Show"
              value={filter}
              onChange={(e) => setFilter(e.target.value as Filter)}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            >
              <option value="current">Everyone</option>
              <option value="active">Active</option>
              <option value="paused">Paused</option>
              <option value="children">Children</option>
              <option value="owners">Owners</option>
              <option value="removed">Removed</option>
            </select>
            <Button onClick={() => setAdding(true)} className="sm:ml-auto">
              <UserPlus className="mr-2 h-4 w-4" />
              Add a person
            </Button>
          </div>

          {shown.length === 0 ? (
            <EmptyState title="No one found" description="Try another search or filter." />
          ) : (
            <DataList
              key={`${filter}-${search}`}
              items={shown}
              itemKey={(u) => u.uid}
              columns={[
                {
                  label: 'Person',
                  cell: (u) => (
                    <>
                      <span className="font-medium">{u.displayName}</span>
                      {u.role === 'super_admin' && <Badge className="ml-2">Owner</Badge>}
                      {isChild(u) && (
                        <Badge variant="warning" className="ml-2">
                          Child
                        </Badge>
                      )}
                      <span className="block break-all text-sm text-gray-500">
                        {u.email !== '—' ? u.email : u.phone}
                      </span>
                    </>
                  ),
                },
                {
                  label: 'Families',
                  cell: (u) =>
                    familiesOf(u.uid)
                      .map((f) => f.name)
                      .join(', ') || 'None',
                },
                { label: 'Joined', cell: (u) => formatDate(u.createdAt) },
                { label: 'Status', cell: status },
              ]}
              actions={(u) => (
                <>
                  <Button variant="outline" size="sm" onClick={() => setViewing(u)}>
                    Details
                  </Button>
                  {u.role === 'super_admin' ? null : u.removedAt ? (
                    <Button variant="outline" size="sm" onClick={() => choose('restore', u)}>
                      Restore
                    </Button>
                  ) : (
                    <>
                      <Button
                        variant="outline"
                        size="sm"
                        onClick={() => choose(isPaused(u) ? 'unpause' : 'pause', u)}
                      >
                        {isPaused(u) ? 'Unpause' : 'Pause'}
                      </Button>
                      <Button variant="destructive" size="sm" onClick={() => choose('remove', u)}>
                        Remove
                      </Button>
                    </>
                  )}
                </>
              )}
            />
          )}
        </DataState>

        <Dialog open={!!viewing} onOpenChange={(open) => !open && setViewing(null)}>
          <DialogContent aria-describedby={undefined}>
            <DialogHeader>
              <DialogTitle>{viewing?.displayName}</DialogTitle>
            </DialogHeader>
            {viewing && (
              <dl className="space-y-3 text-sm">
                {(
                  [
                    ['Email', viewing.email],
                    ['Phone', viewing.phone],
                    [
                      'Families',
                      familiesOf(viewing.uid)
                        .map((f) =>
                          f.adminUid === viewing.uid ? `${f.name} (family admin)` : f.name
                        )
                        .join(', ') || 'None',
                    ],
                    ['Date of birth', displayField(viewing.dateOfBirth, 'Not given')],
                    ['Age', calcAge(viewing.dateOfBirth ?? '') ?? 'Not known'],
                    ['Joined', formatDate(viewing.createdAt)],
                    ['Status', status(viewing)],
                  ] as const
                ).map(([label, value]) => (
                  <div key={label} className="flex justify-between gap-4">
                    <dt className="shrink-0 text-gray-500">{label}</dt>
                    <dd className="min-w-0 break-words text-right">{value}</dd>
                  </div>
                ))}
              </dl>
            )}
          </DialogContent>
        </Dialog>

        <Dialog
          open={adding}
          onOpenChange={(open) => {
            setAdding(open);
            if (!open) setForm(emptyForm);
          }}
        >
          <DialogContent aria-describedby={undefined}>
            <DialogHeader>
              <DialogTitle>Add a person</DialogTitle>
            </DialogHeader>
            <form onSubmit={addPerson} className="space-y-4">
              <div>
                <label htmlFor="new-displayName" className="mb-1 block text-sm font-medium">
                  Name
                </label>
                <Input {...field('displayName')} required />
              </div>
              <div>
                <label htmlFor="new-email" className="mb-1 block text-sm font-medium">
                  Email
                </label>
                <Input {...field('email')} type="email" required />
              </div>
              <div>
                <label htmlFor="new-phone" className="mb-1 block text-sm font-medium">
                  Phone (optional)
                </label>
                <Input {...field('phone')} type="tel" />
              </div>
              <div>
                <label htmlFor="new-password" className="mb-1 block text-sm font-medium">
                  Password
                </label>
                <Input {...field('password')} minLength={6} autoComplete="off" required />
                <p className="mt-1 text-xs text-gray-500">
                  At least 6 characters. FamilyLine doesn’t send it, so tell them yourself.
                </p>
              </div>
              <div>
                <label htmlFor="new-dateOfBirth" className="mb-1 block text-sm font-medium">
                  Date of birth
                </label>
                <Input
                  {...field('dateOfBirth')}
                  type="date"
                  max={new Date().toISOString().slice(0, 10)}
                  required
                />
                {newAge !== null && newAge < childAge && (
                  <p className="mt-1 text-xs text-gray-600">
                    This is a child’s account, so you’ll approve each family they join.
                  </p>
                )}
              </div>
              <div>
                <label htmlFor="new-role" className="mb-1 block text-sm font-medium">
                  What they can do
                </label>
                <select
                  id="new-role"
                  value={form.role}
                  onChange={(e) => setForm((f) => ({ ...f, role: e.target.value as UserRole }))}
                  className="h-10 w-full rounded-md border border-input bg-background px-3 text-sm"
                >
                  <option value="member">Use the app</option>
                  <option value="super_admin">Owner: use the app and this admin panel</option>
                </select>
              </div>
              <div className="flex justify-end gap-2 pt-2">
                <Button type="button" variant="outline" onClick={() => setAdding(false)}>
                  Cancel
                </Button>
                <Button type="submit" disabled={busy}>
                  {busy ? 'Creating…' : 'Create account'}
                </Button>
              </div>
            </form>
          </DialogContent>
        </Dialog>

        <ConfirmDialog
          open={!!choice}
          {...dialog}
          destructive={choice?.type === 'remove'}
          loading={busy}
          confirmDisabled={missingHandover}
          onConfirm={confirm}
          onCancel={() => setChoice(null)}
        >
          {handovers.map(({ family, candidates }) => (
            <div key={family.id} className="mt-3 text-sm">
              {candidates.length === 0 ? (
                <p className="rounded-md bg-yellow-50 px-3 py-2 text-yellow-900">
                  {family.name} has no one else to run it, so it will be archived.
                </p>
              ) : (
                <>
                  <label htmlFor={`admin-${family.id}`} className="mb-1 block font-medium">
                    Who should run {family.name} instead?
                  </label>
                  <select
                    id={`admin-${family.id}`}
                    value={newAdmins[family.id] ?? ''}
                    onChange={(e) =>
                      setNewAdmins((prev) => ({ ...prev, [family.id]: e.target.value }))
                    }
                    className="h-10 w-full rounded-md border border-input bg-background px-3"
                  >
                    <option value="">Choose a person</option>
                    {candidates.map((m) => (
                      <option key={m.uid} value={m.uid}>
                        {m.displayName}
                      </option>
                    ))}
                  </select>
                </>
              )}
            </div>
          ))}
        </ConfirmDialog>
      </AdminShell>
    </AdminGuard>
  );
}
