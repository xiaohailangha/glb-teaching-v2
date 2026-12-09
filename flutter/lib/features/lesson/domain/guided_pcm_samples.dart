import 'dart:math' as math;
import 'dart:typed_data';

/// Mono, uncompressed PCM16 samples in a RIFF/WAVE container.
class GuidedPcmSamples {
  const GuidedPcmSamples._(
    this._bytes,
    this._offset,
    this._byteCount,
    this.sampleRate,
  );

  final ByteData _bytes;
  final int _offset;
  final int _byteCount;
  final int sampleRate;

  double get durationMs => _byteCount * 500 / sampleRate;
  int get _sampleCount => _byteCount ~/ 2;

  /// Use [requireWholeSamples] when incomplete or empty audio must be rejected.
  /// By default a trailing incomplete sample is ignored when measuring PCM.
  static GuidedPcmSamples? fromWav(
    Uint8List input, {
    bool requireWholeSamples = false,
  }) {
    if (input.length < 44) return null;
    String tag(int at) => String.fromCharCodes(input.sublist(at, at + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;

    final bytes = ByteData.sublistView(input);
    var sampleRate = 0;
    for (var i = 12; i + 8 <= input.length;) {
      final type = tag(i);
      final size = bytes.getUint32(i + 4, Endian.little);
      final start = i + 8;
      if (start + size > input.length) return null;

      if (type == 'fmt ' && size >= 16) {
        if (bytes.getUint16(start, Endian.little) != 1 ||
            bytes.getUint16(start + 2, Endian.little) != 1 ||
            bytes.getUint16(start + 14, Endian.little) != 16) {
          return null;
        }
        sampleRate = bytes.getUint32(start + 4, Endian.little);
      } else if (type == 'data' && sampleRate > 0) {
        if (requireWholeSamples && (size == 0 || size.isOdd)) return null;
        return GuidedPcmSamples._(bytes, start, size, sampleRate);
      }
      i = start + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }

  /// Length of the requested interval backed by actual whole samples.
  double realMilliseconds(int start, int stop) {
    final count = math.max(0, _sampleAt(stop) - _sampleAt(start));
    return count * 1000 / sampleRate;
  }

  double rms(int start, int stop) {
    final from = _sampleAt(start);
    final to = _sampleAt(stop);
    if (to <= from) return 0;
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      final value = _bytes.getInt16(_offset + i * 2, Endian.little) / 32768;
      sum += value * value;
    }
    return math.sqrt(sum / (to - from));
  }

  int _sampleAt(int ms) => (ms * sampleRate ~/ 1000).clamp(0, _sampleCount);
}
