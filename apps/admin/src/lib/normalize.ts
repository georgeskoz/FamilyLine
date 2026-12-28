import {
  AdminLog,
  User,
  UserRole,
  UserStatus,
  FamilyGroup,
  FamilyMember,
  FamilyGroupRole,
  Moment,
  Media,
  ConnectRequest,
  MinorJoinRequest,
  Report,
} from '@familyline/shared';

export function safeLower(value: string | undefined | null): string {
  return (value ?? '').toLowerCase();
}

export function displayField(value: string | undefined | null, fallback = '—'): string {
  const v = value?.trim();
  return v && v.length > 0 ? v : fallback;
}

export function normalizeUser(uid: string, data: Record<string, unknown>): User {
  const suspended = Boolean(data.suspended);
  const status = (data.status as UserStatus | undefined) ?? (suspended ? 'suspended' : 'active');
  return {
    uid,
    displayName: displayField(data.displayName as string | undefined, '—'),
    email: displayField(data.email as string | undefined, '—'),
    phone: displayField(data.phone as string | undefined, '—'),
    photoURL: String(data.photoURL ?? ''),
    role: (data.role as UserRole) ?? 'member',
    createdAt: Number(data.createdAt ?? 0),
    dateOfBirth: String(data.dateOfBirth ?? ''),
    isMinor: Boolean(data.isMinor),
    status,
    suspended,
    removedAt: Number(data.removedAt ?? 0),
  };
}

export function normalizeGroup(id: string, data: Record<string, unknown>): FamilyGroup {
  return {
    id,
    name: displayField(data.name as string | undefined, 'Unnamed family'),
    adminUid: String(data.adminUid ?? ''),
    memberUids: Array.isArray(data.memberUids) ? (data.memberUids as string[]) : [],
    inviteCode: String(data.inviteCode ?? '—'),
    createdAt: Number(data.createdAt ?? 0),
    connectedGroupIds: Array.isArray(data.connectedGroupIds)
      ? (data.connectedGroupIds as string[])
      : [],
    archived: Boolean(data.archived),
  };
}

export function normalizeFamilyMember(id: string, data: Record<string, unknown>): FamilyMember {
  const role =
    data.role === 'admin' || data.role === 'member' ? (data.role as FamilyGroupRole) : undefined;
  return {
    id,
    groupId: String(data.groupId ?? ''),
    uid: String(data.uid ?? ''),
    displayName: displayField(data.displayName as string | undefined, '—'),
    relationship: (data.relationship as FamilyMember['relationship']) ?? 'cousin',
    role,
    relationshipPending: Boolean(data.relationshipPending),
    photoURL: String(data.photoURL ?? ''),
  };
}

export function normalizeReport(id: string, data: Record<string, unknown>): Report {
  return {
    id,
    reporterUid: String(data.reporterUid ?? ''),
    reason: (data.reason as Report['reason']) ?? 'other',
    note: String(data.note ?? ''),
    status: data.status === 'handled' ? 'handled' : 'open',
    createdAt: Number(data.createdAt ?? 0),
    targetType: (data.targetType as Report['targetType']) ?? 'person',
    targetId: String(data.targetId ?? ''),
    reportedUid: String(data.reportedUid ?? ''),
    reportedName: displayField(data.reportedName as string | undefined, 'Unknown'),
    groupId: String(data.groupId ?? ''),
    text: String(data.text ?? ''),
    mediaUrl: String(data.mediaUrl ?? ''),
    mediaType: (data.mediaType as Report['mediaType']) ?? '',
    handledAt: Number(data.handledAt ?? 0),
  };
}

export function normalizeMoment(id: string, data: Record<string, unknown>): Moment {
  return {
    id,
    groupId: String(data.groupId ?? ''),
    senderUid: String(data.senderUid ?? ''),
    senderName: displayField(data.senderName as string | undefined, 'Unknown'),
    type: (data.type as Moment['type']) ?? 'photo',
    url: String(data.url ?? ''),
    duration: Number(data.duration ?? 0),
    createdAt: Number(data.createdAt ?? 0),
    flagged: Boolean(data.flagged),
    flagReason: String(data.flagReason ?? ''),
    moderationStatus: data.moderationStatus as Moment['moderationStatus'],
    thumbnailUrl: String(data.thumbnailUrl ?? data.url ?? ''),
  };
}

