'use client';

import { useState } from 'react';
import {
  FamilyGroup,
  FamilyMember,
  useFamilyMembers,
  assignMemberRelationship,
  ASSIGNABLE_RELATIONSHIPS,
  Relationship,
  removeFamilyMember,
} from '@familyline/shared';
import { Avatar } from '@/components/Avatar';
import { SafetyMenu, useHiddenFromMe } from '@/components/Safety';
import { friendlyError } from '@/lib/friendlyError';
import { RELATIONSHIP_CHOICE_LABELS } from '@/lib/relationships';

interface FamilyPeopleProps {
  group: FamilyGroup;
  uid: string;
  onDone: (message: string) => void;
}

/** Everyone else in one family. The admin says how they are related and can remove them. */
export function FamilyPeople({ group, uid, onDone }: FamilyPeopleProps) {
  const { members, loading } = useFamilyMembers(group.id);
  const { isBlocked } = useHiddenFromMe();
  const [savingId, setSavingId] = useState<string | null>(null);
  const [error, setError] = useState('');

  const isAdmin = group.adminUid === uid;
  const others = members.filter((member) => member.uid !== uid);

  const save = async (member: FamilyMember, work: () => Promise<void>, failed: string) => {
    setSavingId(member.id);
    setError('');
    try {
      await work();
      return true;
    } catch (err) {
      setError(friendlyError(err, failed));
      return false;
    } finally {
      setSavingId(null);
    }
  };

  const remove = async (member: FamilyMember) => {
    const name = member.displayName.trim() || 'this person';
    const warning = [
      `Remove ${name} from ${group.name}?`,
      'They won’t be able to call this family or see its moments, albums and news. What they shared stays.',
      'Your family code will change, so the old one stops working.',
      ...(group.connectedGroupIds?.length
        ? ['They may still see families that are linked to yours.']
        : []),
    ].join('\n\n');
    if (!window.confirm(warning)) return;
    const removed = await save(
      member,
      () => removeFamilyMember(group.id, uid, member.uid),
      `We couldn’t remove ${name}. Please try again.`
    );
    if (removed) onDone(`${name} was removed. Your family has a new code.`);
  };

  if (loading) {
    return <p className="text-sm text-navy/70">Loading…</p>;
  }

  if (others.length === 0) {
    return (
      <p className="text-sm text-navy/70">
        No one else has joined yet.{isAdmin && ' Send them your family code.'}
      </p>
    );
  }

  const pendingCount = isAdmin ? others.filter((m) => m.relationshipPending).length : 0;

  return (
    <div className="space-y-3">
      {pendingCount > 0 && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">
          {pendingCount} new {pendingCount === 1 ? 'person' : 'people'} joined. Choose how they’re
          related.
        </p>
      )}
      {error && (
        <div role="alert" className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
          {error}
        </div>
      )}
      <ul className="divide-y divide-navy/10">
        {others.map((member) => {
          const memberIsAdmin = member.uid === group.adminUid;
          const detail = isBlocked(member.uid)
            ? 'Blocked'
            : memberIsAdmin
              ? 'Family admin'
              : member.relationshipPending
                ? 'New'
                : isAdmin
                  ? ''
                  : RELATIONSHIP_CHOICE_LABELS[
                      member.relationship as Exclude<Relationship, 'admin'>
                    ];
          return (
            <li key={member.id} className="py-2">
              <div className="flex items-center gap-3">
                <Avatar name={member.displayName} photoURL={member.photoURL} size="sm" />
                <div className="min-w-0 flex-1">
                  <p className="truncate font-medium text-navy">{member.displayName}</p>
                  {detail && <p className="text-sm text-navy/70">{detail}</p>}
                </div>
                <SafetyMenu
                  target={{
                    targetType: 'person',
                    targetId: member.uid,
                    reportedUid: member.uid,
                    reportedName: member.displayName,
                    groupId: group.id,
                  }}
                  more={
                    isAdmin
                      ? [{ label: 'Remove from family', onClick: () => void remove(member) }]
                      : []
                  }
                />
              </div>
              {isAdmin && (
                <select
                  value={member.relationshipPending ? '' : member.relationship}
                  disabled={savingId === member.id}
                  onChange={(e) => {
                    const value = e.target.value as Relationship;
                    void save(
                      member,
                      () => assignMemberRelationship(member.id, value),
                      'We couldn’t save that. Please try again.'
                    );
                  }}
                  className="input-field mt-1"
                  aria-label={`How ${member.displayName} is related`}
                >
                  <option value="" disabled>
                    How are they related?
                  </option>
                  {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
                    <option key={rel} value={rel}>
                      {RELATIONSHIP_CHOICE_LABELS[rel as Exclude<Relationship, 'admin'>]}
                    </option>
                  ))}
                </select>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
