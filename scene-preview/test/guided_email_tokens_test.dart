import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';

void main() {
  final rule = SpokenAnswerRule.fromPractice({
    'mode': 'open',
    'responseRule': {
      'kind': 'meaning',
      'inputFormat': 'email-tokens',
      'require': [
        {
          'patterns': [r"^(?:(?:it is|my email is) )?j o dot l i at example dot com$"],
          'hint': '请把本轮的地址完整读回。',
        },
      ],
    },
  });
  test('preserves both literal address dots and the at separator', () {
    for (final heard in [
      'J. O. Dot. L. I. At example dot com.',
      'JO.LI@EXAMPLE.COM',
      'jo.li @ example.com.',
      'My email is jo.li@example.com.',
      'It is jo.li@example.com',
    ]) {
      expect(rule.classify('', heard), GuidedAnswer.matches, reason: heard);
    }
  });

  test('does not absorb incorrect letters, separators or extra addresses', () {
    for (final heard in [
      'joo.li@example.com',
      'jo.ly@example.com',
      'joli@example.com',
      'jo.li@examplecom',
      'jo.li@@example.com',
      'jo.li@example.com..',
      'jo.li#example.com',
      'jo.li@example.com or jo.ly@example.com',
      'J O O dot L I at example dot com.',
    ]) {
      expect(rule.classify('', heard), GuidedAnswer.offTopic, reason: heard);
    }
    expect(rule.classify('', ''), GuidedAnswer.unclear);
  });
}
