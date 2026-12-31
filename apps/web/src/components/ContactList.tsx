'use client';

import Link from 'next/link';
import { MessageCircle, Phone, UserPlus, Video } from 'lucide-react';
import {
  FamilyMember,
  RELATIONSHIP_LABELS,
  RELATIONSHIP_ORDER,
  RelationshipCategory,
  linkablePhoto,
  relationshipCategory,
  getFamilyMemberRole,
} from '@familyline/shared';
import { Avatar } from '@/components/Avatar';

interface ContactListProps {
  members: FamilyMember[];
  /** Your own family's id. Leave out for linked families, which can only be called. */
  groupId?: string;
  groupAdminUid: string;
  currentUid: string;
  isAdmin?: boolean;
  onInviteMember?: () => void;
  onCall: (member: FamilyMember, type: 'voice' | 'video') => void;
}

const ACTION =
  'flex min-h-touch flex-1 items-center justify-center gap-2 rounded-lg text-[15px] font-semibold transition-colors hover:bg-warm-cream';

function chatHref(member: FamilyMember, groupId?: string): string {
  const params = new URLSearchParams({ name: member.displayName });
  const photo = linkablePhoto(member.photoURL);
  if (photo) params.set('photo', photo);
  if (groupId) params.set('groupId', groupId);
  return `/chat/${member.uid}?${params.toString()}`;
}

export function PersonCard({
  member,
  groupId,
  onCall,
}: {
  member: FamilyMember;
  groupId?: string;
  onCall: (member: FamilyMember, type: 'voice' | 'video') => void;
}) {
  return (
    <div className="rounded-xl border border-navy/10 bg-white px-3 pb-1 pt-3">
      <div className="flex items-center gap-3 px-1">
        <Avatar name={member.displayName} photoURL={member.photoURL} />
        <span className="text-lg font-semibold text-navy">{member.displayName}</span>
      </div>
      <div className="mt-1 flex">
        {groupId && (
          <Link
            href={chatHref(member, groupId)}
            className={`${ACTION} text-navy`}
            aria-label={`Message ${member.displayName}`}
          >
            <MessageCircle className="h-5 w-5" />
            Message
          </Link>
        )}
        <button
          type="button"
          onClick={() => onCall(member, 'voice')}
          className={`${ACTION} text-green-700`}
          aria-label={`Call ${member.displayName}`}
        >
          <Phone className="h-5 w-5" />
          Call
        </button>
        <button
          type="button"
          onClick={() => onCall(member, 'video')}
          className={`${ACTION} text-blue-700`}
          aria-label={`Video call ${member.displayName}`}
        >
          <Video className="h-5 w-5" />
          Video
        </button>
      </div>
    </div>
  );
}

function getMemberRelationshipSection(
  member: FamilyMember,
  rel: RelationshipCategory,
  groupAdminUid: string
): boolean {
  if (member.relationshipPending) return false;
  const role = getFamilyMemberRole(member, groupAdminUid);
  if (rel === 'admin') {
    return role === 'admin';
  }
  return relationshipCategory(member.relationship) === rel && role !== 'admin';
}

export function ContactList({
  members,
  groupId,
  groupAdminUid,
  currentUid,
  isAdmin = false,
  onInviteMember,
  onCall,
}: ContactListProps) {
  const others = members.filter((m) => m.uid !== currentUid);
  const pendingMembers = others.filter((m) => m.relationshipPending);
  const grouped = RELATIONSHIP_ORDER.reduce(
    (acc, rel) => {
      const relMembers = others.filter((m) => getMemberRelationshipSection(m, rel, groupAdminUid));
      if (relMembers.length > 0) {
        acc[rel] = relMembers;
      }
      return acc;
    },
    {} as Partial<Record<RelationshipCategory, FamilyMember[]>>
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
        Invite someone
      </button>
    ) : null;

  if (!hasContacts) {
    return (
      <div className="space-y-4">
        <div className="card text-center">
          <p className="text-lg font-semibold text-navy">It’s just you so far</p>
          <p className="mt-1 text-navy/70">
            {inviteButton
              ? 'Invite your family and they’ll show up here, ready to call or message.'
              : 'When your family joins, they’ll show up here.'}
          </p>
        </div>
        {inviteButton}
      </div>
    );
  }

  return (
    <div className="space-y-6">
      {pendingMembers.length > 0 && (
        <section>
          <h2 className="mb-1 text-lg font-bold text-navy">New members</h2>
          <p className="mb-3 text-sm text-navy/70">
            {isAdmin ? (
              <Link href="/settings" className="font-semibold underline">
                Choose how they’re related
              </Link>
            ) : (
              'Your family admin will choose how they’re related.'
            )}
          </p>
          <div className="space-y-2">
            {pendingMembers.map((member) => (
              <PersonCard key={member.id} member={member} groupId={groupId} onCall={onCall} />
            ))}
          </div>
        </section>
      )}
      {RELATIONSHIP_ORDER.map((rel) => {
        const relMembers = grouped[rel];
        if (!relMembers) return null;

        return (
          <section key={rel}>
            <h2 className="mb-3 text-lg font-bold text-navy">{RELATIONSHIP_LABELS[rel]}</h2>
            <div className="space-y-2">
              {relMembers.map((member) => (
                <PersonCard key={member.id} member={member} groupId={groupId} onCall={onCall} />
              ))}
            </div>
          </section>
        );
      })}
      {inviteButton}
    </div>
  );
}
