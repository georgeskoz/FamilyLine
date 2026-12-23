'use client';

import { useState } from 'react';
import {
  FamilyGroup,
  FamilyMember,
  useFamilyMembers,
  assignMemberRelationship,
  ASSIGNABLE_RELATIONSHIPS,
  Relationship,
  getFamilyMemberRole,
} from '@familyline/shared';
import { friendlyError } from '@/lib/friendlyError';
import { RELATIONSHIP_CHOICE_LABELS } from '@/lib/relationships';

interface ManageGroupMembersProps {
  group: FamilyGroup;
}

export function ManageGroupMembers({ group }: ManageGroupMembersProps) {
  const { members, loading } = useFamilyMembers(group.id);
  const [savingId, setSavingId] = useState<string | null>(null);
  const [error, setError] = useState('');

  const editableMembers = members.filter(
    (member) => getFamilyMemberRole(member, group.adminUid) !== 'admin'
  );

  const handleAssign = async (member: FamilyMember, relationship: Relationship) => {
    setSavingId(member.id);
    setError('');
    try {
      await assignMemberRelationship(member.id, relationship);
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t save that. Please try again.'));
    } finally {
      setSavingId(null);
    }
  };

  if (loading) {
    return <p className="text-sm text-navy/50">Loading…</p>;
  }

  if (editableMembers.length === 0) {
    return (
      <p className="text-sm text-navy/50">
        No one else has joined yet. Send them your family code.
      </p>
    );
  }

  const pendingCount = editableMembers.filter((m) => m.relationshipPending).length;

  return (
    <div className="space-y-3">
      {pendingCount > 0 && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">
          {pendingCount} new {pendingCount === 1 ? 'person' : 'people'} joined. Choose how they’re
          related.
        </p>
      )}
      {error && (
        <div className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</div>
      )}
      <ul className="space-y-3">
        {editableMembers.map((member) => (
          <li
            key={member.id}
            className="flex flex-col gap-2 rounded-lg border border-navy/10 bg-warm-cream/50 p-3 sm:flex-row sm:items-center sm:justify-between"
          >
            <div>
              <p className="font-medium text-navy">{member.displayName}</p>
              {member.relationshipPending && (
                <p className="text-xs font-medium text-amber-700">New</p>
              )}
            </div>
            <select
              value={member.relationshipPending ? '' : member.relationship}
              disabled={savingId === member.id}
              onChange={(e) => {
                const value = e.target.value as Relationship;
                if (value) void handleAssign(member, value);
              }}
              className="input-field min-h-touch max-w-full sm:max-w-[200px]"
              aria-label={`Relationship for ${member.displayName}`}
            >
              <option value="" disabled>
                Choose…
              </option>
              {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
                <option key={rel} value={rel}>
                  {RELATIONSHIP_CHOICE_LABELS[rel as Exclude<Relationship, 'admin'>]}
                </option>
              ))}
            </select>
          </li>
        ))}
      </ul>
    </div>
  );
}
