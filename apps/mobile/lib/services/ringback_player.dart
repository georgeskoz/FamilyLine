import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'incoming_call_ringer.dart';
import 'ringtone_generator.dart';

/// Loops the ringback tone inside the audio session WebRTC already set up.
/// It must not configure or release that session: doing so would cut the call
/// off from the microphone.
class RingbackAudio implements RingerAudio {
  AudioPlayer? _player;

  @override
  Future<void> start() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/familyline_ringback.wav');
    if (!await file.exists()) {
      await file.writeAsBytes(buildRingbackWav(), flush: true);
    }
    final player = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
    );
    _player = player;
    await player.setFilePath(file.path);
    await player.setLoopMode(LoopMode.one);
    // Not awaited: play() completes only when playback finishes.
    unawaited(player.play());
  }

  @override
  Future<void> stop() async {
    final player = _player;
    _player = null;
    await player?.dispose();
  }
}

/// The tone a caller hears while the other phone rings.
class RingbackPlayer {
  RingbackPlayer({RingerAudio? audio}) : _audio = audio ?? RingbackAudio();

  final RingerAudio _audio;
  bool _playing = false;
  Future<void> _op = Future.value();

  bool get isPlaying => _playing;

  /// Starts or stops the tone. Repeating the current state does nothing.
  Future<void> setPlaying(bool playing) {
    if (playing == _playing) return _op;
    _playing = playing;
    // In order, so a quick answer cannot leave the tone running.
    return _op = _op.then((_) async {
      try {
        await (playing ? _audio.start() : _audio.stop());
      } catch (e) {
        // ignore: avoid_print
        print('[Ringback] ${playing ? 'start' : 'stop'} failed: $e');
      }
    });
  }
}

final ringbackPlayerProvider = Provider<RingbackPlayer>((ref) {
  final player = RingbackPlayer();
  ref.onDispose(() => unawaited(player.setPlaying(false)));
  return player;
});
