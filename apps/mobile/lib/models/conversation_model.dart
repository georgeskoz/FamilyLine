import '../l10n/l10n.dart';

class ConversationModel {
  const ConversationModel({
    required this.id,
    required this.participantUids,
    required this.groupId,
    required this.participantNames,
    required this.participantPhotos,
    required this.lastMessageText,
    required this.lastSenderUid,
    required this.lastMessageAt,
    required this.unreadCounts,
    required this.createdAt,
    this.archivedBy = const {},
  });

  final String id;
  final List<String> participantUids;
  final String groupId;
  final Map<String, String> participantNames;
  final Map<String, String> participantPhotos;
  final String lastMessageText;
  final String lastSenderUid;
  final int lastMessageAt;
  final Map<String, int> unreadCounts;
  final Map<String, bool> archivedBy;
  final int createdAt;

  String otherUid(String selfUid) {
    for (final uid in participantUids) {
      if (uid != selfUid) return uid;
    }
    return selfUid;
  }

  String otherName(String selfUid) {
    final uid = otherUid(selfUid);
    final name = participantNames[uid];
    if (name != null && name.trim().isNotEmpty) return name;
    return l10n.familyMember;
  }

  String otherPhoto(String selfUid) {
    return participantPhotos[otherUid(selfUid)] ?? '';
  }

  int unreadFor(String uid) => unreadCounts[uid] ?? 0;

  bool isArchivedFor(String uid) => archivedBy[uid] == true;

  factory ConversationModel.fromFirestore(
    Map<String, dynamic> data,
    String id,
  ) {
    return ConversationModel(
      id: id,
      participantUids: List<String>.from(data['participantUids'] as List? ?? const []),
      groupId: data['groupId'] as String? ?? '',
      participantNames: _stringMap(data['participantNames']),
      participantPhotos: _stringMap(data['participantPhotos']),
      lastMessageText: data['lastMessageText'] as String? ?? '',
      lastSenderUid: data['lastSenderUid'] as String? ?? '',
      lastMessageAt: (data['lastMessageAt'] as num?)?.toInt() ?? 0,
      unreadCounts: _intMap(data['unreadCounts']),
      archivedBy: _boolMap(data['archivedBy']),
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
    );
  }

  static Map<String, String> _stringMap(dynamic value) {
    if (value is! Map) return {};
    return value.map((key, val) => MapEntry(key.toString(), val?.toString() ?? ''));
  }

  static Map<String, int> _intMap(dynamic value) {
    if (value is! Map) return {};
    return value.map(
      (key, val) => MapEntry(key.toString(), (val as num?)?.toInt() ?? 0),
    );
  }

  static Map<String, bool> _boolMap(dynamic value) {
    if (value is! Map) return {};
    return value.map(
      (key, val) => MapEntry(key.toString(), val == true),
    );
  }
}
