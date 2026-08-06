'use client';

import { useState } from 'react';
import {
  FamilyGroup,
  FamilyMember,
  useFamilyMembers,
  assignMemberRelationship,
  ASSIGNABLE_RELATIONSHIPS,
  RELATIONSHIP_LABELS,
  Relationship,
  getFamilyMemberRole,
} from '@familyline/shared';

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
      setError(err instanceof Error ? err.message : 'Could not update relationship.');
    } finally {
      setSavingId(null);
    }
  };

  if (loading) {
    return <p className="text-sm text-navy/50">Loading members...</p>;
  }

  if (editableMembers.length === 0) {
    return (
      <p className="text-sm text-navy/50">
        No other members yet. Share your invite code to add family.
      </p>
    );
  }

  const pendingCount = editableMembers.filter((m) => m.relationshipPending).length;

  return (
    <div className="space-y-3">
      {pendingCount > 0 && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">
          {pendingCount} {pendingCount === 1 ? 'member needs' : 'members need'} a relationship
          assigned.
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
              {member.relationshipPending ? (
                <p className="text-xs font-medium text-amber-700">Awaiting assignment</p>
              ) : (
                <p className="text-xs text-navy/50">
                  {RELATIONSHIP_LABELS[member.relationship]}
                </p>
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
                {member.relationshipPending ? 'Choose relationship...' : 'Change relationship...'}
              </option>
              {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
                <option key={rel} value={rel}>
                  {RELATIONSHIP_LABELS[rel]}
                </option>
              ))}
            </select>
          </li>
        ))}
      </ul>
    </div>
  );
}
