import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/trial_motion.dart';
import 'package:snow_speaks/core/avatar/scene/trial_reaction.dart';
import 'package:snow_speaks/core/avatar/trial_studio_light.dart';
import 'package:snow_speaks/features/settings/application/app_settings.dart';

void main() {
  test('classic studio exposes four distinct vertical time-of-day gradients', () {
    final gradients = [
      for (final period in TrialStudioTime.values)
        trialStudioGradient(14, preview: period),
    ];
    for (final gradient in gradients) {
      expect(gradient.begin, Alignment.topCenter);
      expect(gradient.end, Alignment.bottomCenter);
    }
    expect(gradients.toSet().length, 4);
  });

  test('studioTimeMode defaults to auto and migrates legacy theme strings', () {
    expect(parseTrialStudioTimeMode(null), TrialStudioTimeMode.auto);
    expect(parseTrialStudioTimeMode('nordic'), TrialStudioTimeMode.auto);
    expect(parseTrialStudioTimeMode('cinemaKlein'), TrialStudioTimeMode.auto);
    expect(parseTrialStudioTimeMode('pureKlein'), TrialStudioTimeMode.auto);
    expect(parseTrialStudioTimeMode('classic'), TrialStudioTimeMode.auto);
    expect(parseTrialStudioTimeMode('morning'), TrialStudioTimeMode.morning);
    expect(parseTrialStudioTimeMode('day'), TrialStudioTimeMode.day);
    expect(parseTrialStudioTimeMode('evening'), TrialStudioTimeMode.evening);
    expect(parseTrialStudioTimeMode('night'), TrialStudioTimeMode.night);
  });

  test('AppSettings keeps studioTimeMode fixed to automatic clock', () async {
    SharedPreferences.setMockInitialValues({'trial.studioTimeMode': 'evening'});
    final settings = AppSettings();
    await settings.load();
    expect(settings.studioTimeMode, TrialStudioTimeMode.auto);
    await settings.update(studioTimeMode: TrialStudioTimeMode.evening);
    expect(settings.studioTimeMode, TrialStudioTimeMode.auto);
    expect(settings.command['studioTimeMode'], 'auto');

    final reloaded = AppSettings();
    await reloaded.load();
    expect(reloaded.studioTimeMode, TrialStudioTimeMode.auto);
  });

  test('TrialReaction partitions Blink + EmotionBlink <= 1.0 on all motions', () {
    final reaction = TrialReaction();
    final motions = <TrialMotion>[
      ...TrialMotion.headPokeReactions,
      ...TrialMotion.bodyPokeReactions,
      ...TrialMotion.idleAliveReactions,
      TrialMotion.atmosphericSurprise,
      TrialMotion.confidentCheer,
      TrialMotion.streakFiveCheer,
      ...MotionDeck.variants.values.expand((list) => list),
    ];
    for (final motion in motions) {
      reaction.trigger('correct', 0, motion);
      for (final sample in [0.095, 0.16, 0.30, 0.62, motion.duration * 0.5]) {
        if (sample >= motion.duration) continue;
        final pose = reaction.pose(sample, centeredTrial: true);
        if (pose == null) continue;
        final weights = <String, double>{'Blink': 1.0, 'SmileEyes': 0.85};
        reaction.apply(
          weights,
          sample,
          pose: pose,
          speaking: false,
          centeredTrial: true,
        );
        final blinkSum = weights.entries
            .where((e) => e.key == 'Blink' || e.key.startsWith('EmotionBlink_'))
            .fold<double>(0.0, (sum, e) => sum + e.value);
        expect(
          blinkSum,
          closeTo(1.0, 1e-9),
          reason: 'Total blink closure exceeded 1.0 on ${motion.id} at $sample',
        );
        expect(weights['Blink']!, inInclusiveRange(0.0, 1.0));
        expect(weights['SmileEyes']!, lessThanOrEqualTo(0.55));
      }
    }
  });

  test('TrialReaction partitions Blink on simple reaction kinds', () {
    final reaction = TrialReaction();
    for (final kind in ['listening', 'correct', 'early', 'retry', 'recovered']) {
      reaction.trigger(kind, 10);
      final weights = <String, double>{'Blink': 0.92, 'SmileEyes': 0.80};
      reaction.apply(weights, 10.25, centeredTrial: true);
      final blinkSum = weights.entries
          .where((e) => e.key == 'Blink' || e.key.startsWith('EmotionBlink_'))
          .fold<double>(0.0, (sum, e) => sum + e.value);
      expect(blinkSum, closeTo(0.92, 1e-9));
      expect(weights['Blink']!, lessThan(0.92));
      expect(weights['SmileEyes']!, lessThan(0.80));
    }
  });
}
