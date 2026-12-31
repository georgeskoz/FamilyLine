/** The headings people are grouped under, and the order a family call follows. */
export const RELATIONSHIP_LABELS = {
  admin: 'Group Admin',
  spouse: 'Spouses & Partners',
  parent: 'Parents',
  child: 'Children',
  sibling: 'Siblings',
  grandparent: 'Grandparents',
  grandchild: 'Grandchildren',
  uncle_aunt: 'Uncles & Aunts',
  cousin: 'Cousins',
  niece_nephew: 'Nieces & Nephews',
  in_law: 'In-Laws',
  godfamily: 'Godparents & Godchildren',
  other: 'Other Family & Friends',
} as const;

export type RelationshipCategory = keyof typeof RELATIONSHIP_LABELS;

export const RELATIONSHIP_ORDER = Object.keys(RELATIONSHIP_LABELS) as RelationshipCategory[];

interface RelationshipInfo {
  category: RelationshipCategory;
  label: string;
  /** From before the list named each one: kept, but no longer offered. */
  old?: true;
}

/**
 * How someone is related to a family. The keys are saved in Firestore and match
 * the app's `family_member_model.dart`: change both together.
 */
const RELATIONSHIPS = {
  admin: { category: 'admin', label: 'Family admin' },
  husband: { category: 'spouse', label: 'Husband' },
  wife: { category: 'spouse', label: 'Wife' },
  partner: { category: 'spouse', label: 'Partner' },
  mother: { category: 'parent', label: 'Mother' },
  father: { category: 'parent', label: 'Father' },
  stepmother: { category: 'parent', label: 'Stepmother' },
  stepfather: { category: 'parent', label: 'Stepfather' },
  guardian: { category: 'parent', label: 'Guardian' },
  daughter: { category: 'child', label: 'Daughter' },
  son: { category: 'child', label: 'Son' },
  stepdaughter: { category: 'child', label: 'Stepdaughter' },
  stepson: { category: 'child', label: 'Stepson' },
  sister: { category: 'sibling', label: 'Sister' },
  brother: { category: 'sibling', label: 'Brother' },
  half_sister: { category: 'sibling', label: 'Half-sister' },
  half_brother: { category: 'sibling', label: 'Half-brother' },
  stepsister: { category: 'sibling', label: 'Stepsister' },
  stepbrother: { category: 'sibling', label: 'Stepbrother' },
  grandmother: { category: 'grandparent', label: 'Grandmother' },
  grandfather: { category: 'grandparent', label: 'Grandfather' },
  great_grandmother: { category: 'grandparent', label: 'Great-grandmother' },
  great_grandfather: { category: 'grandparent', label: 'Great-grandfather' },
  granddaughter: { category: 'grandchild', label: 'Granddaughter' },
  grandson: { category: 'grandchild', label: 'Grandson' },
  great_granddaughter: { category: 'grandchild', label: 'Great-granddaughter' },
  great_grandson: { category: 'grandchild', label: 'Great-grandson' },
  aunt: { category: 'uncle_aunt', label: 'Aunt' },
  uncle: { category: 'uncle_aunt', label: 'Uncle' },
  great_aunt: { category: 'uncle_aunt', label: 'Great-aunt' },
  great_uncle: { category: 'uncle_aunt', label: 'Great-uncle' },
  cousin: { category: 'cousin', label: 'Cousin' },
  niece: { category: 'niece_nephew', label: 'Niece' },
  nephew: { category: 'niece_nephew', label: 'Nephew' },
  mother_in_law: { category: 'in_law', label: 'Mother-in-law' },
  father_in_law: { category: 'in_law', label: 'Father-in-law' },
  daughter_in_law: { category: 'in_law', label: 'Daughter-in-law' },
  son_in_law: { category: 'in_law', label: 'Son-in-law' },
  sister_in_law: { category: 'in_law', label: 'Sister-in-law' },
  brother_in_law: { category: 'in_law', label: 'Brother-in-law' },
  godmother: { category: 'godfamily', label: 'Godmother' },
  godfather: { category: 'godfamily', label: 'Godfather' },
  goddaughter: { category: 'godfamily', label: 'Goddaughter' },
  godson: { category: 'godfamily', label: 'Godson' },
  other: { category: 'other', label: 'Other relative' },
  family_friend: { category: 'other', label: 'Family friend' },
  parent: { category: 'parent', label: 'Parent', old: true },
  sibling: { category: 'sibling', label: 'Brother or sister', old: true },
  uncle_aunt: { category: 'uncle_aunt', label: 'Uncle or aunt', old: true },
  niece_nephew: { category: 'niece_nephew', label: 'Niece or nephew', old: true },
  in_law: { category: 'in_law', label: 'In-law', old: true },
} satisfies Record<string, RelationshipInfo>;

export type Relationship = keyof typeof RELATIONSHIPS;

/** A newer app may save one this version does not know. */
function relationshipInfo(relationship: Relationship | undefined): RelationshipInfo {
  const all: Record<string, RelationshipInfo> = RELATIONSHIPS;
  return all[relationship ?? 'other'] ?? RELATIONSHIPS.other;
}

export const relationshipCategory = (relationship: Relationship | undefined) =>
  relationshipInfo(relationship).category;

/** One person's relationship, such as "Mother-in-law". */
export const relationshipName = (relationship: Relationship | undefined) =>
  relationshipInfo(relationship).label;

/** What to choose from under each heading, and `current` if it is an older one. */
export function relationshipChoices(current?: Relationship | '') {
  return RELATIONSHIP_ORDER.filter((category) => category !== 'admin').map((category) => ({
    label: RELATIONSHIP_LABELS[category],
    relationships: (Object.keys(RELATIONSHIPS) as Relationship[]).filter((key) => {
      const info = relationshipInfo(key);
      return info.category === category && (!info.old || key === current);
    }),
  }));
}
