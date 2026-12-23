import 'dart:math' as math;
import 'dart:typed_data';

const ringtoneSampleRate = 22050;

/// Builds one cycle of a classic two-burst phone ring as a mono 16-bit PCM
/// WAV file: two short bursts of a dual tone, then silence. Looping the file
/// gives a continuous ring without bundling a binary asset.
///
/// [buildRingbackWav] is the single long tone a caller hears.
Uint8List buildRingtoneWav({
  int sampleRate = ringtoneSampleRate,
  double lowHz = 440,
  double highHz = 480,
  double burstSeconds = 0.9,
  double burstGapSeconds = 0.3,
  double cycleSeconds = 4.0,
  double amplitude = 0.7,
  int bursts = 2,
}) {
  final totalSamples = (cycleSeconds * sampleRate).round();
  final burstSamples = (burstSeconds * sampleRate).round();
  final gapSamples = (burstGapSeconds * sampleRate).round();
  final fadeSamples = (0.02 * sampleRate).round();

  final pcm = Int16List(totalSamples);
  for (var i = 0; i < totalSamples; i++) {
    final burst = i ~/ (burstSamples + gapSamples);
    final local = i % (burstSamples + gapSamples);
    if (burst >= bursts || local >= burstSamples) continue;

    var envelope = 1.0;
    if (local < fadeSamples) {
      envelope = local / fadeSamples;
    } else if (burstSamples - local < fadeSamples) {
      envelope = (burstSamples - local) / fadeSamples;
    }

    final t = i / sampleRate;
    final wave = (math.sin(2 * math.pi * lowHz * t) +
            math.sin(2 * math.pi * highHz * t)) /
        2;
    pcm[i] = (wave * envelope * amplitude * 32767).round();
  }

  final dataBytes = pcm.lengthInBytes;
  final header = ByteData(44);
  void writeAscii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      header.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  header.setUint32(4, 36 + dataBytes, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  writeAscii(36, 'data');
  header.setUint32(40, dataBytes, Endian.little);

  final out = Uint8List(44 + dataBytes);
  out.setRange(0, 44, header.buffer.asUint8List());
  out.setRange(44, out.length, pcm.buffer.asUint8List());
  return out;
}

/// The North American "ringing" tone: two seconds on, four seconds off.
Uint8List buildRingbackWav() => buildRingtoneWav(
      bursts: 1,
      burstSeconds: 2,
      burstGapSeconds: 0,
      cycleSeconds: 6,
      amplitude: 0.25,
    );
