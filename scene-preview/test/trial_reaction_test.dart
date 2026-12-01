import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/trial_reaction.dart';

void main() {
  test('listening and encouragement preserve every mouth and viseme value', () {
    final reaction = TrialReaction();
    for (final kind in [
      'listening',
      'correct',
      'early',
      'retry',
      'recovered',
    ]) {
      final weights = {'JawOpen': .73, 'Mouth_A': .42, 'MouthClose': .16};
      reaction.trigger(kind, 10);
      reaction.apply(weights, 10.2);
      expect(weights['JawOpen'], .73);
      expect(weights['Mouth_A'], .42);
      expect(weights['MouthClose'], .16);
      expect(
        weights.keys.where((key) => key.startsWith('Emotion_')),
        isNotEmpty,
      );
      expect(reaction.nod(10.2), greaterThan(0));
      expect(reaction.nod(10.2), lessThan(.022));
      expect(reaction.strength(12), 0);
    }
  });
  test('neutral and invalid events cannot leave a stuck expression', () {
    final reaction = TrialReaction()..trigger('correct', 0);
    reaction.trigger('neutral', .2);
    expect(reaction.strength(.3), 0);
    reaction.trigger('unknown', .3);
    expect(reaction.kind, 'neutral');
  });
}
