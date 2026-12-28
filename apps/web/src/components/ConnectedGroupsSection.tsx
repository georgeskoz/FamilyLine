'use client';

import { useFamilyMembers, FamilyGroup, FamilyMember } from '@familyline/shared';
import { useHiddenFromMe } from '@/components/Safety';
import { ContactList } from '@/components/ContactList';

interface ConnectedGroupPanelProps {
  group: FamilyGroup;
  currentUid: string;
  onCall: (member: FamilyMember, type: 'voice' | 'video') => void;
}

function ConnectedGroupPanel({ group, currentUid, onCall }: ConnectedGroupPanelProps) {
  const { members, loading } = useFamilyMembers(group.id);
  const { isBlocked } = useHiddenFromMe();

  return (
    <div className="rounded-xl border border-navy/10 bg-warm-cream/40 p-4">
      <h3 className="mb-3 text-base font-semibold text-navy">{group.name}</h3>
      {loading ? (
        <div className="flex justify-center py-6">
          <div className="h-6 w-6 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
        </div>
      ) : (
        <ContactList
          members={members.filter((m) => !isBlocked(m.uid))}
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

  if (connectedGroups.length === 0) return null;

  return (
    <section className="mt-8 space-y-4">
      <h2 className="text-lg font-semibold text-navy">Linked families</h2>
      {connectedGroups.map((group) => (
        <ConnectedGroupPanel
          key={group.id}
          group={group}
          currentUid={currentUid}
          onCall={onCall}
        />
      ))}
    </section>
  );
}
