'use client';

import { useEffect, useState } from 'react';
import { doc, onSnapshot } from 'firebase/firestore';
import {
  ASSIGNABLE_RELATIONSHIPS,
  FamilyGroup,
  FamilyMember,
  Relationship,
  assignMemberRelationship,
  familyMemberDocId,
  formatGroupRosterCount,
  getDb,
  getFamilyMemberRole,
  leaveFamilyGroup,
  transferGroupAdmin,
  useFamilyMembers,
  GROUP_ROLE_LABELS,
} from '@familyline/shared';
import { Check, Copy, LogOut, UserPlus, Users } from 'lucide-react';
import { ManageGroupMembers } from '@/components/ManageGroupMembers';

const RELATIONSHIP_OPTION_LABELS: Record<Exclude<Relationship, 'admin'>, string> = {
  parent: 'Parent',
  sibling: 'Sibling',
  uncle_aunt: 'Uncle/Aunt',
  cousin: 'Cousin',
  niece_nephew: 'Niece/Nephew',
  in_law: 'In-law',
};

interface MyGroupsSectionProps {
  groups: FamilyGroup[];
  uid: string;
  onInvite: (group: FamilyGroup) => void;
  onCopyInviteCode: (code: string) => void;
  copiedCode: string | null;
  onToast: (message: string) => void;
}

function TransferAdminPanel({
  group,
  uid,
  onDone,
}: {
  group: FamilyGroup;
  uid: string;
  onDone: (message: string) => void;
}) {
  const { members, loading } = useFamilyMembers(group.id);
  const [selectedUid, setSelectedUid] = useState('');
  const [transferring, setTransferring] = useState(false);
  const [error, setError] = useState('');
  const [open, setOpen] = useState(false);

  const candidates = members.filter(
    (m) => m.uid !== uid && getFamilyMemberRole(m, group.adminUid) !== 'admin'
  );

  const handleTransfer = async () => {
    if (!selectedUid) {
      setError('Select a member to become admin.');
      return;
    }
    const selected = candidates.find((m) => m.uid === selectedUid);
    if (
      !window.confirm(
        `Transfer admin of "${group.name}" to ${selected?.displayName ?? 'this member'}? You will become a regular member.`
      )
    ) {
      return;
    }

    setTransferring(true);
    setError('');
    try {
      await transferGroupAdmin(group.id, uid, selectedUid);
      setOpen(false);
      setSelectedUid('');
      onDone('Admin transferred');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not transfer admin.');
    } finally {
      setTransferring(false);
    }
  };

  return (
    <div className="mt-3">
      {!open ? (
        <button
          type="button"
          onClick={() => setOpen(true)}
          className="btn-secondary w-full"
          disabled={loading || candidates.length === 0}
        >
          Transfer Admin
        </button>
      ) : (
        <div className="space-y-3 rounded-xl border border-navy/10 bg-warm-cream/40 p-3">
          <p className="text-sm font-medium text-navy">Hand over admin to:</p>
          {candidates.length === 0 ? (
            <p className="text-sm text-navy/50">Invite another member before transferring.</p>
          ) : (
            <select
              value={selectedUid}
              onChange={(e) => {
                setSelectedUid(e.target.value);
                setError('');
              }}
              className="input-field"
            >
              <option value="">Select member...</option>
              {candidates.map((m) => (
                <option key={m.uid} value={m.uid}>
                  {m.displayName}
                </option>
              ))}
            </select>
          )}
          {error && (
            <div className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</div>
          )}
          <div className="flex gap-2">
            <button
              type="button"
              onClick={handleTransfer}
              disabled={transferring || !selectedUid}
              className="btn-primary flex-1"
            >
              {transferring ? 'Transferring...' : 'Confirm Transfer'}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setError('');
                setSelectedUid('');
              }}
              disabled={transferring}
              className="btn-secondary flex-1"
            >
              Cancel
            </button>
          </div>
        </div>
      )}
      {!open && candidates.length === 0 && !loading && (
        <p className="mt-2 text-xs text-navy/40">
          Add another member before you can transfer admin.
        </p>
      )}
    </div>
  );
}

