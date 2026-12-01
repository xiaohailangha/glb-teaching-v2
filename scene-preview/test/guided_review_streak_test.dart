import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_review_streak.dart';
import 'package:snow_speaks/features/lesson/domain/pronunciation_feedback.dart';

PronunciationFeedback reading(Set<int> wrong) => PronunciationFeedback(
  'Was that Ben?',
  {
    'PronAccuracy': 90,
    'PronCompletion': 1,
    'Words': [
      for (final (i, word) in ['was', 'that', 'ben'].indexed)
        {
          'Word': word,
          'MatchTag': 0,
          'PronAccuracy': wrong.contains(i) ? 38 : 92,
          'PhoneInfos': [
            if (wrong.contains(i)) {'Phone': 'n', 'PronAccuracy': 18},
          ],
        },
    ],
  },
  transcriptWords: [true, true, true],
);

void main() {
  test('four confirmed attempts at the same word identify that word once', () {
    final streak = GuidedReviewStreak();
    for (var i = 0; i < 3; i++) {
      expect(streak.record(reading({2}), matchesBoard: true), isFalse);
    }
    expect(streak.attempts, 3);
    expect(streak.record(reading({2}), matchesBoard: true), isTrue);
    expect(streak.wordPosition, 2);
    expect(streak.record(reading({2}), matchesBoard: true), isFalse);
    expect(streak.attempts, 4);
  });

  test('unconfirmed attempts stop the loop without counting as wrong', () {
    final streak = GuidedReviewStreak();
    expect(streak.record(reading({2}), matchesBoard: true), isFalse);
    expect(streak.record(null, matchesBoard: false), isFalse);
    expect(streak.record(reading({2}), matchesBoard: true), isFalse);
    expect(streak.record(reading({}), matchesBoard: true), isTrue);
    expect(streak.attempts, 4);
    expect(streak.confirmed, 2);
    expect(streak.needsConfirmation, isTrue);
    expect(streak.wordPosition, isNull);
  });

  test(
    'different problem words or multiple problems retain the complete sentence',
    () {
      final streak = GuidedReviewStreak();
      for (final issues in [
        {2},
        {1},
        {2},
      ]) {
        expect(streak.record(reading(issues), matchesBoard: true), isFalse);
      }
      expect(streak.record(reading({2}), matchesBoard: true), isTrue);
      expect(streak.wordPosition, isNull);
    },
  );
}
