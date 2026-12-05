import 'dart:typed_data';
import 'dart:collection';
import 'dart:math' as math;

/// Continuous processed-PCM history survives soft mutes, never target changes.
class NeuralPcmHistory {
  final _frames = ListQueue<({Uint8List pcm, double endMs})>();
  int _bytes = 0;
  void clear() {
    _frames.clear();
    _bytes = 0;
  }

  void add(Uint8List pcm, double endMs) {
    _frames.add((pcm: Uint8List.fromList(pcm), endMs: endMs));
    _bytes += pcm.length;
    while (_frames.length > 1 &&
        _bytes - _frames.first.pcm.length >= NeuralUtteranceGate.preRollBytes) {
      _bytes -= _frames.removeFirst().pcm.length;
    }
  }

  static Uint8List afterFloor(Uint8List pcm, double endMs, double floorMs) {
    if (endMs <= floorMs) return Uint8List(0);
    final startMs = endMs - pcm.length / 32;
    if (floorMs <= startMs) return pcm;
    final start = (((floorMs - startMs) * 32).ceil() + 1) ~/ 2 * 2;
    return start >= pcm.length
        ? Uint8List(0)
        : Uint8List.sublistView(pcm, start);
  }

  Uint8List after(double floorMs) {
    final out = BytesBuilder(copy: false);
    for (final frame in _frames)
      out.add(afterFloor(frame.pcm, frame.endMs, floorMs));
    final bytes = out.takeBytes();
    return bytes.length <= NeuralUtteranceGate.preRollBytes
        ? bytes
        : Uint8List.sublistView(
            bytes,
            bytes.length - NeuralUtteranceGate.preRollBytes,
          );
  }
}

/// Only the neural probability drives speech/quiet. Amplitude is never a VAD.
class NeuralUtteranceGate {
  static const historyMilliseconds = 500;
  static const frameBoundaryMilliseconds = 32;
  // Preserve the requested 500 ms plus one 512-sample inference-frame margin.
  static const preRollBytes =
      (historyMilliseconds + frameBoundaryMilliseconds) * 32;
  final _ring = Uint8List(preRollBytes);
  int _ringAt = 0, _ringSize = 0;
  final _utterance = BytesBuilder(copy: false);
  bool speaking = false, cloudEnded = false;
  bool get candidate => !speaking && voicedSamples > 0;
  int _bufferedBytes = 0;
  int get bufferedBytes => _bufferedBytes;
  int voicedSamples = 0, quietSamples = 0, totalSamples = 0;
  double _voicedLevelSamples = 0;
  double get meanMicLevel =>
      voicedSamples == 0 ? 0 : _voicedLevelSamples / voicedSamples;
  double get quietMilliseconds => quietSamples / 16;
  double get voicedMilliseconds => voicedSamples / 16;
  double get totalMilliseconds => totalSamples / 16;

  void reset() {
    _ringAt = _ringSize = 0;
    _utterance.clear();
    _bufferedBytes = 0;
    speaking = cloudEnded = false;
    voicedSamples = quietSamples = totalSamples = 0;
    _voicedLevelSamples = 0;
  }

  void seedHistory(Uint8List pcm) {
    final start = (pcm.length - preRollBytes).clamp(0, pcm.length);
    for (var i = start; i < pcm.length; i++) {
      _ring[_ringAt] = pcm[i];
      _ringAt = (_ringAt + 1) % preRollBytes;
      if (_ringSize < preRollBytes) _ringSize++;
    }
  }

  bool add(Uint8List pcm, double probability) {
    if (pcm.isEmpty) return false;
    // A slightly earlier neural onset retains soft initial p/t/th in the
    // required 500 ms history. Breath/noise still needs neural speech evidence.
    final voice = probability >= (speaking ? .35 : .4);
    if (!speaking && !candidate && !voice) {
      for (final sample in pcm) {
        _ring[_ringAt] = sample;
        _ringAt = (_ringAt + 1) % preRollBytes;
        if (_ringSize < preRollBytes) _ringSize++;
      }
      return false;
    }
    final startingCandidate = !speaking && !candidate;
    if (startingCandidate) {
      final first = (_ringAt - _ringSize + preRollBytes) % preRollBytes;
      final history = Uint8List(_ringSize);
      for (var i = 0; i < history.length; i++) {
        history[i] = _ring[(first + i) % preRollBytes];
      }
      _utterance.add(history);
      _bufferedBytes = history.length;
    }
    _utterance.add(pcm);
    _bufferedBytes += pcm.length;
    final samples = pcm.length ~/ 2;
    totalSamples += samples;
    if (voice) {
      if (quietSamples >= 16 * 96) cloudEnded = false;
      // A measurement for tutor feedback only. VAD and endpoints still use
      // the existing probability threshold and sample counters.
      if (samples > 0) {
        final data = ByteData.sublistView(pcm);
        var energy = 0.0;
        for (var i = 0; i < samples * 2; i += 2) {
          final value = data.getInt16(i, Endian.little) / 32768;
          energy += value * value;
        }
        final level = ((math.sqrt(energy / samples) - .003) * 7).clamp(
          0.0,
          1.0,
        );
        _voicedLevelSamples += level * samples;
      }
      voicedSamples += samples;
      quietSamples = 0;
    } else {
      quietSamples += samples;
    }
    // Keep the first 32 ms in the candidate's pre-roll, but do not open an
    // ASR turn or animate listening for a single false neural spike.
    if (!speaking && voicedSamples >= 1024) {
      speaking = true;
      return true;
    }
    if (candidate && quietSamples >= 1024) {
      final recent = buffered;
      reset();
      seedHistory(recent);
    }
    return false;
  }

  Uint8List get buffered => _utterance.toBytes();
  static List<String> tokens(String text) =>
      RegExp(r"[a-z]+(?:'[a-z]+)?")
          .allMatches(text.toLowerCase().replaceAll(RegExp('[‘’]'), "'"))
          .map((item) => item[0]!)
          .toList();
  static bool completeTarget(String target, String transcript) {
    if (RegExp(r'[\u4e00-\u9fff0-9]').hasMatch(transcript)) return false;
    final expected = tokens(target), actual = tokens(transcript);
    return expected.isNotEmpty &&
        expected.length == actual.length &&
        expected.indexed.every((item) => item.$2 == actual[item.$1]);
  }

  bool ready({
    required bool fixed,
    required String target,
    required String transcript,
  }) {
    if (!speaking || voicedSamples < 1024) return false; // 64 ms neural voice.
    if (fixed && completeTarget(target, transcript) && quietMilliseconds >= 160)
      return true;
    // A cloud sentence event cannot cut a natural half-second hesitation.
    if (cloudEnded && quietMilliseconds >= (fixed ? 800 : 640)) return true;
    // Transport/provider fallback; normal endpointing uses the two signals above.
    return quietMilliseconds >= 1800;
  }
}
