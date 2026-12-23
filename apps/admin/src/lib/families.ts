import type { FamilyGroup, FamilyMember } from '@familyline/shared';

/**
 * Linking two families copies everyone onto both rosters (`memberUids`), but
 * only a family's own people have a familyMembers record for it.
 */
export function ownPeople(
  group: Pick<FamilyGroup, 'id' | 'adminUid'>,
  memberships: Pick<FamilyMember, 'groupId' | 'uid'>[]
): Set<string> {
  const uids = memberships.filter((m) => m.groupId === group.id).map((m) => m.uid);
  return new Set(group.adminUid ? [group.adminUid, ...uids] : uids);
}

/**
 * Who should leave `group`'s roster when it is unlinked from `other`: people it
 * only has because of `other`. Anyone with no family record anywhere is kept,
 * because older accounts lack one and must not lose their family.
 */
export function peopleToUnlink(
  group: FamilyGroup,
  other: FamilyGroup,
  families: FamilyGroup[],
  memberships: Pick<FamilyMember, 'groupId' | 'uid'>[]
): string[] {
  const staying = ownPeople(group, memberships);
  for (const id of group.connectedGroupIds ?? []) {
    const linked = id === other.id ? undefined : families.find((f) => f.id === id);
    if (linked) ownPeople(linked, memberships).forEach((uid) => staying.add(uid));
  }
  const otherOwn = ownPeople(other, memberships);
  const recorded = new Set(memberships.map((m) => m.uid));
  return group.memberUids.filter(
    (uid) =>
      !staying.has(uid) &&
      other.memberUids.includes(uid) &&
      (otherOwn.has(uid) || recorded.has(uid))
  );
}

export function peopleCount(n: number): string {
  return `${n} ${n === 1 ? 'person' : 'people'}`;
}

export function rosterSummary(group: FamilyGroup, memberships: FamilyMember[]): string {
  const own = ownPeople(group, memberships);
  const linked = group.memberUids.filter((uid) => !own.has(uid)).length;
  return linked > 0
    ? `${peopleCount(own.size)}, plus ${linked} from linked families`
    : peopleCount(own.size);
}
