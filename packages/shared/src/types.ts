export type UserRole = 'member' | 'admin' | 'super_admin';
export type UserStatus = 'active' | 'suspended';

export interface User {
  uid: string;
  displayName: string;
  phone: string;
  email: string;
  photoURL: string;
  role: UserRole;
  createdAt: number;
  dateOfBirth?: string;
  isMinor?: boolean;
  status?: UserStatus;
  suspended?: boolean;
  /** Set when an admin removed this person. Their account is also suspended. */
  removedAt?: number;
  notificationsEnabled?: boolean;
  /** Which terms they agreed to (a TERMS_VERSION), and when. */
  acceptedTerms?: string;
  acceptedTermsAt?: number;
  /** People who may not call or message this person: uid to the name they had. */
  blockedPeople?: Record<string, string>;
  /** Ids of things this person reported and no longer sees. */
  hiddenContent?: string[];
}

export interface FamilyGroup {
  id: string;
  name: string;
  adminUid: string;
  memberUids: string[];
  inviteCode: string;
  createdAt: number;
  archived?: boolean;
  connectedGroupIds?: string[];
}

export type Relationship =
  | 'admin'
  | 'parent'
  | 'sibling'
  | 'uncle_aunt'
  | 'cousin'
  | 'niece_nephew'
  | 'in_law';

export type FamilyGroupRole = 'admin' | 'member';

export interface FamilyMember {
  id: string;
  groupId: string;
  uid: string;
  displayName: string;
  relationship: Relationship;
  role?: FamilyGroupRole;
  relationshipPending?: boolean;
  phone?: string;
  photoURL?: string;
  joinedAt?: number;
}

export type MomentType = 'voice' | 'video' | 'photo';

export interface Moment {
  id: string;
  groupId: string;
  senderUid: string;
  senderName: string;
  type: MomentType;
  url: string;
  duration: number;
  createdAt: number;
  flagged?: boolean;
  flagReason?: string;
  moderationStatus?: 'pending' | 'approved' | 'removed';
  thumbnailUrl?: string;
}

export interface Media {
  id: string;
  albumId: string;
  groupId: string;
  uploaderUid: string;
  uploaderName?: string;
  type: 'photo' | 'video';
  url: string;
  thumbnailUrl: string;
  caption: string;
  uploadedAt: number;
  flagged: boolean;
  flagReason?: string;
  moderationStatus?: 'pending' | 'approved' | 'removed';
}

export interface Album {
  id: string;
  groupId: string;
  name: string;
  description?: string;
  coverUrl?: string;
  createdByUid: string;
  createdByName: string;
  createdAt: number;
  mediaCount?: number;
}

export interface MinorJoinRequest {
  id: string;
  userUid: string;
  userName?: string;
  userEmail?: string;
  dateOfBirth?: string;
  groupId: string;
  groupName?: string;
  relationship?: Relationship;
  requestedAt: number;
  status: 'pending' | 'approved' | 'rejected';
  reviewedByUid?: string;
  reviewedAt?: number;
  notes?: string;
}

export type CallType = 'voice' | 'video';
/** WebRTC peer connection status */
export type CallStatus = 'ringing' | 'active' | 'ended';
/** Firestore callSessions document status */
export type CallSessionStatus = 'ringing' | 'active' | 'ended' | 'no_answer' | 'skipped';

export interface CallSession {
  id: string;
  /** Links all attempts in one sequential family call */
  queueSessionId?: string;
  groupId: string;
  callerUid: string;
  callerName: string;
  /** Single receiver for 1:1 and sequential family call attempts */
  receiverUid?: string;
  receiverName?: string;
  /** Legacy / multi-receiver field (kept for compatibility) */
  receiverUids: string[];
  type: CallType;
  status: CallSessionStatus;
  startedAt: number;
  answeredAt?: number | null;
  endedAt?: number | null;
  sequentialFamilyCall?: boolean;
  queuePosition?: number;
  queueSize?: number;
}

export type ConnectRequestStatus = 'pending' | 'accepted' | 'rejected';

export interface ConnectRequest {
  id: string;
  fromGroupId: string;
  fromGroupName: string;
  toGroupId: string;
  toGroupName: string;
  targetInviteCode: string;
  requestedByUid?: string;
  requestedByName?: string;
  status: ConnectRequestStatus;
  createdAt: number;
  reviewedByUid?: string;
  reviewedAt?: number;
  /**
   * Set when an admin unlinked the families. The status goes back to
   * 'rejected' so that either family can ask again.
   */
  disconnectedAt?: number;
}

