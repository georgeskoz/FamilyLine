import 'dart:async';

import 'package:familyline/core/call_history.dart';
import 'package:familyline/models/call_session_model.dart';
import 'package:flutter_test/flutter_test.dart';

CallSessionModel _call(String id, int startedAt, {String caller = 'me', String receiver = 'ben'}) =>
    CallSessionModel(
      id: id,
      groupId: 'g',
      callerUid: caller,
      callerName: caller == 'me' ? 'Me' : 'Anna',
      receiverUid: receiver,
      receiverName: receiver == 'me' ? 'Me' : 'Ben',
      receiverUids: [receiver],
      type: CallType.voice,
      status: CallSessionStatus.ended,
      startedAt: startedAt,
    );

void main() {
  test('recent calls include calls made as well as received, newest first', () async {
    final received = StreamController<List<CallSessionModel>>();
    final made = StreamController<List<CallSessionModel>>();
    final seen = <List<String>>[];
    final sub = mergeCallHistory(received.stream, made.stream)
        .listen((calls) => seen.add(calls.map((c) => c.id).toList()));

    received.add([_call('in', 2, caller: 'anna', receiver: 'me')]);
    await pumpEventQueue();
    expect(seen, isEmpty, reason: 'waits for both lists so calls do not jump in');

    made.add([_call('old', 1), _call('new', 3)]);
    await pumpEventQueue();
    expect(seen.last, ['new', 'in', 'old']);

    await sub.cancel();
    expect(received.hasListener || made.hasListener, isFalse);
  });

  test('a call is named after the other person', () {
    expect(callPeerName(_call('a', 1), 'me'), 'Ben');
    expect(callPeerName(_call('b', 1, caller: 'anna', receiver: 'me'), 'me'), 'Anna');
  });
}
