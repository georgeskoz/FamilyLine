import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps a call going when the person leaves the app. Android needs a visible
/// notification for that (`CallService.kt`); an iPhone does it by itself.
class CallBackground {
  CallBackground({bool? supported})
      : _supported = supported ?? (!kIsWeb && Platform.isAndroid);

  static const _channel = MethodChannel('familyline/callkit');

  final bool _supported;

  /// Call this once the microphone is on: Android refuses it to an app that is
  /// not on screen.
  Future<void> start(String callId, {required bool video}) =>
      _invoke('active', {'callId': callId, 'video': video});

  Future<void> stop(String callId) => _invoke('end', {'callId': callId});

  Future<void> _invoke(String method, Map<String, Object?> args) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (e) {
      // ignore: avoid_print
      print('[CallBackground] $method failed: $e');
    }
  }
}
