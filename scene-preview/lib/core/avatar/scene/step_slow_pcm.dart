import 'dart:math' as math;
import 'dart:typed_data';

const stepSlowReplayRate = .75;

/// Pitch-preserving waveform-similarity overlap-add. Each grain keeps the
/// original samples. A short alignment search minimizes jumps between grains.
Future<List<Float32List>> stretchStepSpeech(
  List<Float32List> channels,
  int sampleRate, {
  bool Function()? current,
}) async {
  final sourceLength = channels.first.length;
  final length = (sourceLength / stepSlowReplayRate).round();
  final output = [for (final _ in channels) Float32List(length)];
  final grain = (sampleRate * .034).round(),
      overlap = (sampleRate * .015).round();
  final hop = grain - overlap, search = (sampleRate * .006).round();
  var segment = 0;
  for (var dest = 0; dest < length; dest += hop) {
    if (current?.call() == false) return const [];
    final nominal = (dest * stepSlowReplayRate).round();
    var origin = nominal;
    if (dest != 0) {
      // Include variable gain in the score so loudness alone can't win.
      var bestScore = -double.infinity;
      final lower = math.max(0, nominal - search);
      final upper = math.min(sourceLength - overlap, nominal + search);
      for (var candidate = lower; candidate <= upper; candidate += 3) {
        var dot = 0.0, fromEnergy = 0.0, toEnergy = 0.0;
        for (var k = 0; k < overlap && dest + k < length; k += 4) {
          final a = output.first[dest + k], b = channels.first[candidate + k];
          dot += a * b;
          fromEnergy += a * a;
          toEnergy += b * b;
        }
        if (fromEnergy * toEnergy < 1e-12) continue;
        final score =
            dot / math.sqrt(fromEnergy * toEnergy) -
            .015 * (candidate - nominal).abs() / search;
        if (score > bestScore) {
          bestScore = score;
          origin = candidate;
        }
      }
    }
    for (var c = 0; c < channels.length; c++) {
      final source = channels[c], target = output[c];
      for (var k = 0; k < grain && dest + k < length; k++) {
        final point = origin + k;
        final incoming = point < sourceLength ? source[point] : 0.0;
        final blend = dest != 0 && k < overlap ? k / overlap : 1.0;
        target[dest + k] += (incoming - target[dest + k]) * blend;
      }
    }
    if (++segment % 18 == 0) await Future<void>.delayed(Duration.zero);
  }
  return output;
}
