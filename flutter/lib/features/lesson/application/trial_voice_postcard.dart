import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/avatar/scene/speech_client.dart' show pcmToWav;

class TrialVoicePostcard {
  const TrialVoicePostcard(this.wavBytes, this.text, this.score);

  static const maxWavBytes = 160000;
  static const _header = 44;
  final Uint8List wavBytes;
  final String text;
  final double score;

  // Leave 80 ms on either side of the energy boundaries to preserve soft
  // consonants while discarding the VAD's long pre-roll and trailing silence.
  static Uint8List? trimCapture(Uint8List bytes, {bool wav = false}) {
    final start = wav ? _header : 0;
    if (bytes.length < start + 2) return null;
    final data = ByteData.sublistView(bytes);
    const window = 320;
    var first = -1, last = -1;
    for (var frame = start; frame + 1 < bytes.length; frame += window) {
      var energy = 0;
      final limit = math.min(frame + window, bytes.length - 1);
      for (var offset = frame; offset < limit; offset += 2) {
        final sample = data.getInt16(offset, Endian.little);
        energy += sample * sample;
      }
      if (energy > (limit - frame + 1) ~/ 2 * 96 * 96) {
        if (first < 0) first = frame;
        last = limit & ~1;
      }
    }
    if (first < 0) return null;
    final left = math.max(start, first - 2560);
    final right = math.min(
      math.min(bytes.length & ~1, last + 2560),
      left + maxWavBytes - _header,
    );
    return pcmToWav(Uint8List.sublistView(bytes, left, right));
  }

  Uint8List normalizedWav() {
    final out = Uint8List.fromList(wavBytes);
    final data = ByteData.sublistView(out);
    var peak = 1;
    for (var i = _header; i + 1 < data.lengthInBytes; i += 2) {
      peak = math.max(peak, data.getInt16(i, Endian.little).abs());
    }
    final gain = math.min(
      8.0,
      23197 / peak,
    ); // -3 dBFS, with a noise gain limit.
    final duration = (out.length - _header) ~/ 2;
    for (var i = 0; i < duration; i++) {
      final ramp = math.min(1.0, math.min(i, duration - 1 - i) / 96);
      final offset = _header + i * 2;
      final sample = data.getInt16(offset, Endian.little);
      data.setInt16(offset, (sample * gain * ramp).round(), Endian.little);
    }
    return out;
  }

  static double? repeatScore(Map response) {
    final sources = [
      response,
      response['Result'],
      response['result'],
      response['assessment'],
      response['assessment'] is Map ? response['assessment']['Result'] : null,
      response['judgement'],
    ].whereType<Map>();
    for (final name in [
      'SuggestedScore',
      'PronAccuracy',
      'suggestedScore',
      'pronAccuracy',
      'accuracy',
    ]) {
      for (final source in sources) {
        final score = _number(source[name]);
        if (score != null && score >= 0 && score <= 100) return score;
      }
    }
    return null;
  }

  static double openScore(Map response, {required bool clearAsr}) {
    final raw = _number(response['clarity'] ?? response['confidence']);
    final clarity = raw == null
        ? (clearAsr ? 1.0 : .55)
        : raw > 1
        ? raw / 100
        : raw;
    return 86 + clarity.clamp(0.0, 1.0) * 10;
  }

  static double? _number(Object? value) {
    final score = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value)
        : null;
    return score?.isFinite == true ? score : null;
  }
}
