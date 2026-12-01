import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/pronunciation_feedback.dart';

Map result(List<Map> words, {double completion = 1, double accuracy = 90}) => {
  'Words': words,
  'PronCompletion': completion,
  'PronAccuracy': accuracy,
};
Map word(String text, {double score = 90, int tag = 0}) => {
  'Word': text,
  'PronAccuracy': score,
  'MatchTag': tag,
};
void main() {
  test('a weak release of final t before another stop can pass in context', () {
    final that = {
      ...word('that', score: 54),
      'MemEndTime': 600,
      'PhoneInfos': [
        {'Phone': 'dh', 'PronAccuracy': 93},
        {'Phone': 'ae', 'PronAccuracy': 92},
        {'Phone': 't', 'PronAccuracy': 20},
      ],
    };
    final ben = {
      ...word('ben'),
      'MemBeginTime': 616,
      'PhoneInfos': [
        {'Phone': 'b', 'PronAccuracy': 92},
      ],
    };
    PronunciationFeedback report(Map middle, Map last) => PronunciationFeedback(
      'Was that Ben?',
      result([word('was'), middle, last]),
      transcriptWords: [true, true, true],
    );
    expect(report(that, ben).passed, isTrue);
    expect(report(that, {...ben, 'MemBeginTime': 1100}).passed, isFalse);
    expect(
      report({
        ...that,
        'PhoneInfos': [
          {'Phone': 'dh', 'PronAccuracy': 93},
          {'Phone': 'ae', 'PronAccuracy': 31},
          {'Phone': 't', 'PronAccuracy': 20},
        ],
      }, ben).confirmedFocus?.word,
      'that',
    );
  });
  test('weak function words pass in context but missing articles never do', () {
    for (final tag in [0, 2, 3, 4]) {
      final report = PronunciationFeedback(
        'an apple',
        result([word('an', score: 55, tag: tag), word('apple')]),
      );
      expect(report.passed, tag == 0);
    }
    expect(
      PronunciationFeedback('an', result([word('an', score: 55)])).passed,
      isFalse,
    );
    expect(
      PronunciationFeedback(
        'an apple',
        result([word('an'), word('apple', score: 55)]),
      ).passed,
      isFalse,
    );
  });
  test('a full sentence passes only with complete matching words', () {
    final rows = [word('I'), word('want'), word('an'), word('apple')];
    expect(
      PronunciationFeedback('I want an apple.', result(rows)).passed,
      isTrue,
    );
    expect(
      PronunciationFeedback(
        'I want an apple.',
        result(rows, completion: .75),
      ).passed,
      isFalse,
    );
    expect(
      PronunciationFeedback(
        'I want an apple.',
        result(rows, accuracy: 60),
      ).passed,
      isFalse,
    );
  });
  test(
    'missing, substituted, and poor words are identified in their sentence',
    () {
      var report = PronunciationFeedback(
        'I want an apple.',
        result([
          word('I'),
          word('want', score: 32),
          word('an', tag: 2),
          word('apple'),
        ]),
      );
      expect(report.passed, isFalse);
      expect(report.words.map((w) => w.status), [
        'good',
        'practice',
        'missing',
        'good',
      ]);
      expect(report.message, contains('want'));
      expect(report.message, contains('结尾'));
      report = PronunciationFeedback(
        'I want an apple.',
        result([word('I'), word('want'), word('an'), word('apple', tag: 3)]),
      );
      expect(report.focus?.word, 'apple');
      expect(report.focus?.status, 'wrong');
    },
  );
  test('empty, extra speech, and negative scores never pass', () {
    expect(PronunciationFeedback('apple', {}).reliable, isFalse);
    expect(
      PronunciationFeedback('apple', result([word('apple', score: -1)])).passed,
      isFalse,
    );
    expect(
      PronunciationFeedback(
        'apple',
        result([word('apple'), word('*', tag: 1)]),
      ).passed,
      isFalse,
    );
  });
  test('word success cannot be mistaken for sentence success', () {
    final one = result([word('apple')]);
    expect(PronunciationFeedback('apple', one).passed, isTrue);
    expect(PronunciationFeedback('I want an apple.', one).passed, isFalse);
  });
  test(
    'guided feedback confirms the acoustic evidence before marking a word',
    () {
      const text = 'My name is Lily.';
      final rows = [
        word('My'),
        word('name', score: 57),
        word('is'),
        word('Lily'),
      ];
      PronunciationFeedback guided(List<bool?> heard) =>
          PronunciationFeedback(text, result(rows), transcriptWords: heard);
      expect(guided([true, true, true, true]).passed, isTrue);

      rows[1] = word('name', tag: 2);
      expect(guided([true, true, true, true]).confirmedFocus, isNull);
      expect(
        guided([true, false, true, true]).confirmedFocus?.status,
        'missing',
      );
      expect(guided([true, true, true, true]).passed, isFalse);

      rows[3] = {...word('Billie', score: 20, tag: 3), 'ReferenceWord': 'Lily'};
      expect(guided([true, true, true, true]).confirmedFocus, isNull);
      final substitution = guided([true, true, true, false]);
      expect(substitution.words.map((w) => w.status), [
        'good',
        'uncertain',
        'good',
        'wrong',
      ]);
      expect(substitution.confirmedFocus?.word, 'lily');

      rows[1] = {
        ...word('name', score: 42),
        'PhoneInfos': [
          {'Phone': 'ey', 'PronAccuracy': 26},
        ],
      };
      expect(guided([true, true, true, true]).confirmedFocus?.phone, 'ey');
    },
  );
}