function GroupMembershipCard({
  group,
  uid,
  onInvite,
  onCopyInviteCode,
  copiedCode,
  onToast,
}: {
  group: FamilyGroup;
  uid: string;
  onInvite: (group: FamilyGroup) => void;
  onCopyInviteCode: (code: string) => void;
  copiedCode: string | null;
  onToast: (message: string) => void;
}) {
  const [member, setMember] = useState<FamilyMember | null>(null);
  const [loading, setLoading] = useState(true);
  const [savingRelationship, setSavingRelationship] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    const memberId = familyMemberDocId(uid, group.id);
    const unsubscribe = onSnapshot(
      doc(getDb(), 'familyMembers', memberId),
      (snap) => {
        if (!snap.exists()) {
          setMember(null);
          setLoading(false);
          return;
        }
        const data = snap.data();
        setMember({
          id: snap.id,
          ...data,
          role: data.role === 'admin' || data.role === 'member' ? data.role : undefined,
          relationshipPending: Boolean(data.relationshipPending),
        } as FamilyMember);
        setLoading(false);
      },
      () => setLoading(false)
    );
    return unsubscribe;
  }, [group.id, uid]);

  const isGroupAdmin = group.adminUid === uid;
  const role = member
    ? getFamilyMemberRole(member, group.adminUid)
    : isGroupAdmin
      ? 'admin'
      : 'member';

  const handleRelationshipChange = async (relationship: Relationship) => {
    if (!member || relationship === 'admin') return;
    setSavingRelationship(true);
    setError('');
    try {
      await assignMemberRelationship(member.id, relationship);
      onToast('Relationship updated');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not update relationship.');
    } finally {
      setSavingRelationship(false);
    }
  };

  const handleLeave = async () => {
    if (isGroupAdmin) return;
    if (
      !window.confirm(
        `Leave "${group.name}"? You will need a new invite code to join again.`
      )
    ) {
      return;
    }

    setLeaving(true);
    setError('');
    try {
      await leaveFamilyGroup(uid, group.id);
      onToast(`Left ${group.name}`);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not leave group.');
    } finally {
      setLeaving(false);
    }
  };

  if (loading) {
    return (
      <div className="rounded-xl border border-navy/10 p-4">
        <p className="font-medium text-navy">{group.name}</p>
        <p className="mt-1 text-sm text-navy/50">Loading...</p>
      </div>
    );
  }

  return (
    <div className="rounded-xl border border-navy/10 p-4">
      <div className="mb-3 flex items-start justify-between gap-2">
        <div>
          <p className="font-medium text-navy">{group.name}</p>
          <p className="text-sm text-navy/50">{formatGroupRosterCount(group.memberUids)}</p>
        </div>
        <span
          className={`rounded-full px-2 py-0.5 text-xs font-semibold ${
            role === 'admin' ? 'bg-navy/10 text-navy' : 'bg-accent/10 text-accent'
          }`}
        >
          {GROUP_ROLE_LABELS[role]}
        </span>
      </div>

      {role === 'admin' ? (
        <p className="mb-3 text-sm text-navy/60">
          Your role: Admin. You appear under Group Admin in the contact list.
        </p>
      ) : member ? (
        <label className="mb-3 block">
          <span className="mb-1 block text-sm font-medium text-navy/70">
            Your relationship
          </span>
          <select
            value={
              member.relationship === 'admin' || !member.relationship
                ? 'cousin'
                : member.relationship
            }
            onChange={(e) => handleRelationshipChange(e.target.value as Relationship)}
            disabled={savingRelationship}
            className="input-field"
          >
            {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
              <option key={rel} value={rel}>
                {RELATIONSHIP_OPTION_LABELS[rel as Exclude<Relationship, 'admin'>]}
              </option>
            ))}
          </select>
          {savingRelationship && (
            <p className="mt-1 text-xs text-navy/50">Saving...</p>
          )}
        </label>
      ) : null}

      {isGroupAdmin && (
        <>
          <div className="mb-3 flex items-center gap-2">
            <code className="flex-1 rounded-lg bg-warm-cream px-3 py-2 text-sm font-mono tracking-widest text-navy">
              {group.inviteCode}
            </code>
            <button
              type="button"
              onClick={() => onCopyInviteCode(group.inviteCode)}
              className="flex min-h-touch min-w-touch items-center justify-center rounded-lg bg-navy/10 text-navy"
              aria-label="Copy invite code"
            >
              {copiedCode === group.inviteCode ? (
                <Check className="h-5 w-5 text-green-600" />
              ) : (
                <Copy className="h-5 w-5" />
              )}
            </button>
          </div>
          <button
            type="button"
            onClick={() => onInvite(group)}
            className="btn-secondary mb-3 flex w-full items-center justify-center gap-2"
          >
            <UserPlus className="h-4 w-4" />
            Invite Member
          </button>
          <TransferAdminPanel group={group} uid={uid} onDone={onToast} />
          <div className="mt-4 border-t border-navy/10 pt-4">
            <p className="mb-3 text-sm font-semibold text-navy">Assign Relationships</p>
            <ManageGroupMembers group={group} />
          </div>
        </>
      )}

      {isGroupAdmin ? (
        <p className="mt-4 text-xs text-navy/40">
          Admins cannot leave. Transfer admin to another member first.
        </p>
      ) : (
        <button
          type="button"
          onClick={handleLeave}
          disabled={leaving}
          className="btn-secondary mt-3 flex w-full items-center justify-center gap-2 text-red-600"
        >
          <LogOut className="h-4 w-4" />
          {leaving ? 'Leaving...' : 'Leave Group'}
        </button>
      )}

      {error && (
        <div className="mt-3 rounded-xl bg-red-50 px-3 py-2 text-sm text-red-700">{error}</div>
      )}
    </div>
  );
}

export function MyGroupsSection({
  groups,
  uid,
  onInvite,
  onCopyInviteCode,
  copiedCode,
  onToast,
}: MyGroupsSectionProps) {
  if (groups.length === 0) return null;

  return (
    <section className="card mb-6">
      <div className="mb-4 flex items-center gap-2">
        <Users className="h-5 w-5 text-navy" />
        <h2 className="text-lg font-semibold text-navy">Your Groups</h2>
      </div>
      <p className="mb-4 text-sm text-navy/60">
        Manage membership, relationships, invites, and admin access for each family group.
      </p>
      <div className="space-y-4">
        {groups.map((group) => (
          <GroupMembershipCard
            key={group.id}
            group={group}
            uid={uid}
            onInvite={onInvite}
            onCopyInviteCode={onCopyInviteCode}
            copiedCode={copiedCode}
            onToast={onToast}
          />
        ))}
      </div>
    </section>
  );
}
