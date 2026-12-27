import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// This phone's address for incoming-call pushes.
class VoipToken {
  const VoipToken({required this.token, required this.environment});

  final String token;

  /// `production` for TestFlight and App Store builds, `development` for other
  /// iPhone builds, or `android`.
  final String environment;

  static VoipToken? fromMap(Map<dynamic, dynamic>? map) {
    final token = map?['token'] as String?;
    if (token == null || token.isEmpty) return null;
    return VoipToken(
      token: token,
      environment: map?['environment'] as String? ?? 'production',
    );
  }
}

/// What the person, or the phone, did with a call on the system call screen.
sealed class CallKitEvent {
  const CallKitEvent();

  static CallKitEvent? fromMap(Map<dynamic, dynamic> map) {
    if (map['type'] == 'token') {
      final token = VoipToken.fromMap(map);
      return token == null ? null : CallKitTokenChanged(token);
    }
    final callId = map['callId'] as String?;
    if (callId == null) return null;
    return switch (map['type']) {
      'incoming' => CallKitIncoming(callId),
      'answer' => CallKitAnswered(callId),
      'end' => CallKitEnded(callId),
      'missed' => CallKitMissed(callId),
      'mute' => CallKitMuted(callId, map['muted'] == true),
      _ => null,
    };
  }
}

class CallKitTokenChanged extends CallKitEvent {
  const CallKitTokenChanged(this.token);
  final VoipToken token;
}

/// A push made the phone ring.
class CallKitIncoming extends CallKitEvent {
  const CallKitIncoming(this.callId);
  final String callId;
}

class CallKitAnswered extends CallKitEvent {
  const CallKitAnswered(this.callId);
  final String callId;
}

/// The person declined or hung up.
class CallKitEnded extends CallKitEvent {
  const CallKitEnded(this.callId);
  final String callId;
}

class CallKitMissed extends CallKitEvent {
  const CallKitMissed(this.callId);
  final String callId;
}

class CallKitMuted extends CallKitEvent {
  const CallKitMuted(this.callId, this.muted);
  final String callId;
  final bool muted;
}

/// Talks to `CallKitManager.swift` on iPhone and `CallManager.kt` on Android.
/// Does nothing on other platforms.
class CallKitBridge {
  CallKitBridge({bool? supported})
      : isSupported = supported ?? (!kIsWeb && (Platform.isIOS || Platform.isAndroid));

  static const _channel = MethodChannel('familyline/callkit');

  final bool isSupported;

  /// Starts delivering events, beginning with any from before Flutter was
  /// running, and returns the push token if the phone has one ready. Android
  /// sends it a moment later instead.
  Future<VoipToken?> start(void Function(CallKitEvent) onEvent) async {
    if (!isSupported) return null;
    void deliver(Object? raw) {
      if (raw is! Map) return;
      final event = CallKitEvent.fromMap(raw);
      if (event != null) onEvent(event);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event') deliver(call.arguments);
    });
    final state = await _channel.invokeMapMethod<String, dynamic>('ready');
    (state?['events'] as List? ?? const []).forEach(deliver);
    return VoipToken.fromMap(state?['token'] as Map?);
  }

  /// Rings with the system call screen. False means the phone could not, and
  /// the app has to ring by itself.
  Future<bool> reportIncoming({
    required String callId,
    required String callerName,
    required bool video,
    required int startedAt,
  }) async {
    if (!isSupported) return false;
    try {
      // "silenced" (a Focus mode) and "finished" (already declined) also
      // count: the app must not ring over the person's own choice.
      await _channel.invokeMethod<String>('report', {
        'callId': callId,
        'callerName': callerName,
        'video': video,
        'startedAt': startedAt.toDouble(),
      });
      return true;
    } catch (e) {
      // ignore: avoid_print
      print('[CallKit] could not report call $callId: $e');
      return false;
    }
  }

  Future<void> end(String callId, {bool failed = false}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('end', {
        'callId': callId,
        'failed': failed,
      });
    } catch (e) {
      // ignore: avoid_print
      print('[CallKit] could not end call $callId: $e');
    }
  }
}
