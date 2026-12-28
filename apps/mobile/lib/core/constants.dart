import 'dart:math';

import '../models/family_member_model.dart';
import '../models/user_model.dart';

const stunServers = [
  {
    'urls': [
      'stun:stun.l.google.com:19302',
      'stun:stun1.l.google.com:19302',
      'stun:stun2.l.google.com:19302',
    ],
  },
];

const turnUrl = String.fromEnvironment('TURN_URL');
const turnUsername = String.fromEnvironment('TURN_USERNAME');
const turnCredential = String.fromEnvironment('TURN_CREDENTIAL');

/// STUN always; TURN only when built with --dart-define=TURN_URL=turn:host:3478
/// (plus TURN_USERNAME / TURN_CREDENTIAL). Without TURN, two phones behind
/// strict or cellular NATs cannot connect.
List<Map<String, dynamic>> buildIceServers({
  String turn = turnUrl,
  String username = turnUsername,
  String credential = turnCredential,
}) {
  return [
    ...stunServers,
    if (turn.isNotEmpty)
      {
        'urls': turn.split(',').map((u) => u.trim()).where((u) => u.isNotEmpty).toList(),
        'username': username,
        'credential': credential,
      },
  ];
}

const maxMomentDurationSeconds = 30;
const maxChatMessageLength = 2000;
const maxChatVoiceSeconds = 120;
const maxChatVideoSeconds = 60;
const maxFamilyCallQueueSize = 15;
const familyCallRingTimeoutSeconds = 30;
const callRingTimeoutMs = 45000;
const doorbellCooldownMs = 20000;
const doorbellRingTimeoutMs = 45000;
const maxAnnouncementTitleLength = 120;
const maxAnnouncementCustomTitleLength = 40;
const maxAnnouncementBodyLength = 4000;
const maxAnnouncementMedia = 6;

const appName = 'FamilyLine';

/// Public pages, kept in the repository's `site` folder.
const siteUrl = 'https://familyline-51af8.web.app';
const privacyUrl = '$siteUrl/privacy';
const termsUrl = '$siteUrl/terms';
const supportUrl = '$siteUrl/support';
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

/// One person's relationship, for "I am a…" choices.
const relationshipChoiceLabels = {
  Relationship.parent: 'Parent',
  Relationship.sibling: 'Brother or sister',
  Relationship.uncleAunt: 'Uncle or aunt',
  Relationship.cousin: 'Cousin',
  Relationship.nieceNephew: 'Niece or nephew',
  Relationship.inLaw: 'In-law',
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

/// Where someone who is invited gets the iPhone app. The page sends them to
/// TestFlight or the App Store, so invites never need an app update.
const appInstallUrl = '$siteUrl/get';

const pendingAssignmentLabel = 'New members';
const defaultMinorAgeThreshold = 18;
const _inviteCodeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

String familyMemberDocId(String uid, String groupId) => '${uid}__$groupId';

String conversationIdFor(String uidA, String uidB) {
  final ids = [uidA, uidB]..sort();
  return '${ids[0]}__${ids[1]}';
}

String generateInviteCode() {
  final random = Random.secure();
  return List.generate(
    6,
    (_) => _inviteCodeChars[random.nextInt(_inviteCodeChars.length)],
  ).join();
}

String normalizeInviteCode(String code) {
  return code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
}

bool dateOfBirthIsMinor(String dateOfBirth, {int threshold = defaultMinorAgeThreshold}) {
  if (dateOfBirth.isEmpty) return false;
  final parsed = DateTime.tryParse(dateOfBirth);
  if (parsed == null) return false;
  final now = DateTime.now();
  var age = now.year - parsed.year;
  if (now.month < parsed.month ||
      (now.month == parsed.month && now.day < parsed.day)) {
    age--;
  }
  return age < threshold;
}

bool isUserMinor(UserModel user, {int threshold = defaultMinorAgeThreshold}) {
  if (user.isMinor == true) return true;
  return dateOfBirthIsMinor(user.dateOfBirth ?? '', threshold: threshold);
}

String formatDuration(int seconds) {
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

String formatGroupRosterCount(List<String> memberUids) {
  final count = memberUids.length;
  return count <= 1 ? 'Just you so far' : '$count people';
}

String initialsFromName(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}
