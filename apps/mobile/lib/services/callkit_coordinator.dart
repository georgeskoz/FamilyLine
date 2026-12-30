import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/call_session_model.dart';
import 'call_permissions.dart';
import 'callkit_bridge.dart';
import 'firestore_service.dart';
import 'quick_reply.dart';
import 'webrtc_service.dart';

/// Connects calls that were answered on the phone's ringing screen: CallKit on
/// iPhones, `IncomingCallActivity` on Android.
///
/// This runs while the phone is locked, when Flutter draws no frames. Riverpod
/// only refreshes providers during a frame, and screens are not built, so
/// everything here listens to Firebase directly.
class CallKitCoordinator {
  CallKitCoordinator({
    required CallKitBridge bridge,
    required FirestoreService firestore,
    required WebRtcService webrtc,
    required Stream<String?> uidChanges,
    Future<bool> Function({bool video})? requestPermissions,
    this.lookupTimeout = const Duration(seconds: 10),
  })  : _bridge = bridge,
        _firestore = firestore,
        _webrtc = webrtc,
        _uidChanges = uidChanges,
        _requestPermissions = requestPermissions ?? requestCallMediaPermissions;

  final CallKitBridge _bridge;
  final FirestoreService _firestore;
  final WebRtcService _webrtc;
  final Stream<String?> _uidChanges;
  final Future<bool> Function({bool video}) _requestPermissions;
  final Duration lookupTimeout;

  /// Called when an answered call needs its screen.
  void Function(String callId)? onShowCall;

  /// Called to ask which quick reply to send for a declined call.
  void Function(String callId)? onAskReply;

  StreamSubscription<String?>? _uidSub;
  final _sessionSubs = <String, StreamSubscription<CallSessionModel?>>{};
  final _delivered = <String>{};
  final _signedIn = Completer<void>();
  String? _uid;
  VoipToken? _token;
  String? _registered;

  /// The call answered on the system call screen, while it lasts.
  String? get answeredCallId => _answeredCallId;
  String? _answeredCallId;

  Future<void> start() async {
    if (!_bridge.isSupported) return;
    _uidSub = _uidChanges.listen((uid) {
      _uid = uid;
      if (uid == null) return;
      if (!_signedIn.isCompleted) _signedIn.complete();
      unawaited(_registerToken());
    });
    try {
      final token = await _bridge.start(_onEvent);
      if (token != null) {
        _token = token;
        await _registerToken();
      }
    } catch (e) {
      _log('start failed: $e');
    }
  }

  /// Rings for a call the open app saw first. False if the phone could not.
  Future<bool> ring(CallSessionModel call) async {
    final rang = await _bridge.reportIncoming(
      callId: call.id,
      callerName: call.callerLabel,
      video: call.type == CallType.video,
      startedAt: call.startedAt,
    );
    if (rang) _watch(call.id);
    return rang;
  }

  /// Stops this phone ringing for the person who is signing out.
  Future<void> unregister() async {
    final token = _registered;
    if (token == null) return;
    _registered = null;
    try {
      await _firestore.deleteVoipToken(token).timeout(lookupTimeout);
    } catch (e) {
      _log('could not remove push token: $e');
    }
  }

  void dispose() {
    unawaited(_uidSub?.cancel());
    for (final sub in _sessionSubs.values) {
      unawaited(sub.cancel());
    }
    _sessionSubs.clear();
  }

  Future<void> _registerToken() async {
    final uid = _uid;
    final token = _token;
    if (uid == null || token == null) return;
    try {
      await _firestore.saveVoipToken(
        uid: uid,
        token: token.token,
        environment: token.environment,
      );
      _registered = token.token;
    } catch (e) {
      _log('could not save push token: $e');
    }
  }

  void _onEvent(CallKitEvent event) {
    switch (event) {
      case CallKitTokenChanged(:final token):
        _token = token;
        unawaited(_registerToken());
      case CallKitIncoming(:final callId):
        unawaited(_whenSignedIn(() async => _watch(callId), callId));
      case CallKitAnswered(:final callId):
        unawaited(_whenSignedIn(() => _answer(callId), callId));
      case CallKitEnded(:final callId):
        unawaited(_whenSignedIn(() => _hangUp(callId), callId));
      case CallKitReplied(:final callId, :final reply):
        unawaited(_whenSignedIn(() => sendReply(callId, reply), callId));
      case CallKitAskReply(:final callId):
        onAskReply?.call(callId);
      case CallKitMissed(:final callId):
        _forget(callId);
      case CallKitMuted(:final muted):
        unawaited(_webrtc.toggleMute(muted));
    }
  }

  /// A push can start the app before Firebase has restored the sign-in.
  Future<void> _whenSignedIn(
    Future<void> Function() action,
    String callId,
  ) async {
    try {
      await _signedIn.future.timeout(lookupTimeout);
      await action();
    } catch (e) {
      _log('call $callId: $e');
      _forget(callId);
      await _bridge.end(callId, failed: true);
    }
  }

