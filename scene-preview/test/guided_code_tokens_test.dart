import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';

SpokenAnswerRule _openMeaning(
  String pattern, {
  String? inputFormat = 'code-tokens',
  List<String> reject = const [],
}) {
  return SpokenAnswerRule.fromPractice({
    'mode': 'open',
    'responseRule': {
      'kind': 'meaning',
      if (inputFormat != null) 'inputFormat': inputFormat,
      'reject': reject,
      'rejectHint': 'Conflicting information',
      'invalidInputHint': 'Invalid code format',
      'require': [
        {
          'patterns': [pattern],
          'hint': 'More information needed',
        },
      ],
    },
  });
}

void main() {
  test('code tokens preserve order in spaced and compact forms', () {
    final rule = _openMeaning(r'^(?:yes )?x (?:zero|0) (?:seven|7)$');

    for (final heard in ['X 0 7', 'X07', 'x 07', 'Yes, X-0-7.', 'X zero 7']) {
      expect(
        rule.classify('X 0 7', heard),
        GuidedAnswer.matches,
        reason: heard,
      );
    }
    for (final heard in ['X70', 'X 7', 'X007', 'X 0 7 9', 'X90 seven']) {
      expect(
        rule.classify('X 0 7', heard),
        GuidedAnswer.offTopic,
        reason: heard,
      );
    }
  });

  test('mixed correction keeps word details, contractions and numbers', () {
    final rule = _openMeaning(
      r"^it's x as in xray the last digit is (?:seven|7) not (?:one|1)$",
      reject: [r'\b9\b'],
    );

    expect(
      rule.classify('X 0 7', 'It’s X as in Xray. The last digit is 7, not 1.'),
      GuidedAnswer.matches,
    );
    expect(
      rule.meaningCorrection("It's X. The last digit is 7, not 1."),
      'More information needed',
    );
    expect(
      rule.meaningCorrection(
        "It's X as in Xray. The last digit is 7, not 1 9.",
      ),
      'Conflicting information',
    );
  });

  test('malformed, grouped or signed input cannot become a valid code', () {
    final rule = _openMeaning(r'^x 0 7$');

    for (final heard in [
      'X -07',
      'X+07',
      'X0.7',
      'X0,7',
      'X0/7',
      'X0--7',
      'X０７',
      "X 0'7",
    ]) {
      expect(
        rule.classify('X 0 7', heard),
        GuidedAnswer.offTopic,
        reason: heard,
      );
      expect(
        rule.meaningCorrection(heard),
        'Invalid code format',
        reason: heard,
      );
    }
    expect(rule.classify('X 0 7', '...'), GuidedAnswer.unclear);
  });

  test('digit-only conflicting content is not classed as silence', () {
    final rule = _openMeaning(r'^(?:yes|x 0 7)$', reject: [r'\b9 9 1\b']);

    expect(rule.classify('X 0 7', '991'), GuidedAnswer.offTopic);
    expect(rule.classify('X 0 7', 'Yes 991'), GuidedAnswer.offTopic);
    expect(rule.classify('X 0 7', 'Yes'), GuidedAnswer.matches);
  });

  test(
    'ordinary meaning and name practice keep their existing input rules',
    () {
      final meaning = _openMeaning(r'^yes$', inputFormat: null);
      final name = SpokenAnswerRule.fromPractice({
        'mode': 'open',
        'responseRule': {'kind': 'name', 'inputFormat': 'code-tokens'},
      });

      expect(meaning.classify('Yes', 'yes 991'), GuidedAnswer.matches);
      expect(meaning.classify('Yes', '991'), GuidedAnswer.unclear);
      expect(name.classify("I'm Ben.", "I'm Ben."), GuidedAnswer.matches);
    },
  );
}
