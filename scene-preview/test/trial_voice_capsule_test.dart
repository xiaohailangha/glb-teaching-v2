import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/neural_utterance_gate.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_capsule.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_postcard.dart';

class _Store implements TrialVoiceCapsuleStore {
  final entries = <String, TrialVoiceCapsuleEntry>{};
  @override
  Future<TrialVoiceCapsuleEntry?> rememberFirst(
    TrialVoiceCapsuleEntry entry,
  ) async {
    final existing = entries[entry.key];
    if (existing == null) entries[entry.key] = entry;
    return existing;
  }
}

Uint8List _pcm(int value, {int bytes = 1024}) {
  final pcm = Uint8List(bytes), view = ByteData.sublistView(pcm);
  for (var i = 0; i < bytes; i += 2) {
    view.setInt16(i, value, Endian.little);
  }
  return pcm;
}

void main() {
  test(
    'mean level averages valid neural frames and drops pre-roll and silence',
    () {
      final gate = NeuralUtteranceGate()..seedHistory(_pcm(20000));
      expect(gate.add(_pcm(1200), .8), isFalse);
      expect(gate.add(_pcm(4400), .8), isTrue);
      final expected = (2800 / 32768 - .003) * 7;
      expect(gate.meanMicLevel, closeTo(expected, 1e-8));
      gate.add(_pcm(27000), .2);
      gate.add(_pcm(0), .1);
      expect(gate.meanMicLevel, closeTo(expected, 1e-8));
      gate.reset();
      expect(gate.meanMicLevel, 0);
      expect(gate.buffered, isEmpty);
    },
  );

  test(
    'same learner and question compare after exactly 24 hours or preview',
    () async {
      final store = _Store();
      final learner = TrialVoiceCapsule('learner', store: store);
      final other = TrialVoiceCapsule('other', store: store);
      final before = TrialVoicePostcard(
        TrialVoicePostcard.trimCapture(_pcm(4200))!,
        'My name is Jo.',
        80,
      );
      final after = TrialVoicePostcard(
        TrialVoicePostcard.trimCapture(_pcm(8200))!,
        'My name is Jo.',
        91,
      );
      final now = DateTime.utc(2026, 12, 4);
      expect(
        await learner.consider(
          'course',
          'first',
          before,
          preview: true,
          now: now,
        ),
        isNull,
      );
      expect(
        await other.consider('course', 'first', after, preview: true, now: now),
        isNull,
      );
      expect(
        await learner.consider(
          'other',
          'first',
          after,
          preview: true,
          now: now,
        ),
        isNull,
      );
      expect(
        await learner.consider(
          'course',
          'first',
          after,
          preview: false,
          now: now.add(const Duration(hours: 23, minutes: 59)),
        ),
        isNull,
      );
      final pair = await learner.consider(
        'course',
        'first',
        after,
        preview: false,
        now: now.add(const Duration(hours: 24)),
      );
      expect(pair?.beforePostcard.score, 80);
      expect(pair?.afterPostcard.score, 91);
      expect(
        await learner.consider(
          'course',
          'first',
          after,
          preview: true,
          now: now,
        ),
        isNotNull,
      );
      expect(
        TrialVoiceCapsule.preview(Uri.parse('https://example.test/?capsule=1')),
        isTrue,
      );
      expect(
        TrialVoiceCapsule.preview(
          Uri.parse('https://example.test/?capsule=on'),
        ),
        isFalse,
      );
      expect(
        await TrialVoiceCapsule(null)
            .consider('course', 'first', before, preview: true),
        isNull,
      );
    },
  );
}
