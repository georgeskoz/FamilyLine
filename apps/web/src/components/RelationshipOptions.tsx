import { Relationship, relationshipChoices, relationshipName } from '@familyline/shared';

/** The choices inside a "How are you related?" list, under their headings. */
export function RelationshipOptions({ current }: { current?: Relationship }) {
  return relationshipChoices(current).map(({ label, relationships }) => (
    <optgroup key={label} label={label}>
      {relationships.map((relationship) => (
        <option key={relationship} value={relationship}>
          {relationshipName(relationship)}
        </option>
      ))}
    </optgroup>
  ));
}