/** Something a member reported from the app. */
export interface Report {
  id: string;
  /** Empty once the person who reported it deleted their account. */
  reporterUid: string;
  reason: 'bullying' | 'sexual' | 'violence' | 'child' | 'other';
  note: string;
  status: 'open' | 'handled';
  createdAt: number;
  targetType: 'moment' | 'media' | 'announcement' | 'message' | 'person';
  targetId: string;
  reportedUid: string;
  reportedName: string;
  groupId: string;
  text: string;
  mediaUrl: string;
  mediaType: '' | 'photo' | 'video' | 'voice';
  handledAt?: number;
}

export interface AdminLog {
  id: string;
  action: string;
  adminUid: string;
  adminName: string;
  targetId: string;
  targetType: string;
  details: string;
  notes?: string;
  timestamp: number;
}

export interface AppConfig {
  id: string;
  notificationTemplates: {
    invite: string;
    call: string;
    moment: string;
    connectRequest: string;
    welcomeEmail?: string;
    inviteEmail?: string;
    doorbell?: string;
  };
  maxMomentDuration: number;
  maintenanceMode: boolean;
  minorAgeThreshold?: number;
  defaultInviteExpiryDays?: number;
}

export interface DashboardStats {
  totalGroups: number;
  totalUsers: number;
  activeCalls: number;
  recentMoments: number;
}

export interface DailyCallStat {
  date: string;
  count: number;
}

export interface GroupActivityStat {
  groupId: string;
  groupName: string;
  callCount: number;
}

/** 1:1 private conversation between two family members. */
export interface Conversation {
  id: string;
  participantUids: string[];
  groupId: string;
  participantNames: Record<string, string>;
  participantPhotos: Record<string, string>;
  lastMessageText: string;
  lastSenderUid: string;
  lastMessageAt: number;
  unreadCounts: Record<string, number>;
  /** Per-user archive flags (WhatsApp-style). */
  archivedBy?: Record<string, boolean>;
  createdAt: number;
}

export type ChatMessageType = 'text' | 'voice' | 'photo' | 'video';

export interface ChatReplyTo {
  messageId: string;
  senderName: string;
  preview: string;
}

/** Direct message in a private conversation. */
export interface ChatMessage {
  id: string;
  conversationId: string;
  senderUid: string;
  recipientUid: string;
  type: ChatMessageType;
  text: string;
  url?: string;
  thumbnailUrl?: string;
  duration?: number;
  replyTo?: ChatReplyTo | null;
  reactions?: Record<string, string[]>;
  readBy?: string[];
  createdAt: number;
  read: boolean;
}

export const CHAT_REACTION_EMOJIS = ['❤️', '😂', '😮', '😢', '🙏', '👍'] as const;

export type DoorbellStatus = 'ringing' | 'acknowledged' | 'dismissed' | 'expired';

export interface DoorbellEvent {
  id: string;
  groupId: string;
  groupName: string;
  ringerUid: string;
  ringerName: string;
  createdAt: number;
  status: DoorbellStatus;
  acknowledgedByUid?: string;
  acknowledgedByName?: string;
  acknowledgedAt?: number;
}

export type AnnouncementCategory =
  | 'birth'
  | 'wedding'
  | 'passing'
  | 'celebration'
  | 'other'
  | 'custom';

export type AnnouncementMediaType = 'photo' | 'flyer';

export interface AnnouncementMedia {
  type: AnnouncementMediaType;
  url: string;
  fileName?: string;
}

/** Structured event info — fields used depend on category. */
export interface AnnouncementEventDetails {
  rsvpEnabled?: boolean;
  eventDateMs?: number;
  eventTimeText?: string;
  locationName?: string;
  locationAddress?: string;
  /** Couple, birthday person, baby, or deceased name(s). */
  honoreeNames?: string;
  ceremonyLocation?: string;
  ceremonyTime?: string;
  receptionLocation?: string;
  receptionTime?: string;
  visitationLocation?: string;
  visitationTime?: string;
  burialLocation?: string;
  burialTime?: string;
  flowersOrDonations?: string;
  rsvpDeadlineMs?: number;
}

export type AnnouncementRsvpStatus = 'yes' | 'no' | 'maybe';

export interface AnnouncementRsvp {
  uid: string;
  displayName: string;
  status: AnnouncementRsvpStatus;
  guestCount: number;
  attendingCeremony?: boolean;
  attendingReception?: boolean;
  note?: string;
  updatedAt: number;
}

export interface Announcement {
  id: string;
  groupId: string;
  groupName: string;
  authorUid: string;
  authorName: string;
  title: string;
  body: string;
  category: AnnouncementCategory;
  /** User-defined type label when category is `custom` (max 40 chars). */
  customTitle?: string;
  eventDetails?: AnnouncementEventDetails;
  pinned: boolean;
  media: AnnouncementMedia[];
  createdAt: number;
  originAnnouncementId?: string;
  /** Missing means the family only. */
  visibility?: 'family' | 'everyone';
  sharedFromGroupId?: string;
  sharedFromGroupName?: string;
}
