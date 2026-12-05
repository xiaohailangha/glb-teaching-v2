@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_capsule.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_postcard.dart';

void main() {
  test('IndexedDB preserves the first sample, evicts oldest and stays below eight MB', () async {
    final capsule = TrialVoiceCapsule('fifo-browser');
    final pcm = Uint8List(165000);
    final data = ByteData.sublistView(pcm);
    for (var i = 0; i < pcm.length; i += 2) {
      data.setInt16(i, 4300, Endian.little);
    }
    final wav = TrialVoicePostcard.trimCapture(pcm)!;
    final first = TrialVoicePostcard(wav, 'I am ready.', 82);
    final second = TrialVoicePostcard(wav, 'I am ready.', 93);
    final now = DateTime.utc(2026, 12, 6);
    // Equal timestamps deliberately test insertion order at millisecond ties.
    for (var i = 0; i < 50; i++) {
      expect(
        await capsule.consider(
          'course',
          'step-$i',
          first,
          preview: false,
          now: now,
        ),
        isNull,
      );
    }
    final comparison = await capsule.consider(
      'course',
      'step-0',
      second,
      preview: true,
      now: now,
    );
    expect(comparison?.beforePostcard.score, 82);
    expect(
      comparison?.beforePostcard.wavBytes.length,
      TrialVoiceCapsuleEntry.maxStoredWavBytes,
    );
    expect(
      TrialVoiceCapsuleEntry.maxStoredWavBytes *
          TrialVoiceCapsuleEntry.capacity,
      lessThan(8000000),
    );
    expect(
      await capsule.consider(
        'course',
        'step-50',
        first,
        preview: true,
        now: now,
      ),
      isNull,
    );
    expect(
      await capsule.consider(
        'course',
        'step-2',
        second,
        preview: true,
        now: now,
      ),
      isNotNull,
    );
    expect(
      await capsule.consider(
        'course',
        'step-0',
        second,
        preview: true,
        now: now,
      ),
      isNull,
    );
    expect(
      await capsule.consider(
        'course',
        'step-1',
        second,
        preview: true,
        now: now,
      ),
      isNull,
    );
    final reopened = TrialVoiceCapsule('fifo-browser');
    expect(
      (await reopened.consider(
        'course',
        'step-0',
        first,
        preview: true,
        now: now,
      ))?.beforePostcard.score,
      93,
    );
  });
}
