import {
  Relationship,
  FamilyGroupRole,
  FamilyMember,
  Announcement,
  AnnouncementCategory,
} from './types';

export const STUN_SERVERS: RTCIceServer[] = [
  { urls: 'stun:stun.l.google.com:19302' },
  { urls: 'stun:stun1.l.google.com:19302' },
  { urls: 'stun:stun2.l.google.com:19302' },
];

export const MAX_MOMENT_DURATION_SECONDS = 30;
export const MAX_CHAT_MESSAGE_LENGTH = 2000;
export const MAX_CHAT_VOICE_SECONDS = 120;
export const MAX_CHAT_VIDEO_SECONDS = 60;

/** Deterministic conversation id for a pair of family members. */
export function conversationIdFor(uidA: string, uidB: string): string {
  return [uidA, uidB].sort().join('__');
}

export const FAMILY_CALL_RING_TIMEOUT_SECONDS = 30;
/**
 * How many people can be on a family call, with the caller. Each device sends
 * its sound and picture to every other one, so more would be too much for
 * mobile data. The same as in the app.
 */
export const MAX_ON_VOICE_CALL = 8;
export const MAX_ON_VIDEO_CALL = 4;
/** Max members in a sequential "Call Entire Family" session. */
export const MAX_FAMILY_CALL_QUEUE_SIZE = 15;

/** Ring timeout before auto-skipping to the next family member. */

export const RELATIONSHIP_LABELS: Record<Relationship, string> = {
  admin: 'Group Admin',
  parent: 'Parents',
  sibling: 'Siblings',
  uncle_aunt: 'Uncles & Aunts',
  cousin: 'Cousins',
  niece_nephew: 'Nieces & Nephews',
  in_law: 'In-Laws',
};

export const RELATIONSHIP_ORDER: Relationship[] = [
  'admin',
  'parent',
  'sibling',
  'uncle_aunt',
  'cousin',
  'niece_nephew',
  'in_law',
];

/** Relationships a group admin can assign to members (excludes admin). */
export const ASSIGNABLE_RELATIONSHIPS: Relationship[] = RELATIONSHIP_ORDER.filter(
  (rel) => rel !== 'admin'
);

export function familyMemberDocId(uid: string, groupId: string): string {
  return `${uid}__${groupId}`;
}

export const GROUP_ROLE_LABELS: Record<FamilyGroupRole, string> = {
  admin: 'Admin',
  member: 'Member',
};

export function getFamilyMemberRole(
  member: Pick<FamilyMember, 'uid' | 'role'>,
  groupAdminUid: string
): FamilyGroupRole {
  if (member.role === 'admin' || member.role === 'member') {
    return member.role;
  }
  return member.uid === groupAdminUid ? 'admin' : 'member';
}

export function formatGroupRosterCount(memberUids: string[]): string {
  if (memberUids.length <= 1) return '1 admin';
  const others = memberUids.length - 1;
  return `1 admin · ${others} ${others === 1 ? 'member' : 'members'}`;
}

export const DEFAULT_NOTIFICATION_TEMPLATES = {
  invite: 'You have been invited to join {groupName} on FamilyLine!',
  call: '{callerName} is calling you on FamilyLine.',
  moment: '{senderName} shared a family moment in {groupName}.',
  connectRequest: '{fromGroupName} wants to connect families with {toGroupName}.',
  doorbell: '{ringerName} rang the doorbell in {groupName}.',
  welcomeEmail: 'Welcome to FamilyLine! We are glad to have you join our family community.',
  inviteEmail:
    'You have been invited to join {groupName} on FamilyLine. Use invite code {inviteCode} to get started.',
};

export function generateInviteCode(): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  // The code is what lets someone into a family, so it must not be guessable.
  // 256 is a multiple of chars.length (32), so the modulo adds no bias.
  const bytes = crypto.getRandomValues(new Uint8Array(6));
  return Array.from(bytes, (byte) => chars.charAt(byte % chars.length)).join('');
}

export function formatDuration(seconds: number): string {
  const mins = Math.floor(seconds / 60);
  const secs = seconds % 60;
  return `${mins}:${secs.toString().padStart(2, '0')}`;
}

export function formatRelativeTime(timestamp: number): string {
  const diff = Date.now() - timestamp;
  const minutes = Math.floor(diff / 60000);
  const hours = Math.floor(diff / 3600000);
  const days = Math.floor(diff / 86400000);

  if (minutes < 1) return 'Just now';
  if (minutes < 60) return `${minutes}m ago`;
  if (hours < 24) return `${hours}h ago`;
  if (days < 7) return `${days}d ago`;
  return new Date(timestamp).toLocaleDateString();
}

export const MAX_ANNOUNCEMENT_TITLE_LENGTH = 120;
export const MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH = 40;
export const MAX_ANNOUNCEMENT_BODY_LENGTH = 4000;

/** Categories offered when creating a new announcement. */
export const CREATE_ANNOUNCEMENT_CATEGORIES: AnnouncementCategory[] = [
  'birth',
  'wedding',
  'passing',
  'celebration',
  'custom',
];

export const ANNOUNCEMENT_CATEGORY_LABELS: Record<AnnouncementCategory, string> = {
  birth: 'Birth',
  wedding: 'Wedding',
  passing: 'Loss in the family',
  celebration: 'Birthday',
  other: 'Family news',
  custom: 'Something else',
};

/** Badge text — uses customTitle when category is custom. */
export function announcementBadgeLabel(
  announcement: Pick<Announcement, 'category' | 'customTitle'>
): string {
  if (announcement.category === 'custom') {
    const custom = announcement.customTitle?.trim() ?? '';
    if (custom) return custom;
  }
  return ANNOUNCEMENT_CATEGORY_LABELS[announcement.category];
}

/**
 * The date on the terms in `site/`. Changing it asks everyone to agree again.
 * The same as `termsVersion` in the app's `core/constants.dart`.
 */
export const TERMS_VERSION = '2026-12-29';
