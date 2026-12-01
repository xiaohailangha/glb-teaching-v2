import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';

void main() {
  test('exact spelling recovery is limited to observed ambiguous transcripts', () {
    final rule = SpokenAnswerRule.fromPractice({
      'mode': 'open',
      'responseRule': {
        'kind': 'meaning',
        'inputFormat': 'code-tokens',
        'spellingEvidence': {
          'target': 'L E I G H',
          'hint': '请按次序拼出姓氏。',
          'recoverWhen': ['^leigh\$'],
          'alternatives': [
            {'when': '^the letters are ', 'target': 'The letters are L E I G H'},
          ],
        },
      },
    });
    expect(rule.spellingCheck('LEIGH.')!.recover, isTrue);
    expect(rule.spellingCheck('LEIGAA.')!.recover, isFalse);
    expect(rule.spellingCheck('Leigh 9.')!.recover, isFalse);
    expect(rule.spellingCheck('The letters are L E I G H.')!.target,
        'The letters are L E I G H');
  });

  test('optional spelling check leaves other answers on the existing route', () {
    final rule = SpokenAnswerRule.fromPractice({
      'mode': 'open',
      'responseRule': {
        'kind': 'meaning',
        'inputFormat': 'code-tokens',
        'spellingEvidence': {
          'target': 'Yes B two four',
          'hint': '请逐位核对。',
          'verifyWhen': [],
          'recoverWhen': [r'^yes b too four$'],
        },
      },
    });
    expect(rule.spellingCheck('Yes, B too four.')?.recover, isTrue);
    expect(rule.spellingCheck('Yes, B too four 9.'), isNull);
    expect(rule.spellingCheck('Yes, B too #four.'), isNull);
    expect(rule.spellingCheck('Yes, B two four.'), isNull);
  });

  test('only the selected ambiguity asks for the competing reference', () {
    final rule = SpokenAnswerRule.fromPractice({
      'mode': 'open',
      'responseRule': {
        'kind': 'meaning',
        'inputFormat': 'code-tokens',
        'spellingEvidence': {
          'target': 'L E E',
          'hint': '请逐位核对。',
          'recoverWhen': [r'^the letters are lwe$', r'^lee$'],
          'alternatives': [
            {
              'when': r'^the letters are lwe$',
              'target': 'The letters are L double E',
              'contrast': {'kind': 'doubleE', 'target': 'The letters are L W E'},
            },
          ],
        },
      },
    });
    final check = rule.spellingCheck('The letters are LWE.')!;
    expect(check.recover, isTrue);
    expect(check.target, 'The letters are L double E');
    expect(check.rival?.kind, GuidedSpellingContrastKind.doubleE);
    expect(check.rival?.target, 'The letters are L W E');
    expect(rule.spellingCheck('Lee.')?.rival, isNull);
    expect(rule.spellingCheck('The letters are LWE 8.')?.recover, isFalse);
    expect(rule.spellingCheck('The letters are LWE 8.')?.rival, isNull);
  });
}
