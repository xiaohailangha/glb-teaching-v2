import 'dart:math' as math;

import 'teaching_math.dart' show articulation;
import 'trial_motion.dart';

// Smile eyes, curiosity, attention and independent left/right brows.
const _upperFace = <String, (double, double, double, double, double)>{
  'happy': (.85, 0, .45, .50, .50),
  'sad': (0, .45, .53, .74, .62),
  'frustrated': (0, .61, .80, .76, .48),
  'afraid': (0, .53, .83, .79, .81),
  'angry': (0, .45, .84, .50, .76),
  'surprised': (0, .57, .82, .85, .85),
  'curious': (0, .85, .63, .79, .49),
  'confused': (0, .78, .51, .48, .83),
  'shy': (.58, .58, .45, .48, .65),
  'proud': (.77, .45, .62, .52, .72),
  'disgusted': (0, .60, .68, .74, .46),
  'relieved': (.68, 0, .49, .48, .48),
};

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
      // The brow and eye shapes are independent of articulation. The full
      // emotion can include lips or jaw, so it yields on pronounced phonemes.
      final emotion =
          choreography.emotion == 'surprised' &&
              now - started > choreography.duration * .42
          ? 'happy'
          : choreography.emotion;
      final (smile, curious, attentive, left, right) = _upperFace[emotion]!;
      final envelope = (value / choreography.intensity).clamp(0.0, 1.0);
      void upper(String name, double emphasis) {
        weights[name] = math.max(weights[name] ?? 0, emphasis * envelope);
      }

      if (kind == 'poke' &&
          identical(choreography, TrialMotion.pokeReactions.first)) {
        final wink = ((now - started - .27).abs() / .11).clamp(0.0, 1.0);
        weights['Blink'] = math.max(weights['Blink'] ?? 0, 1 - wink);
        upper('SmileEyes', .65);
      }
      upper('SmileEyes', smile);
      upper('Curious', curious);
      upper('Attentive', attentive);
      upper('BrowLeft', left);
      upper('BrowRight', right);
      _blend(weights, emotion, value, speaking);
      return;
    }
    final value = strength(now);
    if (value == 0) return;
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
    _blend(weights, emotion, value * intensity, speaking);
  }

  void _blend(
    Map<String, double> weights,
    String emotion,
    double value,
    bool speaking,
  ) {
    final ducked = value * (1 - .85 * (speaking ? articulation(weights) : 0));
    final key = 'Emotion_$emotion';
    weights[key] = math.max(weights[key] ?? 0, ducked);
    final blink = 'EmotionBlink_$emotion';
    weights[blink] = math.max(
      weights[blink] ?? 0,
      (weights['Blink'] ?? 0) * ducked,
    );
  }
}
