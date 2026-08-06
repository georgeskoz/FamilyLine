enum ConnectRequestStatus { pending, accepted, rejected }

class ConnectRequestModel {
  const ConnectRequestModel({
    required this.id,
    required this.fromGroupId,
    required this.fromGroupName,
    required this.toGroupId,
    required this.toGroupName,
    required this.targetInviteCode,
    required this.status,
    required this.createdAt,
    this.requestedByUid,
    this.requestedByName,
    this.reviewedByUid,
    this.reviewedAt,
  });

  final String id;
  final String fromGroupId;
  final String fromGroupName;
  final String toGroupId;
  final String toGroupName;
  final String targetInviteCode;
  final String? requestedByUid;
  final String? requestedByName;
  final ConnectRequestStatus status;
  final int createdAt;
  final String? reviewedByUid;
  final int? reviewedAt;

  factory ConnectRequestModel.fromFirestore(
    Map<String, dynamic> data,
    String id,
  ) {
    return ConnectRequestModel(
      id: id,
      fromGroupId: data['fromGroupId'] as String? ?? '',
      fromGroupName: data['fromGroupName'] as String? ?? '',
      toGroupId: data['toGroupId'] as String? ?? '',
      toGroupName: data['toGroupName'] as String? ?? '',
      targetInviteCode: data['targetInviteCode'] as String? ?? '',
      requestedByUid: data['requestedByUid'] as String?,
      requestedByName: data['requestedByName'] as String?,
      status: _parseStatus(data['status'] as String?),
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      reviewedByUid: data['reviewedByUid'] as String?,
      reviewedAt: (data['reviewedAt'] as num?)?.toInt(),
    );
  }

  static ConnectRequestStatus _parseStatus(String? value) {
    switch (value) {
      case 'accepted':
        return ConnectRequestStatus.accepted;
      case 'rejected':
        return ConnectRequestStatus.rejected;
      default:
        return ConnectRequestStatus.pending;
    }
  }
}
