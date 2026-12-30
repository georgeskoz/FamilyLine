import 'dart:async';

import 'package:familyline/core/constants.dart';
import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/services/callkit_bridge.dart';
import 'package:familyline/services/callkit_coordinator.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/webrtc_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('familyline/callkit');

class _FakeFirestore implements FirestoreService {
  final sessions = StreamController<CallSessionModel?>.broadcast();
  CallSessionModel? latest;
  final updates = <Map<String, dynamic>>[];
  final tokens = <String, String>{};

  void emit(CallSessionModel? session) {
    latest = session;
    sessions.add(session);
  }

  @override
  Stream<CallSessionModel?> watchCallSession(String callId) async* {
    yield latest;
    yield* sessions.stream;
  }

  @override
  Future<void> updateCallSession(
    String callId,
    Map<String, dynamic> data,
  ) async =>
      updates.add(data);

  @override
  Future<void> saveVoipToken({
    required String uid,
    required String token,
    required String environment,
  }) async =>
      tokens[token] = uid;

  final messages = <String>[];

  @override
  Future<void> sendQuickReply({
    required String uid,
    required String toUid,
    required String toName,
    required String groupId,
    required String message,
  }) async =>
      messages.add('$uid to $toUid: $message');

  @override
  Future<void> deleteVoipToken(String token) async => tokens.remove(token);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWebRtc implements WebRtcService {
  final log = <String>[];

  @override
  String? activeCallId;

  @override
  Future<void> answerCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async =>
      log.add('answer $callId as $uid');

  @override
  Future<void> endCall(String callId) async => log.add('end $callId');

  @override
  Future<void> saveReply(String callId, String reply) async =>
      log.add('reply $callId $reply');

  @override
  Future<void> toggleMute(bool muted) async => log.add('mute $muted');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CallSessionModel _call([
  CallSessionStatus status = CallSessionStatus.ringing,
]) =>
    CallSessionModel(
      id: 'c1',
      groupId: 'g',
      callerUid: 'ann',
      callerName: 'Ann',
      receiverUid: 'bob',
      receiverUids: const ['bob'],
      type: CallType.voice,
      status: status,
      startedAt: 1,
    );

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  late _FakeFirestore firestore;
  late _FakeWebRtc webrtc;
  late StreamController<String?> uids;
  late List<String> native;
  late List<String> shown;
  late Map<String, Object?> ready;
  late bool allowed;
  late CallKitCoordinator coordinator;

  setUp(() {
    firestore = _FakeFirestore()..latest = _call();
    webrtc = _FakeWebRtc();
    uids = StreamController<String?>();
    native = [];
    shown = [];
    allowed = true;
    ready = {
      'events': <Object?>[],
      'token': {'token': 'abc', 'environment': 'production'},
    };
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'ready') return ready;
      final args = call.arguments as Map;
      if (call.method == 'end') {
        native.add(
          'end ${args['callId']}${args['failed'] == true ? ' failed' : ''}',
        );
      } else {
        native.add('${call.method} ${args['callId']}');
      }
      return call.method == 'report' ? 'ringing' : null;
    });
    coordinator = CallKitCoordinator(
      bridge: CallKitBridge(supported: true, offersReplyAfterwards: true),
      firestore: firestore,
      webrtc: webrtc,
      uidChanges: uids.stream,
      requestPermissions: ({bool video = false}) async => allowed,
      lookupTimeout: const Duration(milliseconds: 100),
    )..onShowCall = shown.add;
  });

  tearDown(() {
    coordinator.dispose();
    messenger.setMockMethodCallHandler(_channel, null);
  });

  Future<void> settle() => pumpEventQueue(times: 50);

  Future<void> send(String type, [Map<String, Object?> extra = const {}]) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(
        MethodCall('event', {'type': type, 'callId': 'c1', ...extra}),
      ),
      (_) {},
    );
    await settle();
  }

  Future<void> startSignedIn() async {
    await coordinator.start();
    uids.add('bob');
    await settle();
  }

  Iterable<Object?> statuses() =>
      firestore.updates.map((u) => u['status']).nonNulls;

  test('registers this phone, and forgets it on sign-out', () async {
    await startSignedIn();
    expect(firestore.tokens, {'abc': 'bob'});
    await coordinator.unregister();
    expect(firestore.tokens, isEmpty);
  });

  test('a new push token replaces the old one', () async {
    ready['token'] = null;
    await startSignedIn();
    expect(firestore.tokens, isEmpty);
    await send('token', {'token': 'new', 'environment': 'production'});
    expect(firestore.tokens, {'new': 'bob'});
  });

  test('answering connects the call and shows its screen', () async {
    await startSignedIn();
    await send('incoming');
    expect(firestore.updates.single.keys, ['deliveredAt']);
    await send('answer');
    expect(statuses(), ['active']);
    expect(webrtc.log, ['answer c1 as bob']);
    expect(shown, ['c1']);
    expect(coordinator.answeredCallId, 'c1');

    firestore.emit(_call(CallSessionStatus.active));
    await settle();
    expect(native, isEmpty, reason: 'our own answer must not end the call');
  });

  test('a call answered before the app was ready still connects', () async {
    ready['events'] = [
      {'type': 'incoming', 'callId': 'c1'},
      {'type': 'answer', 'callId': 'c1'},
    ];
    await coordinator.start();
    await settle();
    expect(webrtc.log, isEmpty);
    uids.add('bob');
    await settle();
    expect(webrtc.log, ['answer c1 as bob']);
  });

  test('gives up when nobody is signed in', () async {
    await coordinator.start();
    uids.add(null);
    await send('answer');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await settle();
    expect(native, ['end c1 failed']);
    expect(webrtc.log, isEmpty);
  });

  test('declining tells the caller', () async {
    await startSignedIn();
    await send('incoming');
    await send('end');
    expect(statuses(), ['ended']);
    expect(webrtc.log, isEmpty);
    // The iPhone's call screen has no room for the quick replies.
    expect(native, ['offerReply c1']);
  });

  test('a quick reply declines the call and tells the caller why', () async {
    await startSignedIn();
    await send('incoming');
    await send('reply', {'reply': 'later'});
    expect(webrtc.log, ['reply c1 later']);
    expect(statuses(), ['ended']);
    expect(firestore.messages, ['bob to ann: $laterMessage']);
  });

  test('a quick reply after declining only sends the message', () async {
    firestore.latest = _call(CallSessionStatus.ended);
    await startSignedIn();
    await send('reply', {'reply': 'coming'});
    expect(statuses(), isEmpty);
    expect(firestore.messages, ['bob to ann: $comingMessage']);
  });

  test('stops ringing when the caller gives up', () async {
    await startSignedIn();
    await send('incoming');
    firestore.emit(_call(CallSessionStatus.ended));
    await settle();
    expect(native, ['end c1']);
    expect(webrtc.log, isEmpty);
  });

  test('stops ringing when answered on another device', () async {
    await startSignedIn();
    await send('incoming');
    firestore.emit(_call(CallSessionStatus.active));
    await settle();
    expect(native, ['end c1']);
    expect(webrtc.log, isEmpty);
  });

  test('hangs up when the other side does', () async {
    await startSignedIn();
    await send('answer');
    firestore.emit(_call(CallSessionStatus.ended));
    await settle();
    expect(native, ['end c1']);
    expect(webrtc.log.last, 'end c1');
    expect(coordinator.answeredCallId, isNull);
  });

  test('hanging up on the system screen ends the call', () async {
    await startSignedIn();
    await send('answer');
    await send('end');
    expect(statuses(), ['active', 'ended']);
    expect(webrtc.log.last, 'end c1');
  });

  test('answering a call that is already over does not connect', () async {
    firestore.latest = _call(CallSessionStatus.ended);
    await startSignedIn();
    await send('answer');
    expect(webrtc.log, isEmpty);
    expect(native, ['end c1']);
  });

  test('without the microphone the call ends for both sides', () async {
    allowed = false;
    await startSignedIn();
    await send('answer');
    expect(statuses(), ['ended']);
    expect(shown, ['c1'], reason: 'the screen explains what is missing');
    expect(native, ['end c1 failed']);
    expect(webrtc.log, isEmpty);
  });

  test('answering ends the call already in progress', () async {
    webrtc.activeCallId = 'old';
    await startSignedIn();
    await send('answer');
    expect(webrtc.log, ['end old', 'answer c1 as bob']);
  });

  test('mute on the system screen mutes the call', () async {
    await startSignedIn();
    await send('mute', {'muted': true});
    expect(webrtc.log, ['mute true']);
  });

  test('someone outside the family rings too, marked as such', () async {
    await startSignedIn();
    String? name;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      name = (call.arguments as Map)['callerName'] as String?;
      return 'ringing';
    });
    const stranger = CallSessionModel(
      id: 'c1',
      groupId: '',
      callerUid: 'eve',
      callerName: 'Mom',
      receiverUid: 'bob',
      receiverUids: ['bob'],
      type: CallType.voice,
      status: CallSessionStatus.ringing,
      startedAt: 1,
    );
    firestore.latest = stranger;
    expect(await coordinator.ring(stranger), isTrue);
    expect(name, 'Mom (not in your family)');
    await send('answer');
    await settle();
    expect(webrtc.log, ['answer c1 as bob']);
  });

  test('the open app rings through iOS, or by itself if iOS cannot', () async {
    await startSignedIn();
    expect(await coordinator.ring(_call()), isTrue);
    expect(native, ['report c1']);
    messenger.setMockMethodCallHandler(
      _channel,
      (_) async => throw PlatformException(code: 'x'),
    );
    expect(await coordinator.ring(_call()), isFalse);
  });

  test('other platforms are left alone', () async {
    final android = CallKitCoordinator(
      bridge: CallKitBridge(supported: false),
      firestore: firestore,
      webrtc: webrtc,
      uidChanges: Stream.value('bob'),
    );
    await android.start();
    await settle();
    expect(await android.ring(_call()), isFalse);
    expect(firestore.tokens, isEmpty);
    expect(native, isEmpty);
  });
}
