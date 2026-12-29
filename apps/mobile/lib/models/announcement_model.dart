import '../l10n/l10n.dart';
import 'announcement_event_details.dart';

export 'announcement_event_details.dart';

enum AnnouncementCategory { birth, wedding, passing, celebration, other, custom }

enum AnnouncementMediaType { photo, flyer }

/// Categories offered when creating a new announcement (excludes legacy `other`).
const createAnnouncementCategories = [
  AnnouncementCategory.birth,
  AnnouncementCategory.wedding,
  AnnouncementCategory.passing,
  AnnouncementCategory.celebration,
  AnnouncementCategory.custom,
];

class AnnouncementMedia {
  const AnnouncementMedia({
    required this.type,
    required this.url,
    this.fileName,
  });

  final AnnouncementMediaType type;
  final String url;
  final String? fileName;

  bool get isFlyer => type == AnnouncementMediaType.flyer;

  factory AnnouncementMedia.fromMap(Map<String, dynamic> data) {
    return AnnouncementMedia(
      type: data['type'] == 'flyer'
          ? AnnouncementMediaType.flyer
          : AnnouncementMediaType.photo,
      url: data['url'] as String? ?? '',
      fileName: data['fileName'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'type': type == AnnouncementMediaType.flyer ? 'flyer' : 'photo',
        'url': url,
        if (fileName != null && fileName!.isNotEmpty) 'fileName': fileName,
      };
}

class AnnouncementModel {
  const AnnouncementModel({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.authorUid,
    required this.authorName,
    required this.title,
    required this.body,
    required this.category,
    required this.pinned,
    required this.media,
    required this.createdAt,
    this.customTitle,
    this.eventDetails,
    this.originAnnouncementId,
    this.sharedFromGroupId,
    this.sharedFromGroupName,
    this.isPublic = false,
  });

  final String id;
  final String groupId;
  final String groupName;
  final String authorUid;
  final String authorName;
  final String title;
  final String body;
  final AnnouncementCategory category;
  final String? customTitle;
  final AnnouncementEventDetails? eventDetails;
  final bool pinned;
  final List<AnnouncementMedia> media;
  final int createdAt;
  final String? originAnnouncementId;
  final String? sharedFromGroupId;
  final String? sharedFromGroupName;

  /// Seen by every family on FamilyLine, not only the author's.
  final bool isPublic;

  String get originId => originAnnouncementId ?? id;

  bool get isSharedCopy =>
      sharedFromGroupId != null && sharedFromGroupId!.isNotEmpty;

  factory AnnouncementModel.fromFirestore(
    Map<String, dynamic> data,
    String id,
  ) {
    final rawMedia = data['media'] as List? ?? const [];
    return AnnouncementModel(
      id: id,
      groupId: data['groupId'] as String? ?? '',
      groupName: data['groupName'] as String? ?? '',
      authorUid: data['authorUid'] as String? ?? '',
      authorName: data['authorName'] as String? ?? '',
      title: data['title'] as String? ?? '',
      body: data['body'] as String? ?? '',
      category: parseAnnouncementCategory(data['category'] as String?),
      customTitle: (data['customTitle'] as String?)?.trim(),
      eventDetails: () {
        final details = AnnouncementEventDetails.fromMap(
          data['eventDetails'] is Map
              ? Map<String, dynamic>.from(data['eventDetails'] as Map)
              : null,
        );
        return details.hasContent ? details : null;
      }(),
      pinned: data['pinned'] as bool? ?? true,
      media: rawMedia
          .whereType<Map>()
          .map((item) => AnnouncementMedia.fromMap(Map<String, dynamic>.from(item)))
          .toList(),
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      originAnnouncementId: data['originAnnouncementId'] as String?,
      sharedFromGroupId: data['sharedFromGroupId'] as String?,
      sharedFromGroupName: data['sharedFromGroupName'] as String?,
      isPublic: data['visibility'] == 'everyone',
    );
  }

  Map<String, dynamic> toFirestore() => {
        'groupId': groupId,
        'groupName': groupName,
        'authorUid': authorUid,
        'authorName': authorName,
        'title': title,
        'body': body,
        'category': announcementCategoryToString(category),
        if (category == AnnouncementCategory.custom &&
            customTitle != null &&
            customTitle!.trim().isNotEmpty)
          'customTitle': customTitle!.trim(),
        if (eventDetails != null && eventDetails!.hasContent)
          'eventDetails': eventDetails!.toMap(),
        'pinned': pinned,
        'media': media.map((m) => m.toMap()).toList(),
        'createdAt': createdAt,
        if (originAnnouncementId != null)
          'originAnnouncementId': originAnnouncementId,
        if (sharedFromGroupId != null) 'sharedFromGroupId': sharedFromGroupId,
        if (sharedFromGroupName != null)
          'sharedFromGroupName': sharedFromGroupName,
        'visibility': isPublic ? 'everyone' : 'family',
      };
}

AnnouncementCategory parseAnnouncementCategory(String? value) {
  switch (value) {
    case 'birth':
      return AnnouncementCategory.birth;
    case 'wedding':
      return AnnouncementCategory.wedding;
    case 'passing':
      return AnnouncementCategory.passing;
    case 'celebration':
      return AnnouncementCategory.celebration;
    case 'custom':
      return AnnouncementCategory.custom;
    case 'other':
      return AnnouncementCategory.other;
    default:
      return AnnouncementCategory.other;
  }
}

String announcementCategoryToString(AnnouncementCategory category) {
  switch (category) {
    case AnnouncementCategory.birth:
      return 'birth';
    case AnnouncementCategory.wedding:
      return 'wedding';
    case AnnouncementCategory.passing:
      return 'passing';
    case AnnouncementCategory.celebration:
      return 'celebration';
    case AnnouncementCategory.other:
      return 'other';
    case AnnouncementCategory.custom:
      return 'custom';
  }
}

String announcementCategoryLabel(AnnouncementCategory category) {
  switch (category) {
    case AnnouncementCategory.birth:
      return l10n.birth;
    case AnnouncementCategory.wedding:
      return l10n.wedding;
    case AnnouncementCategory.passing:
      return l10n.lossInTheFamily;
    case AnnouncementCategory.celebration:
      return l10n.birthday;
    case AnnouncementCategory.other:
      return l10n.familyNews;
    case AnnouncementCategory.custom:
      return l10n.somethingElse;
  }
}

/// Badge text for cards/headers — uses [customTitle] when category is custom.
String announcementBadgeLabel(AnnouncementModel announcement) {
  if (announcement.category == AnnouncementCategory.custom) {
    final custom = announcement.customTitle?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
  }
  return announcementCategoryLabel(announcement.category);
}
