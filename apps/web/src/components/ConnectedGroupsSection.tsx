'use client';

import { Link2 } from 'lucide-react';
import { useFamilyMembers, FamilyGroup, FamilyMember } from '@familyline/shared';
import { ContactList } from '@/components/ContactList';

interface ConnectedGroupPanelProps {
  group: FamilyGroup;
  currentUid: string;
  onCall: (member: FamilyMember, type: 'voice' | 'video') => void;
}

function ConnectedGroupPanel({ group, currentUid, onCall }: ConnectedGroupPanelProps) {
  const { members, loading } = useFamilyMembers(group.id);

  return (
    <div className="rounded-xl border border-navy/10 bg-warm-cream/40 p-4">
      <h3 className="mb-3 text-base font-semibold text-navy">{group.name}</h3>
      {loading ? (
        <div className="flex justify-center py-6">
          <div className="h-6 w-6 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
        </div>
      ) : (
        <ContactList
          members={members}
          groupAdminUid={group.adminUid}
          currentUid={currentUid}
          onCall={onCall}
        />
      )}
    </div>
  );
}

interface ConnectedGroupsSectionProps {
  activeGroup: FamilyGroup | undefined;
  groups: FamilyGroup[];
  currentUid: string;
  onCall: (member: FamilyMember, type: 'voice' | 'video') => void;
}

export function ConnectedGroupsSection({
  activeGroup,
  groups,
  currentUid,
  onCall,
}: ConnectedGroupsSectionProps) {
  const connectedGroups = (activeGroup?.connectedGroupIds ?? [])
    .map((groupId) => groups.find((g) => g.id === groupId))
    .filter(Boolean) as FamilyGroup[];

  return (
    <section className="mt-8 space-y-4">
      <div>
        <h2 className="text-lg font-semibold text-navy">Connected Families</h2>
        <p className="text-sm text-navy/60">
          These linked family groups can call and video chat with your family.
        </p>
      </div>

      {connectedGroups.length === 0 ? (
        <div className="card py-10 text-center">
          <Link2 className="mx-auto mb-3 h-12 w-12 text-navy/20" />
          <p className="text-navy/60">
            No connected families yet. Use Connect Families to link with another group.
          </p>
        </div>
      ) : (
        connectedGroups.map((group) => (
          <ConnectedGroupPanel
            key={group.id}
            group={group}
            currentUid={currentUid}
            onCall={onCall}
          />
        ))
      )}
    </section>
  );
}
