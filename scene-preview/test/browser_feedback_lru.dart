import 'dart:convert';
import 'dart:typed_data';

import 'package:web/web.dart' as web;
import 'package:snow_speaks/core/avatar/scene/step_audio_web.dart';

Uint8List shortWave() {
  const rate = 16000, samples = 1600;
  final wave = ByteData(44 + samples * 2);
  void label(int offset, String text) {
    for (final (index, unit) in text.codeUnits.indexed) {
      wave.setUint8(offset + index, unit);
    }
  }

  label(0, 'RIFF');
  wave.setUint32(4, wave.lengthInBytes - 8, Endian.little);
  label(8, 'WAVE');
  label(12, 'fmt ');
  wave.setUint32(16, 16, Endian.little);
  wave.setUint16(20, 1, Endian.little);
  wave.setUint16(22, 1, Endian.little);
  wave.setUint32(24, rate, Endian.little);
  wave.setUint32(28, rate * 2, Endian.little);
  wave.setUint16(32, 2, Endian.little);
  wave.setUint16(34, 16, Endian.little);
  label(36, 'data');
  wave.setUint32(40, samples * 2, Endian.little);
  return wave.buffer.asUint8List();
}

void require(bool condition, String message) {
  if (!condition) throw StateError(message);
}

// Build this entry point for Web and read the result from the document body.
Future<void> main() async {
  final first = StepAudioPlayer(), second = StepAudioPlayer();
  final bytes = shortWave();
  var loads = 0, peakBuffers = 0, peakBytes = 0;

  Future<Uint8List> load() async {
    loads++;
    return bytes;
  }

  void sample() {
    final count = StepAudioPlayer.feedbackBufferCount;
    final bytes = StepAudioPlayer.feedbackBufferBytes;
    if (count > peakBuffers) peakBuffers = count;
    if (bytes > peakBytes) peakBytes = bytes;
    require(count <= 28 && bytes < 600000, 'Feedback LRU exceeded its budget');
  }

  try {
    for (var i = 0; i < 28; i++) {
      await first.prepareFeedbackMedia('feedback-$i', load);
      sample();
    }
    require(loads == 28, 'Initial heads were decoded more than once');
    await first.dispose();
    await second.prepareFeedbackMedia('feedback-0', load);
    require(loads == 28, 'Course switch discarded a ready feedback buffer');
    for (var i = 28; i < 410; i++) {
      await second.prepareFeedbackMedia('feedback-$i', load);
      sample();
    }
    await second.prepareFeedbackMedia('feedback-409', load);
    require(loads == 410, 'Latest entry was not retained');
    await Future.wait([
      second.prepareFeedbackMedia('feedback-1', load),
      second.prepareFeedbackMedia('feedback-1', load),
    ]);
    require(loads == 411, 'Evicted clip did not use one shared on-demand decode');
    sample();
    web.document.body!.textContent = jsonEncode({
      'passed': true,
      'uniqueClips': 410,
      'courseOwners': 2,
      'peakBuffers': peakBuffers,
      'peakBytes': peakBytes,
      'decodedLoads': loads,
    });
  } catch (error) {
    web.document.body!.textContent = jsonEncode({
      'passed': false, 'error': error.toString(),
    });
  } finally {
    await first.dispose();
    await second.dispose();
  }
}
