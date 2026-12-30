import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'quick_reply.dart';

/// This phone's address for incoming-call pushes.
class VoipToken {
  const VoipToken({required this.token, required this.environment});

  final String token;

  /// On iPhones, `production` for TestFlight and App Store builds and
  /// `development` for others. On Android phones, `android`.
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

/// What the person, or their phone, did with a call on the system call screen.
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
      'askReply' => CallKitAskReply(callId),
      'reply' => switch (QuickReply.parse(map['reply'])) {
          final reply? => CallKitReplied(callId, reply),
          null => null,
        },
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

/// The person tapped a quick reply on the ringing screen, or after declining.
class CallKitReplied extends CallKitEvent {
  const CallKitReplied(this.callId, this.reply);
  final String callId;
  final QuickReply reply;
}

/// The person opened the notification that offers the quick replies.
class CallKitAskReply extends CallKitEvent {
  const CallKitAskReply(this.callId);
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

/// Talks to `CallKitManager.swift` on iPhones and `CallManager.kt` on Android,
/// which show the ringing screen. Does nothing on the web.
class CallKitBridge {
  CallKitBridge({bool? supported, bool? offersReplyAfterwards})
      : isSupported = supported ?? (!kIsWeb && (Platform.isIOS || Platform.isAndroid)),
        offersReplyAfterwards = offersReplyAfterwards ?? (!kIsWeb && Platform.isIOS);

  static const _channel = MethodChannel('familyline/callkit');

  final bool isSupported;
  final bool offersReplyAfterwards;

  /// Starts delivering events, beginning with any from before Flutter was
  /// running, and returns the push token if there is one yet.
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

  /// Rings with the system call screen. False means the phone could not, and the
  /// app has to ring by itself.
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

  /// The iPhone's call screen has room for Answer and Decline only, so the quick
  /// replies come in a notification after declining.
  Future<void> offerReply(String callId, String callerName) async {
    if (!isSupported || !offersReplyAfterwards) return;
    try {
      await _channel.invokeMethod<void>('offerReply', {
        'callId': callId,
        'title': l10n.replyTo(callerName),
        'body': l10n.tapToSendAQuickReply,
        QuickReply.coming.name: l10n.coming,
        QuickReply.later.name: l10n.later,
      });
    } catch (e) {
      // ignore: avoid_print
      print('[CallKit] could not offer a reply to $callId: $e');
    }
  }

  /// Android silences the microphone of an app that is not on screen unless a
  /// notification says a call is going on. iPhones need nothing.
  static Future<void> holdMicrophone(bool hold) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>(hold ? 'holdMicrophone' : 'releaseMicrophone');
    } catch (e) {
      // ignore: avoid_print
      print('[CallKit] could not ${hold ? 'hold' : 'release'} the microphone: $e');
    }
  }
}
