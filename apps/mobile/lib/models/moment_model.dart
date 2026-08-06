enum MomentType { voice, video, photo }

class MomentModel {
  const MomentModel({
    required this.id,
    required this.groupId,
    required this.senderUid,
    required this.senderName,
    required this.type,
    required this.url,
    required this.duration,
    required this.createdAt,
    this.flagged,
    this.flagReason,
    this.moderationStatus,
    this.thumbnailUrl,
  });

  final String id;
  final String groupId;
  final String senderUid;
  final String senderName;
  final MomentType type;
  final String url;
  final int duration;
  final int createdAt;
  final bool? flagged;
  final String? flagReason;
  final String? moderationStatus;
  final String? thumbnailUrl;

  factory MomentModel.fromFirestore(Map<String, dynamic> data, String id) {
    return MomentModel(
      id: id,
      groupId: data['groupId'] as String? ?? '',
      senderUid: data['senderUid'] as String? ?? '',
      senderName: data['senderName'] as String? ?? '',
      type: _parseType(data['type'] as String?),
      url: data['url'] as String? ?? '',
      duration: (data['duration'] as num?)?.toInt() ?? 0,
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      flagged: data['flagged'] as bool?,
      flagReason: data['flagReason'] as String?,
      moderationStatus: data['moderationStatus'] as String?,
      thumbnailUrl: data['thumbnailUrl'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'groupId': groupId,
        'senderUid': senderUid,
        'senderName': senderName,
        'type': type.name,
        'url': url,
        'duration': duration,
        'createdAt': createdAt,
        if (flagged != null) 'flagged': flagged,
        if (flagReason != null) 'flagReason': flagReason,
        if (moderationStatus != null) 'moderationStatus': moderationStatus,
        if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
      };

  static MomentType _parseType(String? value) {
    switch (value) {
      case 'video':
        return MomentType.video;
      case 'photo':
        return MomentType.photo;
      default:
        return MomentType.voice;
    }
  }
}
