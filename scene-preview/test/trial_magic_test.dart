import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/step_slow_pcm.dart';
import 'package:snow_speaks/features/lesson/application/trial_classroom_effects.dart';
import 'package:snow_speaks/features/lesson/application/trial_memory.dart';
import 'package:snow_speaks/features/lesson/presentation/trial_magic_particles.dart';

void main() {
  test('slow replay extends the timeline to 4/3 and preserves pitch', () async {
    const rate = 16000, pitch = 220;
    final samples = Float32List.fromList(
      List.generate(rate, (i) => .6 * math.sin(2 * math.pi * i * pitch / rate)),
    );
    final [stretched] = await stretchStepSpeech([samples], rate);
    expect(stretched.length, (rate / .75).round());
    final start = (rate * .1).round(), end = (rate * 1.1).round();
    var crossings = 0;
    for (var i = start + 1; i < end; i++) {
      if (stretched[i - 1] <= 0 && stretched[i] > 0) crossings++;
    }
    expect(crossings, closeTo(pitch, 2));
    expect(
      await stretchStepSpeech([samples], rate, current: () => false),
      isEmpty,
    );
  });

  test(
    'time greetings follow the local calendar and are limited to one per day',
    () async {
      SharedPreferences.setMockInitialValues({});
      final memory = TrialMemory();
      expect(
        await memory.takeTimeGreeting(now: DateTime(2026, 12, 5, 5, 59)),
        isNull,
      );
      expect(
        await memory.takeTimeGreeting(now: DateTime(2026, 12, 5, 8, 59)),
        'morningGreeting',
      );
      expect(
        await memory.takeTimeGreeting(now: DateTime(2026, 12, 5, 23)),
        isNull,
      );
      expect(
        await memory.takeTimeGreeting(now: DateTime(2026, 12, 6, 2, 59)),
        'lateNightGreeting',
      );
      expect(
        await memory.takeTimeGreeting(now: DateTime(2026, 12, 7, 3)),
        isNull,
      );
      expect(
        await memory.takeTimeGreeting(now: DateTime(2026, 12, 7, 9)),
        isNull,
      );
      final preview = TrialMemory.greetingPreview(
        Uri.parse('https://test.dev/?greetingTime=night'),
      );
      expect(
        await memory.takeTimeGreeting(
          now: DateTime(2026, 12, 7, 14),
          preview: preview,
        ),
        'lateNightGreeting',
      );
    },
  );

  testWidgets(
    'magic preview selects the corresponding particle painter and honors reduced motion',
    (tester) async {
      for (final kind in TrialMagic.values) {
        expect(
          TrialMagicParticles.preview(
            Uri.parse('https://test.dev/?magic=${kind.name}'),
          ),
          kind,
        );
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(),
            child: TrialMagicParticles(key: ValueKey(kind), kind: kind),
          ),
        );
        await tester.pump(const Duration(milliseconds: 1100));
        final painter = find.descendant(
          of: find.byType(TrialMagicParticles),
          matching: find.byType(CustomPaint),
        );
        expect(painter, findsOneWidget);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: TrialMagicParticles(key: ValueKey(kind), kind: kind),
          ),
        );
        expect(painter, findsNothing);
      }
      expect(
        TrialMagicParticles.duration(TrialMagic.wish).inMilliseconds,
        2600,
      );
      expect(
        TrialMagicParticles.duration(TrialMagic.cheers).inMilliseconds,
        3000,
      );
      expect(
        TrialMagicParticles.preview(Uri.parse('https://test.dev/?magic=other')),
        isNull,
      );
    },
  );
}
