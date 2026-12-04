import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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

void main() {
  test('real WebAudio feedback uses 28 LRU buffers across two course owners', () async {
    final first = StepAudioPlayer();
    addTearDown(first.dispose);
    final bytes = shortWave();
    var loads = 0;
    Future<Uint8List> load() async {
      loads++;
      return bytes;
    }

    for (var i = 0; i < 28; i++) {
      await first.prepareFeedbackMedia('feedback-$i', load);
    }
    expect(loads, 28);
    final second = StepAudioPlayer();
    addTearDown(second.dispose);
    await first.dispose();
    await second.prepareFeedbackMedia('feedback-0', load);
    expect(loads, 28);
    for (var i = 28; i < 410; i++) {
      await second.prepareFeedbackMedia('feedback-$i', load);
      expect(StepAudioPlayer.feedbackBufferCount, 28);
      expect(StepAudioPlayer.feedbackBufferBytes, lessThan(600000));
    }
    await second.prepareFeedbackMedia('feedback-409', load);
    expect(loads, 410);
    await Future.wait([
      second.prepareFeedbackMedia('feedback-1', load),
      second.prepareFeedbackMedia('feedback-1', load),
    ]);
    expect(loads, 411);
    expect(StepAudioPlayer.feedbackBufferCount, 28);
  });
}
