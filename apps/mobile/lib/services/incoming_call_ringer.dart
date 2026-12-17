import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import 'ringtone_generator.dart';

const ringVibrationInterval = Duration(milliseconds: 1600);

/// Audio side of ringing, split out so the ringer logic can be tested
/// without platform plugins.
abstract class RingerAudio {
  Future<void> start();
  Future<void> stop();
}

/// Loops a generated ringtone through the speaker.
///
/// The iOS session uses the `playback` category so the ring is audible on the
/// loudspeaker even if the silent switch is on (a missed family call is worse
/// than a loud phone while the app is open). The session is deactivated in
/// [stop] before WebRTC starts, so flutter_webrtc can switch the shared
/// AVAudioSession to playAndRecord without fighting this player.
class JustAudioRingerAudio implements RingerAudio {
  AudioPlayer? _player;
  AudioSession? _session;
  File? _file;

  Future<File> _ringtoneFile() async {
    final cached = _file;
    if (cached != null && await cached.exists()) return cached;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/familyline_ringtone.wav');
    await file.writeAsBytes(buildRingtoneWav(), flush: true);
    return _file = file;
  }

  @override
  Future<void> start() async {
    final session = await AudioSession.instance;
    _session = session;
    await session.configure(
      const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionMode: AVAudioSessionMode.defaultMode,
        avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.duckOthers,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.sonification,
          usage: AndroidAudioUsage.notificationRingtone,
        ),
        androidAudioFocusGainType:
            AndroidAudioFocusGainType.gainTransientMayDuck,
      ),
    );

    final file = await _ringtoneFile();
    final player = AudioPlayer();
    _player = player;
    await player.setFilePath(file.path);
    await player.setLoopMode(LoopMode.one);
    await player.setVolume(1.0);
    // Not awaited: play() completes only when playback finishes.
    unawaited(player.play());
  }

  @override
  Future<void> stop() async {
    final player = _player;
    _player = null;
    if (player != null) {
      try {
        await player.stop();
      } catch (e) {
        _log('player.stop failed', e);
      }
      try {
        await player.dispose();
      } catch (e) {
        _log('player.dispose failed', e);
      }
    }
    final session = _session;
    _session = null;
    if (session != null) {
      try {
        await session.setActive(false);
      } catch (e) {
        _log('audio session deactivate failed', e);
      }
    }
  }
}

/// Rings and vibrates while a call is incoming. Idempotent: starting for the
/// same call twice does nothing, and stopping when idle does nothing.
class IncomingCallRinger {
  IncomingCallRinger({
    RingerAudio? audio,
    Future<void> Function()? vibrate,
    this.maxRingDuration = const Duration(milliseconds: callRingTimeoutMs),
    this.vibrationInterval = ringVibrationInterval,
  })  : _audio = audio ?? JustAudioRingerAudio(),
        _vibrate = vibrate ?? _defaultVibrate;

  final RingerAudio _audio;
  final Future<void> Function() _vibrate;
  final Duration maxRingDuration;
  final Duration vibrationInterval;

  String? _callId;
  final _dismissed = <String>{};
  Timer? _vibrationTimer;
  Timer? _maxDurationTimer;
  Future<void> _audioOp = Future.value();

  bool get isRinging => _callId != null;
  String? get ringingCallId => _callId;

  static Future<void> _defaultVibrate() async {
    await HapticFeedback.vibrate();
    await HapticFeedback.heavyImpact();
  }

  /// Starts ringing for [callId]. [startedAt] (epoch ms) bounds the ring so it
  /// cannot go on forever if the caller disappears without ending the call.
  ///
  /// A call the user already answered or declined is [dismiss]ed and will not
  /// ring again from a late Firestore snapshot unless [force] is set.
  Future<void> startRinging(
    String callId, {
    int? startedAt,
    bool force = false,
  }) async {
    if (force) _dismissed.remove(callId);
    if (_dismissed.contains(callId) || _callId == callId) return;
    final wasRinging = _callId != null;
    _callId = callId;

    _maxDurationTimer?.cancel();
    var remaining = maxRingDuration;
    if (startedAt != null) {
      final elapsedMs = math.max(
        0,
        DateTime.now().millisecondsSinceEpoch - startedAt,
      );
      remaining = maxRingDuration - Duration(milliseconds: elapsedMs);
    }
    if (remaining <= Duration.zero) {
      await stop();
      return;
    }
    _maxDurationTimer = Timer(remaining, () => unawaited(stop()));

    if (wasRinging) return;
    _vibrationTimer?.cancel();
    _buzz();
    _vibrationTimer = Timer.periodic(vibrationInterval, (_) => _buzz());
    await _enqueueAudio(_audio.start);
  }

  /// Re-arms audio after the OS paused it (e.g. app resumed from background).
  Future<void> resumeIfRinging() async {
    if (_callId == null) return;
    await _enqueueAudio(() async {
      await _audio.stop();
      if (_callId != null) await _audio.start();
    });
  }

  /// Stops ringing and keeps [callId] silent for the rest of this app run.
  Future<void> dismiss(String callId) {
    _dismissed.add(callId);
    return stop();
  }

  Future<void> stop() async {
    if (_callId == null && _vibrationTimer == null) return;
    _callId = null;
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    _maxDurationTimer?.cancel();
    _maxDurationTimer = null;
    await _enqueueAudio(_audio.stop);
  }

  void _buzz() {
    unawaited(_vibrate().catchError((Object e) => _log('vibrate failed', e)));
  }

  // Start/stop run strictly in order so a quick answer cannot leave a player
  // ringing after stop() returned.
  Future<void> _enqueueAudio(Future<void> Function() op) {
    final next = _audioOp.then((_) async {
      try {
        await op();
      } catch (e) {
        _log('ringer audio failed', e);
      }
    });
    _audioOp = next;
    return next;
  }

  void dispose() {
    unawaited(stop());
  }
}

void _log(String message, Object error) {
  if (kDebugMode) {
    // ignore: avoid_print
    print('[Ringer] $message: $error');
  }
}

final incomingCallRingerProvider = Provider<IncomingCallRinger>((ref) {
  final ringer = IncomingCallRinger();
  ref.onDispose(ringer.dispose);
  return ringer;
});
