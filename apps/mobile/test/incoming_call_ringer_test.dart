import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:familyline/services/incoming_call_ringer.dart';
import 'package:familyline/services/ringtone_generator.dart';

class _FakeAudio implements RingerAudio {
  int starts = 0;
  int stops = 0;
  bool playing = false;

  @override
  Future<void> start() async {
    starts++;
    playing = true;
  }

  @override
  Future<void> stop() async {
    stops++;
    playing = false;
  }
}

void main() {
  group('IncomingCallRinger', () {
    late _FakeAudio audio;
    late int vibrations;

    setUp(() {
      audio = _FakeAudio();
      vibrations = 0;
    });

    IncomingCallRinger makeRinger() => IncomingCallRinger(
          audio: audio,
          vibrate: () async => vibrations++,
          maxRingDuration: const Duration(seconds: 45),
          vibrationInterval: const Duration(seconds: 2),
        );

    test('starts audio and vibrates immediately, then repeats', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.startRinging('call-1');
        async.flushMicrotasks();
        expect(ringer.isRinging, isTrue);
        expect(audio.playing, isTrue);
        expect(vibrations, 1);

        async.elapse(const Duration(seconds: 6));
        expect(vibrations, 4);
        ringer.stop();
        async.flushMicrotasks();
      });
    });

    test('starting twice for the same call does not restart audio', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.startRinging('call-1');
        ringer.startRinging('call-1');
        async.flushMicrotasks();
        expect(audio.starts, 1);
        ringer.stop();
        async.flushMicrotasks();
      });
    });

    test('stop silences audio and vibration', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.startRinging('call-1');
        async.flushMicrotasks();
        ringer.stop();
        async.flushMicrotasks();
        expect(ringer.isRinging, isFalse);
        expect(audio.playing, isFalse);

        final before = vibrations;
        async.elapse(const Duration(seconds: 10));
        expect(vibrations, before);
      });
    });

    test('stop while idle is a no-op', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.stop();
        async.flushMicrotasks();
        expect(audio.stops, 0);
      });
    });

    test('a dismissed call does not ring again from a late snapshot', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.startRinging('call-1');
        async.flushMicrotasks();
        ringer.dismiss('call-1');
        async.flushMicrotasks();
        ringer.startRinging('call-1');
        async.flushMicrotasks();
        expect(ringer.isRinging, isFalse);
        expect(audio.playing, isFalse);

        ringer.startRinging('call-1', force: true);
        async.flushMicrotasks();
        expect(audio.playing, isTrue);
        ringer.stop();
        async.flushMicrotasks();
      });
    });

    test('stops on its own after the ring timeout', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.startRinging('call-1');
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 46));
        expect(ringer.isRinging, isFalse);
        expect(audio.playing, isFalse);
      });
    });

    test('does not ring for a call that is already past the timeout', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        final stale = DateTime.now().millisecondsSinceEpoch -
            const Duration(minutes: 2).inMilliseconds;
        ringer.startRinging('call-1', startedAt: stale);
        async.flushMicrotasks();
        expect(ringer.isRinging, isFalse);
        expect(audio.playing, isFalse);
      });
    });

    test('resumeIfRinging restarts audio only while ringing', () {
      fakeAsync((async) {
        final ringer = makeRinger();
        ringer.resumeIfRinging();
        async.flushMicrotasks();
        expect(audio.starts, 0);

        ringer.startRinging('call-1');
        async.flushMicrotasks();
        ringer.resumeIfRinging();
        async.flushMicrotasks();
        expect(audio.starts, 2);
        expect(audio.playing, isTrue);
        ringer.stop();
        async.flushMicrotasks();
      });
    });
  });

  group('buildRingtoneWav', () {
    test('produces a valid mono 16-bit PCM WAV with audible and silent parts',
        () {
      final wav = buildRingtoneWav();
      final data = ByteData.sublistView(wav);
      String tag(int o) => String.fromCharCodes(wav.sublist(o, o + 4));

      expect(tag(0), 'RIFF');
      expect(tag(8), 'WAVE');
      expect(tag(36), 'data');
      expect(data.getUint32(4, Endian.little), wav.length - 8);
      expect(data.getUint16(22, Endian.little), 1);
      expect(data.getUint16(34, Endian.little), 16);
      expect(data.getUint32(24, Endian.little), ringtoneSampleRate);

      final samples = (wav.length - 44) ~/ 2;
      expect(samples, ringtoneSampleRate * 4);

      int peak(int fromSample, int toSample) {
        var p = 0;
        for (var i = fromSample; i < toSample; i++) {
          final v = data.getInt16(44 + i * 2, Endian.little).abs();
          if (v > p) p = v;
        }
        return p;
      }

      expect(peak(0, ringtoneSampleRate ~/ 2), greaterThan(8000));
      expect(peak(ringtoneSampleRate * 3, samples), 0);
    });
  });
}
