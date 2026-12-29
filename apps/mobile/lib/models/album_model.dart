import '../l10n/l10n.dart';

class AlbumModel {
  const AlbumModel({
    required this.id,
    required this.groupId,
    required this.name,
    required this.createdByUid,
    required this.createdByName,
    required this.createdAt,
    this.description = '',
    this.coverUrl = '',
    this.mediaCount = 0,
  });

  final String id;
  final String groupId;
  final String name;
  final String description;
  final String coverUrl;
  final String createdByUid;
  final String createdByName;
  final int createdAt;
  final int mediaCount;

  factory AlbumModel.fromFirestore(Map<String, dynamic> data, String id) {
    return AlbumModel(
      id: id,
      groupId: data['groupId'] as String? ?? '',
      name: data['name'] as String? ?? l10n.untitled,
      description: data['description'] as String? ?? '',
      coverUrl: data['coverUrl'] as String? ?? '',
      createdByUid: data['createdByUid'] as String? ?? '',
      createdByName: data['createdByName'] as String? ?? '',
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      mediaCount: (data['mediaCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class MediaModel {
  const MediaModel({
    required this.id,
    required this.albumId,
    required this.groupId,
    required this.uploaderUid,
    required this.url,
    required this.type,
    required this.uploadedAt,
    this.uploaderName = '',
    this.thumbnailUrl = '',
    this.caption = '',
  });

  final String id;
  final String albumId;
  final String groupId;
  final String uploaderUid;
  final String uploaderName;
  final String type;
  final String url;
  final String thumbnailUrl;
  final String caption;
  final int uploadedAt;

  bool get isVideo => type == 'video';

  factory MediaModel.fromFirestore(Map<String, dynamic> data, String id) {
    final url = data['url'] as String? ?? '';
    return MediaModel(
      id: id,
      albumId: data['albumId'] as String? ?? '',
      groupId: data['groupId'] as String? ?? '',
      uploaderUid: data['uploaderUid'] as String? ?? '',
      uploaderName: data['uploaderName'] as String? ?? '',
      type: data['type'] as String? ?? 'photo',
      url: url,
      thumbnailUrl: data['thumbnailUrl'] as String? ?? url,
      caption: data['caption'] as String? ?? '',
      uploadedAt: (data['uploadedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
