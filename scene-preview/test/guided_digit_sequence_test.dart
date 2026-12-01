import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';

void main() {
  final sequence = SpokenAnswerRule.fromPractice({
    'mode': 'open',
    'responseRule': {
      'kind': 'meaning',
      'inputFormat': 'digit-sequence',
      'targetDigits': '3022140',
      'invalidInputHint': '请只读这一串号码。',
      'digitMismatchHint': '请核对位数和顺序。',
      'require': [
        {
          'patterns': [r'^(?!302214$)\d+$'],
          'hint': '最后还有一位。',
        },
      ],
    },
  });

  test('digit answers preserve zeroes and expand each double once', () {
    for (final heard in [
      "It's three zero, double two. One four oh.",
      'Three, zero, two, two. One four o.',
      '3022140',
      '30 22-140',
      '(30) 22 140',
      '3 zero double 2 1 four 0',
    ]) {
      expect(sequence.classify('Phone number', heard), GuidedAnswer.matches);
      expect(sequence.meaningCorrection(heard), isNull);
    }
  });

  test('incomplete or conflicting sequence cannot pass exact target', () {
    expect(sequence.meaningCorrection('302214'), '最后还有一位。');
    for (final heard in ['302140', '03022140', '3022410', '302214']) {
      expect(sequence.classify('Phone number', heard), GuidedAnswer.offTopic);
    }
    for (final heard in [
      'double double two',
      'three zero double',
      '3022140 or 3022141',
      'not 3022140',
    ]) {
      expect(sequence.classify('Phone number', heard), GuidedAnswer.offTopic);
      expect(sequence.meaningCorrection(heard), '请只读这一串号码。');
    }
    expect(sequence.classify('Phone number', ''), GuidedAnswer.unclear);
  });

  test('ordinary meaning configuration keeps ordinary text normalization', () {
    final ordinary = SpokenAnswerRule.fromPractice({
      'mode': 'open',
      'responseRule': {
        'kind': 'meaning',
        'require': [
          {
            'patterns': [r'\bwater\b'],
            'hint': '说出饮品。',
          },
        ],
      },
    });
    expect(ordinary.classify('Drinks', 'Water, please.'), GuidedAnswer.matches);
    expect(ordinary.classify('Drinks', '3022140'), GuidedAnswer.unclear);
  });
}
