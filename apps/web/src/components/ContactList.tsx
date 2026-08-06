'use client';

import { Phone, UserPlus, Video } from 'lucide-react';
import {
  FamilyMember,
  RELATIONSHIP_LABELS,
  RELATIONSHIP_ORDER,
  Relationship,
  GROUP_ROLE_LABELS,
  getFamilyMemberRole,
} from '@familyline/shared';
import { Avatar } from '@/components/Avatar';

interface ContactListProps {
  members: FamilyMember[];
  groupAdminUid: string;
  currentUid: string;
  isAdmin?: boolean;
  onInviteMember?: () => void;
  onCall: (member: FamilyMember, type: 'voice' | 'video') => void;
}

function RoleBadge({ role }: { role: 'admin' | 'member' }) {
  return (
    <span
      className={`rounded-full px-2 py-0.5 text-xs font-semibold ${
        role === 'admin' ? 'bg-navy/10 text-navy' : 'bg-accent/10 text-accent'
      }`}
    >
      {GROUP_ROLE_LABELS[role]}
    </span>
  );
}

function getMemberRelationshipSection(
  member: FamilyMember,
  rel: Relationship,
  groupAdminUid: string
): boolean {
  if (member.relationshipPending) return false;
  const role = getFamilyMemberRole(member, groupAdminUid);
  if (rel === 'admin') {
    return role === 'admin';
  }
  return member.relationship === rel && role !== 'admin';
}

export function ContactList({
  members,
  groupAdminUid,
  currentUid,
  isAdmin = false,
  onInviteMember,
  onCall,
}: ContactListProps) {
  const pendingMembers = members.filter((m) => m.relationshipPending);
  const grouped = RELATIONSHIP_ORDER.reduce(
    (acc, rel) => {
      const relMembers = members.filter((m) =>
        getMemberRelationshipSection(m, rel, groupAdminUid)
      );
      if (relMembers.length > 0) {
        acc[rel] = relMembers;
      }
      return acc;
    },
    {} as Partial<Record<Relationship, FamilyMember[]>>
  );

  const hasContacts = pendingMembers.length > 0 || Object.keys(grouped).length > 0;

  const inviteButton =
    isAdmin && onInviteMember ? (
      <button
        type="button"
        onClick={onInviteMember}
        className="btn-secondary flex w-full items-center justify-center gap-2"
      >
        <UserPlus className="h-5 w-5" />
        Invite Member
      </button>
    ) : null;

  if (!hasContacts) {
    return (
      <div className="space-y-4">
        <div className="card text-center">
          <p className="text-navy/60">No family contacts in this group yet.</p>
        </div>
        {inviteButton}
      </div>
    );
  }

  return (
    <div className="space-y-6">
      {inviteButton && <div>{inviteButton}</div>}
      {pendingMembers.length > 0 && (
        <section>
          <h2 className="mb-3 text-sm font-semibold uppercase tracking-wide text-amber-700">
            Pending Assignment
          </h2>
          <div className="space-y-2">
            {pendingMembers.map((member) => {
              const isSelf = member.uid === currentUid;
              return (
                <div
                  key={member.id}
                  className="flex min-h-touch items-center justify-between rounded-xl border border-amber-200 bg-amber-50/50 px-4 py-3"
                >
                  <div className="flex items-center gap-3">
                    <Avatar name={member.displayName} photoURL={member.photoURL} />
                    <div>
                      <span className="text-base font-medium text-navy">
                        {member.displayName}
                        {isSelf ? ' (You)' : ''}
                      </span>
                      <p className="text-xs text-amber-700">Admin will assign relationship</p>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </section>
      )}
      {RELATIONSHIP_ORDER.map((rel) => {
        const relMembers = grouped[rel];
        if (!relMembers) return null;

        return (
          <section key={rel}>
            <h2 className="mb-3 text-sm font-semibold uppercase tracking-wide text-navy/50">
              {RELATIONSHIP_LABELS[rel]}
            </h2>
            <div className="space-y-2">
              {relMembers.map((member) => {
                const role = getFamilyMemberRole(member, groupAdminUid);
                const isSelf = member.uid === currentUid;
                return (
                  <div
                    key={member.id}
                    className="flex min-h-touch items-center justify-between rounded-xl border border-navy/10 bg-white px-4 py-3"
                  >
                    <div className="flex items-center gap-3">
                      <Avatar name={member.displayName} photoURL={member.photoURL} />
                      <div className="flex flex-col gap-1 sm:flex-row sm:items-center sm:gap-2">
                        <span className="text-base font-medium text-navy">
                          {member.displayName}
                          {isSelf ? ' (You)' : ''}
                        </span>
                        <RoleBadge role={role} />
                      </div>
                    </div>
                    {!isSelf && (
                      <div className="flex gap-2">
                        <button
                          type="button"
                          onClick={() => onCall(member, 'voice')}
                          className="flex min-h-touch min-w-touch items-center justify-center rounded-full bg-navy/10 text-navy transition-colors hover:bg-navy/20"
                          aria-label={`Voice call ${member.displayName}`}
                        >
                          <Phone className="h-5 w-5" />
                        </button>
                        <button
                          type="button"
                          onClick={() => onCall(member, 'video')}
                          className="flex min-h-touch min-w-touch items-center justify-center rounded-full bg-accent/15 text-accent transition-colors hover:bg-accent/25"
                          aria-label={`Video call ${member.displayName}`}
                        >
                          <Video className="h-5 w-5" />
                        </button>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          </section>
        );
      })}
    </div>
  );
}
