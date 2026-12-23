import 'dart:async';
import 'dart:typed_data';

import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/services/call_diagnostics.dart';
import 'package:familyline/services/incoming_call_ringer.dart';
import 'package:familyline/services/ringback_player.dart';
import 'package:familyline/services/ringtone_generator.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAudio implements RingerAudio {
  final log = <String>[];
  Completer<void>? starting;

  @override
  Future<void> start() async {
    log.add('start');
    await starting?.future;
    log.add('started');
  }

  @override
  Future<void> stop() async => log.add('stop');
}

void main() {
  test('plays once however often the screen rebuilds', () async {
    final audio = _FakeAudio();
    final player = RingbackPlayer(audio: audio);
    await player.setPlaying(false);
    await player.setPlaying(true);
    await player.setPlaying(true);
    await player.setPlaying(false);
    expect(audio.log, ['start', 'started', 'stop']);
  });

  test('a quick answer cannot leave the tone running', () async {
    final audio = _FakeAudio()..starting = Completer<void>();
    final player = RingbackPlayer(audio: audio);
    unawaited(player.setPlaying(true));
    final stopped = player.setPlaying(false);
    audio.starting!.complete();
    await stopped;
    expect(audio.log.last, 'stop');
  });

  test('only the caller hears it, and only while the phone rings', () {
    bool plays({
      bool isCaller = true,
      WebRtcCallStatus rtc = WebRtcCallStatus.ringing,
      CallSessionStatus session = CallSessionStatus.ringing,
      bool finished = false,
    }) =>
        shouldPlayRingback(
          isCaller: isCaller,
          rtc: rtc,
          session: session,
          finished: finished,
        );
    expect(plays(), isTrue);
    expect(plays(isCaller: false), isFalse);
    expect(plays(session: CallSessionStatus.active), isFalse);
    expect(plays(rtc: WebRtcCallStatus.active), isFalse);
    expect(plays(finished: true), isFalse);
  });

  test('the tone is two seconds of sound, then four of silence', () {
    final wav = buildRingbackWav();
    final pcm = Int16List.sublistView(wav, 44);
    expect(pcm.length, ringtoneSampleRate * 6);
    const end = ringtoneSampleRate * 2;
    expect(pcm.take(end).any((s) => s != 0), isTrue);
    expect(pcm.skip(end).every((s) => s == 0), isTrue);
  });
}
