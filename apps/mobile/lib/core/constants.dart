import '../models/family_member_model.dart';

const stunServers = [
  {'urls': 'stun:stun.l.google.com:19302'},
  {'urls': 'stun:stun1.l.google.com:19302'},
];

const maxMomentDurationSeconds = 30;
const maxFamilyCallQueueSize = 15;
const familyCallRingTimeoutSeconds = 30;
const callRingTimeoutMs = 45000;

const appName = 'FamilyLine';
const deepLinkScheme = 'familyline';

const relationshipLabels = {
  Relationship.admin: 'Group Admin',
  Relationship.parent: 'Parents',
  Relationship.sibling: 'Siblings',
  Relationship.uncleAunt: 'Uncles & Aunts',
  Relationship.cousin: 'Cousins',
  Relationship.nieceNephew: 'Nieces & Nephews',
  Relationship.inLaw: 'In-Laws',
};

const relationshipOrder = [
  Relationship.admin,
  Relationship.parent,
  Relationship.sibling,
  Relationship.uncleAunt,
  Relationship.cousin,
  Relationship.nieceNephew,
  Relationship.inLaw,
];

const pendingAssignmentLabel = 'Pending Assignment';

String familyMemberDocId(String uid, String groupId) => '${uid}__$groupId';

String formatDuration(int seconds) {
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

String formatGroupRosterCount(List<String> memberUids) {
  if (memberUids.length <= 1) return '1 admin';
  final others = memberUids.length - 1;
  return '1 admin · $others ${others == 1 ? 'member' : 'members'}';
}

String initialsFromName(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}
