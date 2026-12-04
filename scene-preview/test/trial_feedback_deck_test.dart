import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/trial_feedback_deck.dart';

void main() {
  test('an unheard reserved voice stays available and only actual start consumes it', () {
    final deck = TrialFeedbackDeck({
      'correct': [
        {'id': 'one'},
        {'id': 'two'},
      ],
    }, random: Random(3));
    final canceled = deck.reserve('correct')!;
    final heard = deck.reserve('correct')!;
    expect(heard.clip['id'], canceled.clip['id']);
    expect(heard.commit(), isTrue);
    expect(heard.commit(), isFalse);
    expect(canceled.commit(), isFalse);
    final next = deck.reserve('correct')!;
    expect(next.clip['id'], isNot(heard.clip['id']));
    expect(next.commit(), isTrue);
    expect(deck.next('correct')!['id'], isNot(next.clip['id']));
  });
  for (final category in [
    'correct',
    'wordCorrection',
    'openFirstRetry',
    'openReference',
    'openDemo',
    'deferred',
  ]) {
    test(
      'uses all 50 $category voices per bag without adjacent repeats at refill',
      () {
        final deck = TrialFeedbackDeck({
          category: [
            for (var i = 0; i < 50; i++) {'id': 'voice-$i'},
          ],
        }, random: Random(8));
        final heads = deck.upcoming(category, 2);
        expect(heads.length, 2);
        final values = [
          for (var i = 0; i < 200; i++) deck.next(category)!['id'],
        ];
        expect(values.take(2), heads.map((clip) => clip['id']));
        for (var start = 0; start < values.length; start += 50) {
          expect(values.sublist(start, start + 50).toSet().length, 50);
        }
        for (var i = 1; i < values.length; i++)
          expect(values[i], isNot(values[i - 1]));
      },
    );
  }
  test('open correction selects the authored task hint and missing pools are absent', () {
    final deck = TrialFeedbackDeck({
      'openHints': {
        'thanks': {'id': 'say-thanks'},
      },
    });
    expect(deck.openHint('thanks')?['id'], 'say-thanks');
    expect(deck.openHint('unknown'), isNull);
    expect(deck.next('early'), isNull);
  });
}
