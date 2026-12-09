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
  double? _idleRelease, _boardGlance;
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
    if (next == 'idle-alive' &&
        kind != 'idle-alive' &&
        (pose(now) != null || strength(now) > 0))
      return;
    motion = choreography;
    _idleRelease = null;
    if (next == 'neutral') _boardGlance = null;
    kind = next;
    started = now;
  }

  void glanceAtBoard(double now) => _boardGlance = now;

  double boardAttention(double now) {
    final start = _boardGlance;
    if (start == null) return 0;
    final age = now - start;
    final attack = (age / .15).clamp(0.0, 1.0);
    final release = ((1.12 - age) / .63).clamp(0.0, 1.0);
    return attack * release;
  }

  void stopIdle(double now) {
    if (kind == 'idle-alive') _idleRelease ??= now;
  }

  double _idleStrength(double now) {
    final start = _idleRelease;
    if (start == null) return 1;
    return (1 - (now - start) / .24).clamp(0.0, 1.0);
  }

  TrialPose? pose(double now, {bool centeredTrial = false}) {
    final current = motion;
    final age = now - started;
    final release = _idleStrength(now);
    return current == null || age < 0 || age >= current.duration || release == 0
        ? null
        : current.at(age, release: release, centeredTrial: centeredTrial);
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
    bool centeredTrial = false,
  }) {
    if (motion case final choreography?) {
      if (pose == null) return;
      final value = pose.expression;
      // The brow and eye shapes are independent of articulation. The full
      // emotion can include lips or jaw, so it yields on pronounced phonemes.
      final age = now - started;
      final emotion = choreography.emotionAt(age, centeredTrial: centeredTrial);
      final (smile, curious, attentive, left, right) = _upperFace[emotion]!;
      final envelope = (value / choreography.intensity).clamp(0.0, 1.0);
      final boost =
          centeredTrial &&
              const {'happy', 'proud', 'curious', 'surprised'}.contains(emotion)
          ? 1.2
          : 1.0;
      void upper(String name, double emphasis) {
        weights[name] = math.max(
          weights[name] ?? 0,
          (emphasis * envelope * boost).clamp(0.0, 1.0),
        );
      }

      final blink =
          choreography.blinkAt(age, centeredTrial: centeredTrial) *
          _idleStrength(now);
      if (blink > 0) weights['Blink'] = math.max(weights['Blink'] ?? 0, blink);
      upper('SmileEyes', smile);
      upper('Curious', curious);
      upper('Attentive', attentive);
      upper('BrowLeft', left);
      upper('BrowRight', right);
      if (centeredTrial &&
          choreography.isClassroomEmotion &&
          emotion == 'sad') {
        upper('BrowInner', 1);
      }
      final affect =
          centeredTrial &&
              emotion == 'surprised' &&
              choreography.isClassroomEmotion
          ? .91 * envelope
          : value;
      _blend(weights, emotion, affect, speaking, centeredTrial: centeredTrial);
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
        ? (centeredTrial ? .28 : .16)
        : kind == 'listening'
        ? (centeredTrial ? .38 : .27)
        : (centeredTrial ? .50 : .34);
    _blend(
      weights,
      emotion,
      value * intensity,
      speaking,
      centeredTrial: centeredTrial,
    );
  }

  void _blend(
    Map<String, double> weights,
    String emotion,
    double value,
    bool speaking, {
    bool centeredTrial = false,
  }) {
    final ducked = (value * (1 - .85 * (speaking ? articulation(weights) : 0)))
        .clamp(0.0, 1.0);
    final key = 'Emotion_$emotion';
    final emotionStrength = math.max(weights[key] ?? 0, ducked).clamp(0.0, 1.0);
    weights[key] = emotionStrength;

    // Blink and EmotionBlink_<id> are both full-closure eyelid morphs (matching
    // teaching_math.dart:applyEmotionFace). Partition the total blink budget so
    // Blink + EmotionBlink_<id> never exceeds rawBlink <= 1.0; otherwise both
    // stack additively (up to ~1.9x), pushing the upper eyelid down toward the
    // nose and lifting the lower eyelid past the lash line.
    final rawBlink = (weights['Blink'] ?? 0).clamp(0.0, 1.0);
    final blinkKey = 'EmotionBlink_$emotion';
    final emotionBlink = math
        .max(weights[blinkKey] ?? 0, rawBlink * emotionStrength)
        .clamp(0.0, rawBlink);
    weights[blinkKey] = emotionBlink;
    weights['Blink'] = (rawBlink - emotionBlink).clamp(0.0, 1.0);

    // SmileEyes raises the lower eyelid; duck it gently during active blink
    // closure in centeredTrial so the lower lid does not overshoot upward.
    if (centeredTrial && rawBlink > 0) {
      final smileEyes = weights['SmileEyes'];
      if (smileEyes != null && smileEyes > 0) {
        weights['SmileEyes'] = smileEyes * (1 - rawBlink * .50);
      }
    }
  }
}
