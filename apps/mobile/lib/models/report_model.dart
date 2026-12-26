enum ReportType { moment, media, announcement, message, person }

enum ReportReason {
  bullying('Bullying or hate'),
  sexual('Nudity or sexual content'),
  violence('Violence or threats'),
  child('A child may be at risk'),
  other('Something else');

  const ReportReason(this.label);

  final String label;
}

/// What someone is reporting, with enough for an admin to judge it.
class ReportTarget {
  const ReportTarget({
    required this.type,
    required this.id,
    required this.personUid,
    required this.personName,
    this.groupId = '',
    this.text = '',
    this.mediaUrl = '',
    this.mediaType = '',
  });

  const ReportTarget.person({
    required String uid,
    required String name,
    String groupId = '',
  }) : this(
          type: ReportType.person,
          id: uid,
          personUid: uid,
          personName: name,
          groupId: groupId,
        );

  final ReportType type;
  final String id;
  final String personUid;
  final String personName;
  final String groupId;

  /// Private chats are closed to admins, so a reported message is copied here.
  final String text;
  final String mediaUrl;

  /// `photo`, `video` or `voice`, when there is a [mediaUrl].
  final String mediaType;

  Map<String, dynamic> toFirestore() => {
        'targetType': type.name,
        'targetId': id,
        'reportedUid': personUid,
        'reportedName': personName,
        'groupId': groupId,
        'text': text.length > 2000 ? text.substring(0, 2000) : text,
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
      };
}
