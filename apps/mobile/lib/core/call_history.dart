import 'dart:async';

import '../l10n/l10n.dart';
import '../models/call_session_model.dart';

const _maxCalls = 50;

/// Joins the calls someone received with the calls they made, newest first.
Stream<List<CallSessionModel>> mergeCallHistory(
  Stream<List<CallSessionModel>> received,
  Stream<List<CallSessionModel>> made,
) {
  late final StreamController<List<CallSessionModel>> controller;
  final subscriptions = <StreamSubscription<List<CallSessionModel>>>[];
  List<CallSessionModel>? latestReceived;
  List<CallSessionModel>? latestMade;

  void emit() {
    final receivedCalls = latestReceived;
    final madeCalls = latestMade;
    if (receivedCalls == null || madeCalls == null) return;
    final byId = {
      for (final call in [...receivedCalls, ...madeCalls]) call.id: call,
    };
    final calls = byId.values.toList()..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    controller.add(calls.take(_maxCalls).toList());
  }

  controller = StreamController(
    onListen: () {
      subscriptions
        ..add(received.listen((calls) {
          latestReceived = calls;
          emit();
        }, onError: controller.addError))
        ..add(made.listen((calls) {
          latestMade = calls;
          emit();
        }, onError: controller.addError));
    },
    onCancel: () => Future.wait(subscriptions.map((s) => s.cancel())),
  );
  return controller.stream;
}

/// The other person on the call, whoever started it.
String callPeerName(CallSessionModel call, String? selfUid) {
  final name = call.callerUid == selfUid ? call.receiverName : call.callerName;
  return name == null || name.isEmpty ? l10n.familyMember : name;
}
