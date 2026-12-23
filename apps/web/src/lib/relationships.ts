import type { Relationship } from '@familyline/shared';

/** One person's relationship, for choices like "I'm a…". */
export const RELATIONSHIP_CHOICE_LABELS: Record<Exclude<Relationship, 'admin'>, string> = {
  parent: 'Parent',
  sibling: 'Brother or sister',
  uncle_aunt: 'Uncle or aunt',
  cousin: 'Cousin',
  niece_nephew: 'Niece or nephew',
  in_law: 'In-law',
};
