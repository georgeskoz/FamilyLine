import 'dart:async';

import '../core/constants.dart';
import '../l10n/l10n.dart';
import '../models/call_session_model.dart';
import 'firestore_service.dart';
import 'webrtc_service.dart';

/// What someone who can't talk sends with one tap, for a call or the doorbell.
enum QuickReply {
  /// Can't right now, but will join or call in a moment.
  coming(comingMessage),

  /// Not available now, will get back later.
  later(laterMessage);

  const QuickReply(this.message);

  /// Saved in Messages.
  final String message;

  static QuickReply? parse(Object? name) =>
      values.where((reply) => reply.name == name).firstOrNull;

  /// What the person who called or rang reads.
  String from(String name) => switch (this) {
        coming => l10n.isComing(name),
        later => l10n.willComeLater(name),
      };
}

/// Declines [call] if it still rings and tells the caller why: on their call
/// screen, and in Messages if the two are in a family together.
Future<void> replyToCall({
  required FirestoreService firestore,
  required WebRtcService webrtc,
  required CallSessionModel call,
  required String uid,
  required QuickReply reply,
}) async {
  if (call.status == CallSessionStatus.ringing) {
    // Before the call ends, because the caller looks for it then.
    await webrtc.saveReply(call.id, reply.name);
    await firestore.updateCallSession(call.id, {
      'status': 'ended',
      'endedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
  if (call.isOutsideFamily) return;
  await firestore.sendQuickReply(
    uid: uid,
    toUid: call.callerUid,
    toName: call.callerName,
    groupId: call.groupId,
    message: reply.message,
  );
}