export function normalizeMedia(id: string, data: Record<string, unknown>): Media {
  return {
    id,
    albumId: String(data.albumId ?? ''),
    groupId: String(data.groupId ?? ''),
    uploaderUid: String(data.uploaderUid ?? ''),
    uploaderName: displayField(data.uploaderName as string | undefined, 'Unknown'),
    type: (data.type as Media['type']) ?? 'photo',
    url: String(data.url ?? ''),
    thumbnailUrl: String(data.thumbnailUrl ?? ''),
    caption: String(data.caption ?? ''),
    uploadedAt: Number(data.uploadedAt ?? 0),
    flagged: Boolean(data.flagged),
    flagReason: String(data.flagReason ?? ''),
    moderationStatus: data.moderationStatus as Media['moderationStatus'],
  };
}

export function normalizeConnectRequest(id: string, data: Record<string, unknown>): ConnectRequest {
  return {
    id,
    fromGroupId: String(data.fromGroupId ?? ''),
    fromGroupName: displayField(data.fromGroupName as string | undefined, '—'),
    toGroupId: String(data.toGroupId ?? ''),
    toGroupName: displayField(data.toGroupName as string | undefined, '—'),
    targetInviteCode: String(data.targetInviteCode ?? '—'),
    requestedByUid: String(data.requestedByUid ?? ''),
    requestedByName: displayField(data.requestedByName as string | undefined, '—'),
    status: (data.status as ConnectRequest['status']) ?? 'pending',
    createdAt: Number(data.createdAt ?? 0),
    reviewedByUid: String(data.reviewedByUid ?? ''),
    reviewedAt: Number(data.reviewedAt ?? 0),
    disconnectedAt: Number(data.disconnectedAt ?? 0),
  };
}

export function normalizeMinorRequest(id: string, data: Record<string, unknown>): MinorJoinRequest {
  return {
    id,
    userUid: String(data.userUid ?? ''),
    userName: displayField(data.userName as string | undefined, '—'),
    userEmail: displayField(data.userEmail as string | undefined, '—'),
    dateOfBirth: String(data.dateOfBirth ?? ''),
    groupId: String(data.groupId ?? ''),
    groupName: displayField(data.groupName as string | undefined, '—'),
    relationship: (data.relationship as MinorJoinRequest['relationship']) ?? undefined,
    requestedAt: Number(data.requestedAt ?? 0),
    status: (data.status as MinorJoinRequest['status']) ?? 'pending',
    reviewedByUid: String(data.reviewedByUid ?? ''),
    reviewedAt: Number(data.reviewedAt ?? 0),
    notes: String(data.notes ?? ''),
  };
}

export function normalizeLog(id: string, data: Record<string, unknown>): AdminLog {
  return {
    id,
    action: String(data.action ?? ''),
    adminUid: String(data.adminUid ?? ''),
    adminName: displayField(data.adminName as string | undefined, 'Admin'),
    targetId: String(data.targetId ?? ''),
    targetType: String(data.targetType ?? ''),
    details: String(data.details ?? ''),
    notes: String(data.notes ?? ''),
    timestamp: Number(data.timestamp ?? 0),
  };
}

/** What happened, as a sentence. Older entries may only have an action name. */
export function describeLog(log: AdminLog): string {
  const text = log.details || log.action.replace(/_/g, ' ');
  return text.charAt(0).toUpperCase() + text.slice(1);
}

export function getInitials(name: string): string {
  const parts = name.split(' ').filter(Boolean);
  if (parts.length === 0) return '?';
  if (parts.length === 1) return parts[0].charAt(0).toUpperCase();
  return (parts[0].charAt(0) + parts[parts.length - 1].charAt(0)).toUpperCase();
}

export function formatDate(ts: number): string {
  if (!ts) return '—';
  return new Date(ts).toLocaleDateString(undefined, {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  });
}

export function formatDateTime(ts: number): string {
  if (!ts) return '—';
  return new Date(ts).toLocaleString(undefined, {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
}
