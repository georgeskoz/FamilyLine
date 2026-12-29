import '../l10n/l10n.dart';

enum CallType { voice, video }

enum CallSessionStatus {
  ringing,
  active,
  ended,
  noAnswer,
  skipped;

  bool get isOver => this != ringing && this != active;
}

class CallSessionModel {
  const CallSessionModel({
    required this.id,
    required this.groupId,
    required this.callerUid,
    required this.callerName,
    required this.receiverUids,
    required this.type,
    required this.status,
    required this.startedAt,
    this.queueSessionId,
    this.receiverUid,
    this.receiverName,
    this.callerNumber,
    this.receiverNumber,
    this.deliveredAt,
    this.answeredAt,
    this.endedAt,
    this.sequentialFamilyCall,
    this.queuePosition,
    this.queueSize,
  });

  final String id;
  final String? queueSessionId;

  /// Empty for a call to someone's number from outside their families.
  final String groupId;
  final String callerUid;
  final String callerName;
  final String? receiverUid;
  final String? receiverName;

  /// How to call each other back. Only set outside the family.
  final String? callerNumber;
  final String? receiverNumber;
  final List<String> receiverUids;
  final CallType type;
  final CallSessionStatus status;
  final int startedAt;
  final int? deliveredAt;
  final int? answeredAt;
  final int? endedAt;
  final bool? sequentialFamilyCall;
  final int? queuePosition;
  final int? queueSize;

  bool get isOutsideFamily => groupId.isEmpty;

  /// The name for the iPhone's call screen. Anyone can choose any name, so a
  /// caller from outside the family is marked. `functions/incomingCall.js`
  /// does the same when the app is closed.
  String get callerLabel {
    if (!isOutsideFamily) return callerName;
    return l10n.notInYourFamily(callerName.isEmpty ? l10n.someone : callerName);
  }

  factory CallSessionModel.fromFirestore(Map<String, dynamic> data, String id) {
    return CallSessionModel(
      id: id,
      queueSessionId: data['queueSessionId'] as String?,
      groupId: data['groupId'] as String? ?? '',
      callerUid: data['callerUid'] as String? ?? '',
      callerName: data['callerName'] as String? ?? '',
      receiverUid: data['receiverUid'] as String?,
      receiverName: data['receiverName'] as String?,
      callerNumber: data['callerNumber'] as String?,
      receiverNumber: data['receiverNumber'] as String?,
      receiverUids: List<String>.from(data['receiverUids'] as List? ?? []),
      type: data['type'] == 'video' ? CallType.video : CallType.voice,
      status: _parseStatus(data['status'] as String?),
      startedAt: (data['startedAt'] as num?)?.toInt() ?? 0,
      deliveredAt: (data['deliveredAt'] as num?)?.toInt(),
      answeredAt: (data['answeredAt'] as num?)?.toInt(),
      endedAt: (data['endedAt'] as num?)?.toInt(),
      sequentialFamilyCall: data['sequentialFamilyCall'] as bool?,
      queuePosition: (data['queuePosition'] as num?)?.toInt(),
      queueSize: (data['queueSize'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        if (queueSessionId != null) 'queueSessionId': queueSessionId,
        'groupId': groupId,
        'callerUid': callerUid,
        'callerName': callerName,
        if (receiverUid != null) 'receiverUid': receiverUid,
        if (receiverName != null) 'receiverName': receiverName,
        if (callerNumber != null) 'callerNumber': callerNumber,
        if (receiverNumber != null) 'receiverNumber': receiverNumber,
        'receiverUids': receiverUids,
        'type': type == CallType.video ? 'video' : 'voice',
        'status': _statusToString(status),
        'startedAt': startedAt,
        if (deliveredAt != null) 'deliveredAt': deliveredAt,
        if (answeredAt != null) 'answeredAt': answeredAt,
        if (endedAt != null) 'endedAt': endedAt,
        if (sequentialFamilyCall != null)
          'sequentialFamilyCall': sequentialFamilyCall,
        if (queuePosition != null) 'queuePosition': queuePosition,
        if (queueSize != null) 'queueSize': queueSize,
      };

  static CallSessionStatus _parseStatus(String? value) {
    switch (value) {
      case 'active':
        return CallSessionStatus.active;
      case 'ended':
        return CallSessionStatus.ended;
      case 'no_answer':
        return CallSessionStatus.noAnswer;
      case 'skipped':
        return CallSessionStatus.skipped;
      default:
        return CallSessionStatus.ringing;
    }
  }

  static String _statusToString(CallSessionStatus status) {
    switch (status) {
      case CallSessionStatus.active:
        return 'active';
      case CallSessionStatus.ended:
        return 'ended';
      case CallSessionStatus.noAnswer:
        return 'no_answer';
      case CallSessionStatus.skipped:
        return 'skipped';
      case CallSessionStatus.ringing:
        return 'ringing';
    }
  }
}
