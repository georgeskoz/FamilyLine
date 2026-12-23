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
  getDb,
  getFamilyMemberRole,
  leaveFamilyGroup,
  transferGroupAdmin,
  useFamilyMembers,
  GROUP_ROLE_LABELS,
} from '@familyline/shared';
import { Check, Copy, LogOut, UserPlus } from 'lucide-react';
import { ManageGroupMembers } from '@/components/ManageGroupMembers';
import { friendlyError } from '@/lib/friendlyError';
import { RELATIONSHIP_CHOICE_LABELS } from '@/lib/relationships';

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
      setError('Please choose a person.');
      return;
    }
    const selected = candidates.find((m) => m.uid === selectedUid);
    if (
      !window.confirm(
        `Make ${selected?.displayName ?? 'this person'} the admin of ${group.name}? You’ll stay in the family, but only they can manage it.`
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
      onDone('Done. Your family has a new admin.');
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t change the admin. Please try again.'));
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
          Make someone else the admin
        </button>
      ) : (
        <div className="space-y-3 rounded-xl border border-navy/10 bg-warm-cream/40 p-3">
          <p className="text-sm font-medium text-navy">Who should be the admin?</p>
          {candidates.length === 0 ? (
            <p className="text-sm text-navy/50">Invite someone first.</p>
          ) : (
            <select
              value={selectedUid}
              onChange={(e) => {
                setSelectedUid(e.target.value);
                setError('');
              }}
              className="input-field"
            >
              <option value="">Choose a person</option>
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
              {transferring ? 'Saving…' : 'Make them admin'}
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
          You can do this once someone else has joined.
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
      onToast('Saved');
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t save that. Please try again.'));
    } finally {
      setSavingRelationship(false);
    }
  };

  const handleLeave = async () => {
    if (isGroupAdmin) return;
    if (
      !window.confirm(
        `Leave ${group.name}? You’ll need the family code to come back.`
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
      setError(friendlyError(err, 'We couldn’t take you out of the family. Please try again.'));
    } finally {
      setLeaving(false);
    }
  };

  if (loading) {
    return (
      <div className="card !p-4">
        <p className="font-medium text-navy">{group.name}</p>
        <p className="mt-1 text-sm text-navy/50">Loading...</p>
      </div>
    );
  }

  return (
    <div className="card !p-4">
      <div className="mb-3 flex items-start justify-between gap-2">
        <div>
          <p className="font-medium text-navy">{group.name}</p>
          <p className="text-sm text-navy/50">{group.memberUids.length <= 1 ? 'Just you so far' : `${group.memberUids.length} people`}</p>
        </div>
        <span
          className={`rounded-full px-2 py-0.5 text-xs font-semibold ${
            role === 'admin' ? 'bg-navy/10 text-navy' : 'bg-accent/10 text-accent'
          }`}
        >
          {GROUP_ROLE_LABELS[role]}
        </span>
      </div>

      {role !== 'admin' && member ? (
        <label className="mb-3 block">
          <span className="mb-1 block text-sm font-medium text-navy/70">
            In this family, I’m a…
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
                {RELATIONSHIP_CHOICE_LABELS[rel as Exclude<Relationship, 'admin'>]}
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
            Invite someone
          </button>
          <TransferAdminPanel group={group} uid={uid} onDone={onToast} />
          <div className="mt-4 border-t border-navy/10 pt-4">
            <p className="mb-3 text-sm font-semibold text-navy">How is everyone related?</p>
            <ManageGroupMembers group={group} />
          </div>
        </>
      )}

      {isGroupAdmin ? (
        <p className="mt-4 text-xs text-navy/40">
          To leave this family, make someone else the admin first.
        </p>
      ) : (
        <button
          type="button"
          onClick={handleLeave}
          disabled={leaving}
          className="btn-secondary mt-3 flex w-full items-center justify-center gap-2 text-red-600"
        >
          <LogOut className="h-4 w-4" />
          {leaving ? 'Leaving…' : 'Leave this family'}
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
    <section className="mb-6">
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
