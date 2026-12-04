import 'dart:math' as math;

import 'trial_motion.dart';

/// Additive classroom expression. It never replaces articulation or the model's
/// authored animation mode, and never writes a mouth/jaw/viseme weight.
class TrialReaction {
  String kind = 'neutral';
  double started = 0;
  TrialMotion? motion;
  static const kinds = {
    'neutral',
    'listening',
    'correct',
    'early',
    'retry',
    'recovered',
  };
  void trigger(String next, double now, [TrialMotion? choreography]) {
    if (!kinds.contains(next) && choreography == null) return;
    motion = choreography;
    kind = next;
    started = now;
  }

  TrialPose? pose(double now) {
    final current = motion;
    final age = now - started;
    return current == null || age < 0 || age >= current.duration
        ? null
        : current.at(age);
  }

  double strength(double now) {
    final age = now - started;
    if (kind == 'neutral' || age < 0 || age >= 1.65) return 0;
    final attack = (age / .09).clamp(0.0, 1.0);
    final release = ((1.65 - age) / .65).clamp(0.0, 1.0);
    return attack * release;
  }

  double nod(double now) {
    final age = now - started;
    if (age < 0 || age >= .68) return 0;
    return .021 * math.sin(math.pi * age / .68) * strength(now);
  }

  void apply(
    Map<String, double> weights,
    double now, {
    TrialPose? pose,
    bool speaking = false,
  }) {
    if (motion case final choreography?) {
      if (pose == null) return;
      final value = pose.expression;
      // Storm's emotion morphs include the lips and jaw. During a spoken clip
      // only use its baked eye and brow morphs, even between viseme cues.
      final emotion =
          choreography.emotion == 'surprised' &&
              now - started > choreography.duration * .42
          ? 'happy'
          : choreography.emotion;
      if (speaking) {
        final eye = switch (emotion) {
          'happy' || 'proud' || 'relieved' || 'shy' => 'SmileEyes',
          'curious' || 'confused' => 'Curious',
          _ => 'Attentive',
        };
        weights[eye] = math.max(weights[eye] ?? 0, value);
        final brow = pose.headRoll < 0 ? 'BrowLeft' : 'BrowRight';
        weights[brow] = math.max(weights[brow] ?? 0, value * .65);
      } else {
        final key = 'Emotion_$emotion';
        weights[key] = math.max(weights[key] ?? 0, value);
        weights['EmotionBlink_$emotion'] =
            (weights['Blink'] ?? 0) * weights[key]!;
      }
      return;
    }
    final value = strength(now);
    if (value == 0) return;
    if (speaking) return;
    final emotion = switch (kind) {
      'listening' || 'retry' => 'curious',
      'early' || 'recovered' => 'proud',
      _ => 'happy',
    };
    final intensity = kind == 'retry'
        ? .16
        : kind == 'listening'
        ? .27
        : .34;
    final key = 'Emotion_$emotion';
    weights[key] = math.max(weights[key] ?? 0, value * intensity);
  }
}
