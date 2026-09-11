/// Optional structured event info attached to an announcement.
/// Fields used depend on category (wedding, birthday, passing, etc.).
class AnnouncementEventDetails {
  const AnnouncementEventDetails({
    this.rsvpEnabled = false,
    this.eventDateMs,
    this.eventTimeText,
    this.locationName,
    this.locationAddress,
    this.honoreeNames,
    this.ceremonyLocation,
    this.ceremonyTime,
    this.receptionLocation,
    this.receptionTime,
    this.visitationLocation,
    this.visitationTime,
    this.burialLocation,
    this.burialTime,
    this.flowersOrDonations,
    this.rsvpDeadlineMs,
  });

  /// When true, family members can confirm attendance.
  final bool rsvpEnabled;

  /// Primary event date (party, ceremony, or funeral service).
  final int? eventDateMs;
  final String? eventTimeText;
  final String? locationName;
  final String? locationAddress;

  /// Couple names, birthday person, baby name, or deceased name.
  final String? honoreeNames;

  /// Wedding ceremony / funeral service place & time.
  final String? ceremonyLocation;
  final String? ceremonyTime;

  /// Restaurant / reception / after-gathering.
  final String? receptionLocation;
  final String? receptionTime;

  /// Passing: visitation / viewing.
  final String? visitationLocation;
  final String? visitationTime;

  /// Passing: burial / graveside.
  final String? burialLocation;
  final String? burialTime;

  /// Passing: flowers or charity note.
  final String? flowersOrDonations;

  final int? rsvpDeadlineMs;

  bool get hasContent {
    return eventDateMs != null ||
        (eventTimeText?.trim().isNotEmpty ?? false) ||
        (locationName?.trim().isNotEmpty ?? false) ||
        (locationAddress?.trim().isNotEmpty ?? false) ||
        (honoreeNames?.trim().isNotEmpty ?? false) ||
        (ceremonyLocation?.trim().isNotEmpty ?? false) ||
        (ceremonyTime?.trim().isNotEmpty ?? false) ||
        (receptionLocation?.trim().isNotEmpty ?? false) ||
        (receptionTime?.trim().isNotEmpty ?? false) ||
        (visitationLocation?.trim().isNotEmpty ?? false) ||
        (visitationTime?.trim().isNotEmpty ?? false) ||
        (burialLocation?.trim().isNotEmpty ?? false) ||
        (burialTime?.trim().isNotEmpty ?? false) ||
        (flowersOrDonations?.trim().isNotEmpty ?? false) ||
        rsvpEnabled;
  }

  factory AnnouncementEventDetails.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const AnnouncementEventDetails();
    return AnnouncementEventDetails(
      rsvpEnabled: data['rsvpEnabled'] as bool? ?? false,
      eventDateMs: (data['eventDateMs'] as num?)?.toInt(),
      eventTimeText: _trimOptional(data['eventTimeText'] as String?),
      locationName: _trimOptional(data['locationName'] as String?),
      locationAddress: _trimOptional(data['locationAddress'] as String?),
      honoreeNames: _trimOptional(data['honoreeNames'] as String?),
      ceremonyLocation: _trimOptional(data['ceremonyLocation'] as String?),
      ceremonyTime: _trimOptional(data['ceremonyTime'] as String?),
      receptionLocation: _trimOptional(data['receptionLocation'] as String?),
      receptionTime: _trimOptional(data['receptionTime'] as String?),
      visitationLocation: _trimOptional(data['visitationLocation'] as String?),
      visitationTime: _trimOptional(data['visitationTime'] as String?),
      burialLocation: _trimOptional(data['burialLocation'] as String?),
      burialTime: _trimOptional(data['burialTime'] as String?),
      flowersOrDonations: _trimOptional(data['flowersOrDonations'] as String?),
      rsvpDeadlineMs: (data['rsvpDeadlineMs'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'rsvpEnabled': rsvpEnabled,
    };
    void put(String key, String? value) {
      final t = value?.trim();
      if (t != null && t.isNotEmpty) map[key] = t;
    }

    if (eventDateMs != null) map['eventDateMs'] = eventDateMs;
    put('eventTimeText', eventTimeText);
    put('locationName', locationName);
    put('locationAddress', locationAddress);
    put('honoreeNames', honoreeNames);
    put('ceremonyLocation', ceremonyLocation);
    put('ceremonyTime', ceremonyTime);
    put('receptionLocation', receptionLocation);
    put('receptionTime', receptionTime);
    put('visitationLocation', visitationLocation);
    put('visitationTime', visitationTime);
    put('burialLocation', burialLocation);
    put('burialTime', burialTime);
    put('flowersOrDonations', flowersOrDonations);
    if (rsvpDeadlineMs != null) map['rsvpDeadlineMs'] = rsvpDeadlineMs;
    return map;
  }
}

enum AnnouncementRsvpStatus { yes, no, maybe }

class AnnouncementRsvp {
  const AnnouncementRsvp({
    required this.uid,
    required this.displayName,
    required this.status,
    required this.guestCount,
    required this.updatedAt,
    this.attendingCeremony = false,
    this.attendingReception = false,
    this.note,
  });

  final String uid;
  final String displayName;
  final AnnouncementRsvpStatus status;
  final int guestCount;
  final bool attendingCeremony;
  final bool attendingReception;
  final String? note;
  final int updatedAt;

  factory AnnouncementRsvp.fromFirestore(Map<String, dynamic> data, String uid) {
    return AnnouncementRsvp(
      uid: uid,
      displayName: data['displayName'] as String? ?? 'Family member',
      status: parseRsvpStatus(data['status'] as String?),
      guestCount: (data['guestCount'] as num?)?.toInt().clamp(0, 50) ?? 1,
      attendingCeremony: data['attendingCeremony'] as bool? ?? false,
      attendingReception: data['attendingReception'] as bool? ?? false,
      note: _trimOptional(data['note'] as String?),
      updatedAt: (data['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'uid': uid,
        'displayName': displayName,
        'status': rsvpStatusToString(status),
        'guestCount': guestCount,
        'attendingCeremony': attendingCeremony,
        'attendingReception': attendingReception,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
        'updatedAt': updatedAt,
      };
}

String? _trimOptional(String? value) {
  final t = value?.trim();
  if (t == null || t.isEmpty) return null;
  return t;
}

AnnouncementRsvpStatus parseRsvpStatus(String? value) {
  switch (value) {
    case 'no':
      return AnnouncementRsvpStatus.no;
    case 'maybe':
      return AnnouncementRsvpStatus.maybe;
    default:
      return AnnouncementRsvpStatus.yes;
  }
}

String rsvpStatusToString(AnnouncementRsvpStatus status) {
  switch (status) {
    case AnnouncementRsvpStatus.yes:
      return 'yes';
    case AnnouncementRsvpStatus.no:
      return 'no';
    case AnnouncementRsvpStatus.maybe:
      return 'maybe';
  }
}

String formatAnnouncementDate(int? ms) {
  if (ms == null || ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}
