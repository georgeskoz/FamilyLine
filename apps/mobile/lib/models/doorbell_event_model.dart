import '../l10n/l10n.dart';

enum DoorbellStatus { ringing, acknowledged, dismissed, expired }

class DoorbellEventModel {
  const DoorbellEventModel({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.ringerUid,
    required this.ringerName,
    required this.createdAt,
    required this.status,
    this.acknowledgedByUid,
    this.acknowledgedByName,
    this.acknowledgedAt,
  });

  final String id;
  final String groupId;
  final String groupName;
  final String ringerUid;
  final String ringerName;
  final int createdAt;
  final DoorbellStatus status;
  final String? acknowledgedByUid;
  final String? acknowledgedByName;
  final int? acknowledgedAt;

  bool isActiveAt(int nowMs, int timeoutMs) {
    return status == DoorbellStatus.ringing && nowMs - createdAt <= timeoutMs;
  }

  /// The relative who is on the way to the door.
  String? get comingName =>
      status == DoorbellStatus.acknowledged ? _answererName : null;

  /// The relative who will come later. The bell goes on ringing for the others,
  /// so the status stays `ringing` until someone comes or time runs out.
  String? get laterName =>
      status == DoorbellStatus.ringing || status == DoorbellStatus.expired
          ? _answererName
          : null;

  String? get _answererName =>
      acknowledgedByName?.trim().isNotEmpty == true ? acknowledgedByName : null;

  factory DoorbellEventModel.fromFirestore(
    Map<String, dynamic> data,
    String id,
  ) {
    return DoorbellEventModel(
      id: id,
      groupId: data['groupId'] as String? ?? '',
      groupName: data['groupName'] as String? ?? '',
      ringerUid: data['ringerUid'] as String? ?? '',
      ringerName: data['ringerName'] as String? ?? l10n.familyMember,
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      status: _parseStatus(data['status'] as String?),
      acknowledgedByUid: data['acknowledgedByUid'] as String?,
      acknowledgedByName: data['acknowledgedByName'] as String?,
      acknowledgedAt: (data['acknowledgedAt'] as num?)?.toInt(),
    );
  }

  static DoorbellStatus _parseStatus(String? value) {
    switch (value) {
      case 'acknowledged':
        return DoorbellStatus.acknowledged;
      case 'dismissed':
        return DoorbellStatus.dismissed;
      case 'expired':
        return DoorbellStatus.expired;
      default:
        return DoorbellStatus.ringing;
    }
  }
}

String doorbellStatusToString(DoorbellStatus status) {
  switch (status) {
    case DoorbellStatus.ringing:
      return 'ringing';
    case DoorbellStatus.acknowledged:
      return 'acknowledged';
    case DoorbellStatus.dismissed:
      return 'dismissed';
    case DoorbellStatus.expired:
      return 'expired';
  }
}
