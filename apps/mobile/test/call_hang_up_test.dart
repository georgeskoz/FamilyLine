import 'dart:async';

import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/providers/members_provider.dart';
import 'package:familyline/screens/call/call_screen.dart';
import 'package:familyline/services/call_video.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/incoming_call_ringer.dart';
import 'package:familyline/services/media_diagnostics.dart';
import 'package:familyline/services/ringback_player.dart';
import 'package:familyline/services/group_call.dart';
import 'package:familyline/services/webrtc_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';

/// No network: like Firestore, saves never report back.
class _StalledFirestore implements FirestoreService {
  final sessions = StreamController<CallSessionModel?>();
  final saved = <Map<String, dynamic>>[];

  @override
  Stream<CallSessionModel?> watchCallSession(String callId) =>
      sessions.hasListener
          ? Stream.value(_call(CallSessionStatus.active))
          : sessions.stream;

  @override
  Future<void> updateCallSession(String callId, Map<String, dynamic> patch) {
    saved.add(patch);
    return Completer<void>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A camera that never finishes closing.
class _StalledWebRtc implements WebRtcService {
  final ended = <String>[];

  @override
  final muted = ValueNotifier(false);
  @override
  final video = ValueNotifier(const CallVideoState());
  @override
  final people = ValueNotifier<List<CallPerson>>(const []);
  @override
  MediaFlowSnapshot get mediaFlow => MediaFlowSnapshot.empty;
  @override
  bool get iceConnected => false;
  @override
  MediaStreamTrack? get remoteVideoTrack => null;
  @override
  MediaStream? get cameraStream => null;
  @override
  int get secondsSinceVideoChanged => 0;

  @override
  Future<void> endCall(String callId) {
    ended.add(callId);
    return Completer<void>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Silent implements RingerAudio {
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
}

CallSessionModel _call(CallSessionStatus status) => CallSessionModel(
      id: 'call-0001',
      groupId: 'g',
      callerUid: 'me',
      callerName: 'Rosa',
      receiverUid: 'them',
      receiverName: 'Sam',
      receiverUids: const ['them'],
      type: CallType.voice,
      status: status,
      startedAt: 1,
      answeredAt: 2,
    );

void main() {
  late _StalledFirestore firestore;
  late _StalledWebRtc webrtc;

  Future<void> openCall(WidgetTester tester) async {
    // Stops short of the microphone, which tests don't have.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (_) => Completer<Object?>().future,
    );
    firestore = _StalledFirestore();
    webrtc = _StalledWebRtc();
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const Text('Home')),
      GoRoute(
        path: '/call',
        builder: (_, __) => const CallScreen(callId: 'call-0001'),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        firestoreServiceProvider.overrideWithValue(firestore),
        webRtcServiceProvider.overrideWithValue(webrtc),
        ringbackPlayerProvider.overrideWithValue(RingbackPlayer(audio: _Silent())),
        groupMembersProvider.overrideWith((_) => Stream.value(const [])),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    unawaited(router.push('/call'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    firestore.sessions.add(_call(CallSessionStatus.active));
    await tester.pump();
    expect(find.text('End'), findsOneWidget);
  }

  testWidgets('End closes the call even when nothing answers', (tester) async {
    await openCall(tester);
    await tester.tap(find.text('End'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CallScreen), findsNothing);
    expect(find.text('Home'), findsOneWidget);
    expect(webrtc.ended, ['call-0001']);
    expect(firestore.saved.single['status'], 'ended');
  });

  testWidgets('the other person hanging up closes the call too',
      (tester) async {
    await openCall(tester);
    firestore.sessions.add(_call(CallSessionStatus.ended));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CallScreen), findsNothing);
    expect(webrtc.ended, ['call-0001']);
    expect(firestore.saved, isEmpty);
  });
}
