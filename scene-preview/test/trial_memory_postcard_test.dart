import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/features/lesson/application/trial_memory.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_postcard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'local calendar reunion needs two days and only plays on the first visit',
    () async {
      SharedPreferences.setMockInitialValues({
        TrialMemory.lastVisitKey: '2026-12-24',
      });
      final prefs = await SharedPreferences.getInstance();
      final memory = TrialMemory(preferences: Future.value(prefs));
      expect(await memory.enter(now: DateTime(2026, 12, 25, 23)), isFalse);
      expect(await memory.enter(now: DateTime(2026, 12, 27)), isTrue);
      expect(await memory.enter(now: DateTime(2026, 12, 27, 15)), isFalse);
      expect(
        TrialMemory.preview(Uri.parse('https://example.test/?reunion=1')),
        isTrue,
      );
      expect(
        TrialMemory.preview(Uri.parse('https://example.test/?reunion=true')),
        isFalse,
      );
      expect(
        await memory.enter(now: DateTime(2026, 12, 27), preview: true),
        isTrue,
      );
      expect(
        await memory.enter(now: DateTime(2026, 12, 27), preview: true),
        isFalse,
      );
      expect(prefs.getString(TrialMemory.lastVisitKey), '2026-12-27');
    },
  );

  test('bounded FIFO struggles survive reentry and a clean pass consumes exactly one key', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final memory = TrialMemory(preferences: Future.value(prefs));
    expect(await memory.enter(), isFalse);
    for (var i = 0; i < 61; i++) {
      memory.rememberStruggle('course', 'step-$i');
    }
    final other = TrialMemory(preferences: Future.value(prefs));
    await other.enter();
    expect(other.clearOnFirstPass('course', 'step-0'), isFalse);
    expect(other.clearOnFirstPass('another-course', 'step-60'), isFalse);
    expect(other.clearOnFirstPass('course', 'step-60'), isTrue);
    expect(other.clearOnFirstPass('course', 'step-60'), isFalse);
    expect(prefs.getStringList(TrialMemory.strugglesKey), hasLength(59));
  });

  test(
    'private WAV is capped, trims silence and normalizes a copy near -3 dBFS',
    () {
      final pcm = Uint8List(220000), data = ByteData.sublistView(pcm);
      for (var i = 10000; i < 210000; i += 2) {
        data.setInt16(i, i % 4 == 0 ? 4800 : -4800, Endian.little);
      }
      final wav = TrialVoicePostcard.trimCapture(pcm)!;
      final view = ByteData.sublistView(wav);
      expect(String.fromCharCodes(wav.take(4)), 'RIFF');
      expect(view.getUint32(24, Endian.little), 16000);
      expect(view.getUint16(34, Endian.little), 16);
      expect(wav.length, 160000);
      final copy = TrialVoicePostcard(wav, 'Test.', 80).normalizedWav();
      expect(
        ByteData.sublistView(copy).getInt16(17000, Endian.little).abs(),
        23197,
      );
      expect(view.getInt16(17000, Endian.little).abs(), 4800);
      expect(TrialVoicePostcard.trimCapture(Uint8List(4000)), isNull);
      expect(
        TrialVoicePostcard.repeatScore({
          'result': {'PronAccuracy': 91, 'SuggestedScore': 96},
        }),
        96,
      );
      expect(
        TrialVoicePostcard.openScore({'clarity': 80}, clearAsr: false),
        94,
      );
    },
  );
}
