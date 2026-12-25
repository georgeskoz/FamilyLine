import 'package:flutter/foundation.dart';

/// Who has their camera on in a call.
///
/// Every call carries room for video from the start, so either person can turn
/// their camera on or off without reconnecting. Each phone announces its own
/// camera at `calls/{callId}/camera/{uid}`; nobody can turn on anyone else's.
@immutable
class CallVideoState {
  const CallVideoState({
    this.cameraOn = false,
    this.peerCameraOn = false,
    this.peerCanSwitch = false,
    this.hasVideoLine = false,
    this.startedAsVideo = false,
  });

  final bool cameraOn;
  final bool peerCameraOn;

  /// The other person's app announces its camera. Older versions do not, and
  /// would never show a camera that is turned on during a voice call.
  final bool peerCanSwitch;

  /// Both sides agreed on room for video when the call connected.
  final bool hasVideoLine;
  final bool startedAsVideo;

  bool get isVideo => cameraOn || peerCameraOn;
  bool get canSwitch => hasVideoLine && (peerCanSwitch || startedAsVideo);

  CallVideoState copyWith({
    bool? cameraOn,
    bool? peerCameraOn,
    bool? peerCanSwitch,
    bool? hasVideoLine,
  }) {
    return CallVideoState(
      cameraOn: cameraOn ?? this.cameraOn,
      peerCameraOn: peerCameraOn ?? this.peerCameraOn,
      peerCanSwitch: peerCanSwitch ?? this.peerCanSwitch,
      hasVideoLine: hasVideoLine ?? this.hasVideoLine,
      startedAsVideo: startedAsVideo,
    );
  }

  /// Applies `calls/{callId}/camera`, a map of uid to whether it is on.
  CallVideoState withSignal(Object? value, {required String localUid}) {
    if (value is! Map) return this;
    for (final entry in value.entries) {
      final on = entry.value;
      if (entry.key == localUid || on is! bool) continue;
      return copyWith(peerCameraOn: on, peerCanSwitch: true);
    }
    return this;
  }
}
