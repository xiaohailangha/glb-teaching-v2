import 'dart:math' as math;

/// Additive classroom expression. It never replaces articulation or the model's
/// authored animation mode, and never writes a mouth/jaw/viseme weight.
class TrialReaction {
  String kind = 'neutral';
  double started = 0;
  static const kinds = {
    'neutral',
    'listening',
    'correct',
    'early',
    'retry',
    'recovered',
  };
  void trigger(String next, double now) {
    if (!kinds.contains(next)) return;
    kind = next;
    started = now;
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

  void apply(Map<String, double> weights, double now) {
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
    final key = 'Emotion_$emotion';
    weights[key] = math.max(weights[key] ?? 0, value * intensity);
  }
}
