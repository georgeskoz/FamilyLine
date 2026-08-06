class FamilyGroupModel {
  const FamilyGroupModel({
    required this.id,
    required this.name,
    required this.adminUid,
    required this.memberUids,
    required this.inviteCode,
    required this.createdAt,
    this.archived,
    this.connectedGroupIds,
  });

  final String id;
  final String name;
  final String adminUid;
  final List<String> memberUids;
  final String inviteCode;
  final int createdAt;
  final bool? archived;
  final List<String>? connectedGroupIds;

  factory FamilyGroupModel.fromFirestore(Map<String, dynamic> data, String id) {
    return FamilyGroupModel(
      id: id,
      name: data['name'] as String? ?? '',
      adminUid: data['adminUid'] as String? ?? '',
      memberUids: List<String>.from(data['memberUids'] as List? ?? []),
      inviteCode: data['inviteCode'] as String? ?? '',
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      archived: data['archived'] as bool?,
      connectedGroupIds: data['connectedGroupIds'] != null
          ? List<String>.from(data['connectedGroupIds'] as List)
          : null,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'adminUid': adminUid,
        'memberUids': memberUids,
        'inviteCode': inviteCode,
        'createdAt': createdAt,
        if (archived != null) 'archived': archived,
        if (connectedGroupIds != null) 'connectedGroupIds': connectedGroupIds,
      };
}
