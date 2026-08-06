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
