import { Relationship } from './relationships';
import { User } from './types';

export const DEFAULT_MINOR_AGE_THRESHOLD = 18;

export function calcAge(dateOfBirth: string): number | null {
  if (!dateOfBirth) return null;
  const dob = new Date(dateOfBirth);
  if (Number.isNaN(dob.getTime())) return null;
  const today = new Date();
  let age = today.getFullYear() - dob.getFullYear();
  const monthDiff = today.getMonth() - dob.getMonth();
  if (monthDiff < 0 || (monthDiff === 0 && today.getDate() < dob.getDate())) {
    age--;
  }
  return age;
}

export function isUserMinor(
  user: Pick<User, 'dateOfBirth' | 'isMinor'>,
  threshold = DEFAULT_MINOR_AGE_THRESHOLD
): boolean {
  if (user.isMinor) return true;
  const age = calcAge(user.dateOfBirth ?? '');
  return age !== null && age < threshold;
}

export function minorFieldsFromDateOfBirth(
  dateOfBirth: string,
  threshold = DEFAULT_MINOR_AGE_THRESHOLD
): { dateOfBirth: string; isMinor: boolean } {
  const age = calcAge(dateOfBirth);
  return {
    dateOfBirth,
    isMinor: age !== null && age < threshold,
  };
}

export function isAssignableRelationship(relationship: Relationship): boolean {
  return relationship !== 'admin';
}
