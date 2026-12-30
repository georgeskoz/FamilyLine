import 'dart:math';

import '../l10n/l10n.dart';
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

const maxMomentDurationSeconds = 30;
const maxChatMessageLength = 2000;
const maxChatVoiceSeconds = 120;
const maxChatVideoSeconds = 60;
const maxFamilyCallQueueSize = 15;
const callRingTimeoutMs = 45000;
const familyCallRingTimeoutSeconds = 30;
const familyCallSetupTimeout = Duration(seconds: 20);

/// How many people can be on a family call, with the caller. Each phone sends
/// its sound and picture to every other phone, so more would be too much for
/// mobile data. The same as in the shared package.
const maxOnVoiceCall = 8;
const maxOnVideoCall = 4;
const doorbellCooldownMs = 20000;
const doorbellRingTimeoutMs = 45000;

/// How long Home tells the person who rang what the answer was.
const doorbellAnswerShownMs = 10 * 60 * 1000;

/// The messages the quick replies "Coming" and "Later" send. Saved in English,
/// translated by `savedMessageText`, and the same as on the website.
const comingMessage =
    'I can’t right now, but I’ll join you or call you in a moment.';
const laterMessage = 'I’m not available now. I’ll get back to you later.';
const maxAnnouncementTitleLength = 120;
const maxAnnouncementCustomTitleLength = 40;
const maxAnnouncementBodyLength = 4000;
const maxAnnouncementMedia = 6;

const appName = 'FamilyLine';

/// Public pages, kept in the repository's `site` folder.
const siteUrl = 'https://familyline-51af8.web.app';
String get privacyUrl => _page('privacy');
String get termsUrl => _page('terms');
String get supportUrl => _page('support');
String get rulesUrl => _page('rules');

/// The French pages are in `site/fr`, under the same names.
String _page(String name) =>
    l10n.localeName.startsWith('fr') ? '$siteUrl/fr/$name' : '$siteUrl/$name';

/// The date on the terms in `site/`. Changing it asks everyone to agree again.
/// The same as `TERMS_VERSION` in the shared package.
const termsVersion = '2026-12-29';
/// The website's server, which rings phones whose app is closed.
const ringPhonesUrl = 'https://www.familylineapp.com/api/calls/ring';
const deepLinkScheme = 'familyline';

Map<Relationship, String> get relationshipLabels => {
  Relationship.admin: l10n.groupAdmin,
  Relationship.parent: l10n.parents,
  Relationship.sibling: l10n.siblings,
  Relationship.uncleAunt: l10n.unclesAunts,
  Relationship.cousin: l10n.cousins,
  Relationship.nieceNephew: l10n.niecesNephews,
  Relationship.inLaw: l10n.inLaws,
};

/// One person's relationship, for "I am a…" choices.
Map<Relationship, String> get relationshipChoiceLabels => {
  Relationship.parent: l10n.parent,
  Relationship.sibling: l10n.brotherOrSister,
  Relationship.uncleAunt: l10n.uncleOrAunt,
  Relationship.cousin: l10n.cousin,
  Relationship.nieceNephew: l10n.nieceOrNephew,
  Relationship.inLaw: l10n.inLaw,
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

String get pendingAssignmentLabel => l10n.newMembers;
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
  return count <= 1 ? l10n.justYouSoFar : l10n.peopleCount(count);
}

String initialsFromName(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}