  /// Follows the call so the phone stops ringing, or hangs up, when the other
  /// side does.
  void _watch(String callId) {
    if (_sessionSubs.containsKey(callId)) return;
    _sessionSubs[callId] = _firestore.watchCallSession(callId).listen(
      (session) {
        // Firestore reports a call it has not fetched yet as missing.
        if (session == null) return;
        final status = session.status;
        if (status == CallSessionStatus.ringing) {
          if (_delivered.add(callId)) unawaited(_markDelivered(callId));
          return;
        }
        if (status == CallSessionStatus.active) {
          // Answered on another device, not on this call screen.
          if (_answeredCallId != callId) {
            _forget(callId);
            unawaited(_bridge.end(callId));
          }
          return;
        }
        final wasAnswered = _answeredCallId == callId;
        _forget(callId);
        unawaited(_bridge.end(callId));
        if (wasAnswered) unawaited(_webrtc.endCall(callId));
      },
      onError: (Object e) {
        _log('call $callId listener: $e');
        _forget(callId);
        unawaited(_bridge.end(callId, failed: true));
      },
    );
  }

  Future<void> _markDelivered(String callId) async {
    try {
      await _firestore.updateCallSession(callId, {
        'deliveredAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      _log('could not mark call $callId delivered: $e');
    }
  }

  Future<void> _answer(String callId) async {
    _answeredCallId = callId;
    final session = await _lookUp(callId);
    if (session.status != CallSessionStatus.ringing) {
      _forget(callId);
      await _bridge.end(callId);
      return;
    }
    _watch(callId);

    final previous = _webrtc.activeCallId;
    if (previous != null && previous != callId) {
      await _markEnded(previous);
      await _webrtc.endCall(previous);
    }

    // The screen explains a missing permission or a failed connection, so show
    // it before either can happen.
    onShowCall?.call(callId);
    try {
      final video = session.type == CallType.video;
      if (!await _requestPermissions(video: video)) {
        throw CallPermissionDeniedException();
      }
      // The person may have hung up while the permission prompt was open.
      if (_answeredCallId != callId) return;
      await _firestore.updateCallSession(callId, {
        'status': 'active',
        'answeredAt': DateTime.now().millisecondsSinceEpoch,
      });
      await _webrtc.answerCall(
        callId: callId,
        uid: _uid!,
        callType: session.type,
      );
    } catch (e) {
      _log('could not answer $callId: $e');
      if (_answeredCallId == callId) {
        _forget(callId);
        await _markEnded(callId);
      }
      await _bridge.end(callId, failed: true);
    }
  }

  /// Sends a quick reply, and declines the call if it still rings.
  Future<void> sendReply(String callId, QuickReply reply) async {
    _forget(callId);
    final CallSessionModel call;
    try {
      call = await _lookUp(callId);
    } catch (_) {
      await _markEnded(callId);
      rethrow;
    }
    await replyToCall(
      firestore: _firestore,
      webrtc: _webrtc,
      call: call,
      uid: _uid!,
      reply: reply,
    );
  }

  Future<CallSessionModel> _lookUp(String callId) => _firestore
      .watchCallSession(callId)
      .where((session) => session != null)
      .cast<CallSessionModel>()
      .first
      .timeout(lookupTimeout);

  Future<void> _offerReply(String callId) async {
    if (!_bridge.offersReplyAfterwards) return;
    try {
      final call = await _lookUp(callId);
      if (call.isOutsideFamily) return;
      await _bridge.offerReply(callId, call.callerName);
    } catch (e) {
      _log('could not offer a reply to $callId: $e');
    }
  }

  Future<void> _hangUp(String callId) async {
    final wasAnswered = _answeredCallId == callId;
    _forget(callId);
    // Saving waits for the network; the microphone must not.
    await Future.wait([
      if (wasAnswered) _webrtc.endCall(callId),
      _markEnded(callId),
      if (!wasAnswered) _offerReply(callId),
    ]);
  }

  Future<void> _markEnded(String callId) async {
    try {
      await _firestore.updateCallSession(callId, {
        'status': 'ended',
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      _log('could not end call $callId: $e');
    }
  }

  void _forget(String callId) {
    unawaited(_sessionSubs.remove(callId)?.cancel());
    if (_answeredCallId == callId) _answeredCallId = null;
  }

  void _log(String message) {
    // ignore: avoid_print
    print('[CallKit] $message');
  }
}

final callKitCoordinatorProvider = Provider<CallKitCoordinator>((ref) {
  final coordinator = CallKitCoordinator(
    bridge: CallKitBridge(),
    firestore: ref.read(firestoreServiceProvider),
    webrtc: ref.read(webRtcServiceProvider),
    uidChanges:
        FirebaseAuth.instance.authStateChanges().map((user) => user?.uid),
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
