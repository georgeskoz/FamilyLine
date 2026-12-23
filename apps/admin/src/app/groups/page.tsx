'use client';

import { useEffect, useState } from 'react';
import { doc, updateDoc } from 'firebase/firestore';
import {
  FamilyGroup,
  FamilyMember,
  getDb,
  getFamilyMemberRole,
  RELATIONSHIP_LABELS,
} from '@familyline/shared';
import { Search, Users } from 'lucide-react';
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
import { countFamilyContent, deleteFamily } from '@/lib/adminActions';
import { ownPeople, peopleCount, rosterSummary } from '@/lib/families';
import { formatDate, getInitials, safeLower } from '@/lib/normalize';

type Filter = 'active' | 'archived' | 'all';

export default function GroupsPage() {
  const families = useFamilies();
  const people = usePeople();
  const memberships = useMemberships();
  const { busy, run } = useAdminAction();
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<Filter>('active');
  const [viewingId, setViewingId] = useState<string | null>(null);
  const [archiving, setArchiving] = useState<FamilyGroup | null>(null);
  const [deleting, setDeleting] = useState<FamilyGroup | null>(null);
  const [typedName, setTypedName] = useState('');
  const [content, setContent] = useState<Awaited<ReturnType<typeof countFamilyContent>> | null>(
    null
  );
  const [countFailed, setCountFailed] = useState(false);

  const allMemberships = memberships.data ?? [];
  const person = (uid: string) => people.data?.find((p) => p.uid === uid);

  const shown = (families.data ?? [])
    .filter((f) => filter === 'all' || Boolean(f.archived) === (filter === 'archived'))
    .filter((f) => safeLower(f.name).includes(safeLower(search.trim())))
    .sort((a, b) => b.createdAt - a.createdAt);

  useEffect(() => {
    if (!deleting) return;
    let active = true;
    setContent(null);
    setCountFailed(false);
    setTypedName('');
    countFamilyContent(deleting.id).then(
      (counts) => active && setContent(counts),
      () => active && setCountFailed(true)
    );
    return () => {
      active = false;
    };
  }, [deleting]);

  const adminName = (family: FamilyGroup) =>
    person(family.adminUid)?.displayName ??
    allMemberships.find((m) => m.groupId === family.id && m.uid === family.adminUid)?.displayName ??
    '—';

  const setArchived = async (family: FamilyGroup, archived: boolean) => {
    await run({
      work: () => updateDoc(doc(getDb(), 'familyGroups', family.id), { archived }),
      success: archived ? `${family.name} is archived` : `${family.name} is back`,
      failure: 'That didn’t work. Please try again.',
      action: archived ? 'archive_group' : 'restore_group',
      targetType: 'familyGroup',
      targetId: family.id,
      details: `${archived ? 'Archived' : 'Restored'} ${family.name}`,
    });
    setArchiving(null);
  };

  const confirmDelete = async () => {
    if (!deleting) return;
    const done = await run({
      work: () => deleteFamily(deleting),
      success: `${deleting.name} was deleted`,
      failure: 'The family was not fully deleted. Please try again.',
      action: 'delete_group',
      targetType: 'familyGroup',
      targetId: deleting.id,
      details: `Deleted ${deleting.name} and everything it shared`,
    });
    if (done) setDeleting(null);
  };

  const viewing = families.data?.find((f) => f.id === viewingId);
  const viewingPeople = viewing
    ? allMemberships
        .filter((m) => m.groupId === viewing.id)
        .sort(
          (a, b) =>
            Number(b.uid === viewing.adminUid) - Number(a.uid === viewing.adminUid) ||
            a.displayName.localeCompare(b.displayName)
        )
    : [];
  const linkedPeople = viewing
    ? viewing.memberUids.filter((uid) => !ownPeople(viewing, allMemberships).has(uid))
    : [];

  return (
    <AdminGuard>
      <AdminShell title="Families" intro="Every family on FamilyLine and who is in it.">
        <DataState
          sources={[families, people, memberships]}
          skeleton={<TableSkeleton rows={8} cols={5} />}
        >
          <div className="mb-6 flex flex-col gap-3 sm:flex-row sm:items-center">
            <div className="relative flex-1 sm:max-w-sm">
              <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
              <Input
                aria-label="Search families"
                placeholder="Search by family name"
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
              <option value="active">Active families</option>
              <option value="archived">Archived families</option>
              <option value="all">All families</option>
            </select>
          </div>

          {shown.length === 0 ? (
            <EmptyState
              title={
                filter === 'archived' && !search ? 'No archived families' : 'No families found'
              }
              icon={Users}
            />
          ) : (
            <DataList
              key={`${filter}-${search}`}
              items={shown}
              itemKey={(f) => f.id}
              columns={[
                {
                  label: 'Family',
                  cell: (f) => (
                    <>
                      <span className="font-medium">{f.name}</span>
                      {f.archived && (
                        <Badge variant="warning" className="ml-2">
                          Archived
                        </Badge>
                      )}
                    </>
                  ),
                },
                { label: 'People', cell: (f) => rosterSummary(f, allMemberships) },
                { label: 'Family admin', cell: adminName },
                {
                  label: 'Invite code',
                  cell: (f) => <span className="font-mono">{f.inviteCode}</span>,
                },
                { label: 'Started', cell: (f) => formatDate(f.createdAt) },
              ]}
              actions={(f) => (
                <>
                  <Button variant="outline" size="sm" onClick={() => setViewingId(f.id)}>
                    See people
                  </Button>
                  {f.archived ? (
                    <>
                      <Button
                        variant="outline"
                        size="sm"
                        disabled={busy}
                        onClick={() => setArchived(f, false)}
                      >
                        Restore
                      </Button>
                      <Button variant="destructive" size="sm" onClick={() => setDeleting(f)}>
                        Delete
                      </Button>
                    </>
                  ) : (
                    <Button variant="outline" size="sm" onClick={() => setArchiving(f)}>
                      Archive
                    </Button>
                  )}
                </>
              )}
            />
          )}
          {filter === 'active' && (
            <p className="mt-4 text-sm text-gray-500">
              To delete a family for good, archive it first. You’ll find it under “Archived
              families”.
            </p>
          )}
        </DataState>

        <Dialog open={!!viewing} onOpenChange={(open) => !open && setViewingId(null)}>
          <DialogContent aria-describedby={undefined}>
            <DialogHeader>
              <DialogTitle>{viewing?.name}</DialogTitle>
            </DialogHeader>
            <ul className="space-y-3">
              {viewingPeople.map((member: FamilyMember) => {
                const isAdmin = getFamilyMemberRole(member, viewing!.adminUid) === 'admin';
                return (
                  <li key={member.id} className="flex items-center gap-3">
                    <Initials name={member.displayName} />
                    <div className="min-w-0">
                      <p className="font-medium">{member.displayName}</p>
                      <p className="text-sm text-gray-500">
                        {isAdmin
                          ? 'Family admin'
                          : member.relationshipPending
                            ? 'Relationship not chosen yet'
                            : RELATIONSHIP_LABELS[member.relationship]}
                      </p>
                    </div>
                  </li>
                );
              })}
            </ul>
            {viewingPeople.length === 0 && (
              <p className="text-sm text-gray-500">No one is in this family.</p>
            )}
            {linkedPeople.length > 0 && (
              <>
                <h3 className="mb-3 mt-6 text-sm font-semibold text-gray-700">
                  From linked families
                </h3>
                <ul className="space-y-3">
                  {linkedPeople.map((uid) => {
                    const name = person(uid)?.displayName ?? 'Unknown person';
                    return (
                      <li key={uid} className="flex items-center gap-3">
                        <Initials name={name} />
                        <p className="font-medium">{name}</p>
                      </li>
                    );
                  })}
                </ul>
              </>
            )}
          </DialogContent>
        </Dialog>

        <ConfirmDialog
          open={!!archiving}
          title={`Archive ${archiving?.name ?? ''}?`}
          description="People in this family won’t see it any more. Nothing is deleted, and you can restore it at any time."
          confirmLabel="Archive"
          loading={busy}
          onConfirm={() => archiving && setArchived(archiving, true)}
          onCancel={() => setArchiving(null)}
        />

        <ConfirmDialog
          open={!!deleting}
          title={`Delete ${deleting?.name ?? ''} for good?`}
          description="This can’t be undone."
          confirmLabel="Delete for good"
          destructive
          loading={busy}
          confirmDisabled={!content || typedName.trim() !== deleting?.name}
          onConfirm={confirmDelete}
          onCancel={() => setDeleting(null)}
        >
          {countFailed ? (
            <p className="text-sm text-red-700" role="alert">
              We couldn’t check what this family has shared. Close this and try again.
            </p>
          ) : !content || !deleting ? (
            <p className="text-sm text-gray-500">Checking what this family has shared…</p>
          ) : (
            <div className="space-y-4 text-sm text-gray-700">
              <div>
                <p className="font-medium">This will be deleted:</p>
                <ul className="mt-1 list-disc pl-5">
                  <li>
                    the family, for {peopleCount(ownPeople(deleting, allMemberships).size)}, and its
                    invite code
                  </li>
                  <li>{content.moments} moments (photos, videos and voice notes)</li>
                  <li>{content.media} photos and videos in albums</li>
                  <li>{content.news} family news posts</li>
                </ul>
              </div>
              <p>Their accounts, private messages and call history stay.</p>
              <div>
                <label htmlFor="confirm-name" className="mb-1 block font-medium">
                  Type “{deleting.name}” to confirm
                </label>
                <Input
                  id="confirm-name"
                  value={typedName}
                  onChange={(e) => setTypedName(e.target.value)}
                  autoComplete="off"
                />
              </div>
            </div>
          )}
        </ConfirmDialog>
      </AdminShell>
    </AdminGuard>
  );
}

function Initials({ name }: { name: string }) {
  return (
    <div
      aria-hidden
      className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-blue-100 text-sm font-semibold text-blue-700"
    >
      {getInitials(name)}
    </div>
  );
}
