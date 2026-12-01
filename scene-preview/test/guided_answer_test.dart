import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';
import 'package:snow_speaks/features/lesson/domain/pronunciation_feedback.dart';

void main() {
  test('confirmed short words tolerate modest score variation', () {
    PronunciationFeedback score(
      String word,
      String heard, {
      double overall = 67,
      double wordScore = 59,
      double completion = 1,
      double weakestPhone = 53,
      int phoneTag = 0,
      int wordTag = 0,
      bool extra = false,
      bool allowShortWordTolerance = true,
    }) => PronunciationFeedback(
      word,
      {
        'PronAccuracy': overall,
        'PronCompletion': completion,
        'Words': [
          {
            'Word': word,
            'MatchTag': wordTag,
            'PronAccuracy': wordScore,
            'PhoneInfos': [
              {
                'Phone': 'iy',
                'PronAccuracy': weakestPhone,
                'MatchTag': phoneTag,
              },
              {'Phone': 't', 'PronAccuracy': 92},
            ],
          },
          if (extra) {'Word': 'um', 'MatchTag': 1},
        ],
      },
      transcriptWords: guidedWordAgreement(word, heard),
      allowShortWordTolerance: allowShortWordTolerance,
    );
    bool passes(
      String word,
      String heard,
      PronunciationFeedback report, {
      bool allowAcousticOnly = false,
    }) => guidedReadingPasses(
      guidedAnswer(word, heard),
      guidedWordAgreement(word, heard),
      report,
      allowAcousticOnly: allowAcousticOnly,
    );

    for (final heard in ['Tea.', 'T.', 'Tee.']) {
      expect(passes('tea', heard, score('tea', heard)), isTrue, reason: heard);
    }
    expect(passes('coffee', 'Coffee.', score('coffee', 'Coffee.')), isTrue);
    expect(
      passes(
        'coffee',
        'Coffee.',
        score('coffee', 'Coffee.', allowShortWordTolerance: false),
      ),
      isFalse,
    );
    expect(passes('tea', 'coffee', score('tea', 'coffee')), isFalse);
    expect(passes('tea', 'tea', score('tea', 'tea', completion: .7)), isFalse);
    expect(
      passes('tea', 'tea', score('tea', 'tea', weakestPhone: 26)),
      isFalse,
    );
    expect(passes('tea', 'tea', score('tea', 'tea', phoneTag: 2)), isFalse);
    expect(passes('tea', 'tea', score('tea', 'tea', wordTag: 3)), isFalse);
    expect(passes('tea', 'tea', score('tea', 'tea', extra: true)), isFalse);
    expect(passes('tea', 'tea', score('tea', 'tea', overall: 45)), isFalse);
    expect(passes('tea', 'tea', score('tea', 'tea', wordScore: 42)), isFalse);

    final strongTea = score(
      'tea',
      '',
      overall: 91,
      wordScore: 94,
      weakestPhone: 93,
    );
    expect(passes('tea', '', strongTea), isFalse);
    expect(passes('tea', '', strongTea, allowAcousticOnly: true), isTrue);
    expect(passes('tea', '茶', strongTea), isFalse);
    expect(
      passes('tea', 'coffee', strongTea, allowAcousticOnly: true),
      isFalse,
    );
    expect(
      passes('tea', '', score('tea', ''), allowAcousticOnly: true),
      isFalse,
    );
    expect(
      passes(
        'tea',
        '',
        score('tea', '', overall: 89, wordScore: 92, weakestPhone: 55),
        allowAcousticOnly: true,
      ),
      isFalse,
    );
    expect(
      passes(
        'tea',
        '',
        PronunciationFeedback('tea', {}),
        allowAcousticOnly: true,
      ),
      isFalse,
    );
    expect(guidedWordAgreement('tea', ''), [null]);
    expect(
      guidedAnswer('Tea, please.', 'T, please.'),
      isNot(GuidedAnswer.matches),
    );
  });

  test('a clear sentence can pass despite one transcript discrepancy', () {
    final rows = [
      for (final (word, phones) in [
        ('was', ['w', 'aa', 'z']),
        ('that', ['dh', 'ae', 't']),
        ('ben', ['b', 'eh', 'n']),
      ])
        {
          'Word': word,
          'MatchTag': 0,
          'PronAccuracy': 94,
          'PhoneInfos': [
            for (final phone in phones) {'Phone': phone, 'PronAccuracy': 93},
          ],
        },
    ];
    bool passes(String target, String heard, List<Map> words) {
      final agreement = guidedWordAgreement(target, heard);
      final report = PronunciationFeedback(target, {
        'PronAccuracy': 91,
        'PronCompletion': 1,
        'Words': words,
      }, transcriptWords: agreement);
      return guidedReadingPasses(
        guidedAnswer(target, heard),
        agreement,
        report,
      );
    }

    const target = 'Was that Ben?';
    expect(passes(target, 'Was that bad?', rows), isTrue);
    expect(passes(target, 'Was that?', rows), isTrue);
    expect(passes(target, 'Was it good?', rows), isFalse);
    expect(passes(target, '我今天没吃饭', rows), isFalse);
    expect(passes('Ben', 'Bev', [rows.last]), isFalse);
    expect(
      passes(target, 'Was that Bev?', [
        ...rows.take(2),
        {
          ...rows.last,
          'PhoneInfos': [
            {'Phone': 'n', 'PronAccuracy': 6},
          ],
        },
      ]),
      isFalse,
    );
    expect(
      passes(target, 'Was that bad?', [
        ...rows.take(2),
        {...rows.last, 'PhoneInfos': []},
      ]),
      isFalse,
    );
  });
  test('a wrong word in a related answer can be assessed separately', () {
    expect(guidedAnswer('no', 'Now.'), GuidedAnswer.related);
    expect(guidedAnswer('no', 'Know.'), GuidedAnswer.matches);
    expect(
      guidedAnswer('Was that Ben?', 'Was that Bev?'),
      GuidedAnswer.related,
    );
    expect(guidedAnswer('My name is Lily.', '我今天没吃饭。'), GuidedAnswer.unclear);
    expect(guidedAnswer('name', '内姆'), GuidedAnswer.unclear);
    expect(
      guidedAnswer('My name is Lily.', 'I skipped lunch.'),
      GuidedAnswer.offTopic,
    );
    expect(guidedAnswer('name', ''), GuidedAnswer.unclear);
  });

  test('word evidence keeps neighboring words separate from one mistake', () {
    const target = 'My name is Lily.';
    expect(guidedWordAgreement(target, 'My name is Billie.'), [
      true,
      true,
      true,
      false,
    ]);
    expect(guidedWordAgreement(target, 'My name Lily.'), [
      true,
      true,
      false,
      true,
    ]);
    expect(guidedWordAgreement('Yes, yes.', 'Yes.'), [null, null]);
    expect(guidedWordAgreement(target, 'Name is my Lily.'), [
      null,
      null,
      null,
      null,
    ]);
  });

  test('open introduction accepts names and prompts for an omitted name', () {
    final rule = SpokenAnswerRule.fromPractice({
      'mode': 'open',
      'responseRule': {
        'kind': 'name',
        'frames': ["I'm", 'I am', 'my name is'],
      },
    });
    for (final text in ["Hi, I'm Lily.", 'My name is Li Wang.', 'I am 李莉.']) {
      expect(rule.classify('My name is …', text), GuidedAnswer.matches);
    }
    expect(rule.classify('My name is …', 'Hi.'), GuidedAnswer.missingName);
    expect(
      rule.classify('My name is …', "Hello, I'm"),
      GuidedAnswer.missingName,
    );
    expect(rule.classify('My name is …', "I'm hungry."), GuidedAnswer.offTopic);
    expect(rule.classify('My name is …', '我今天没吃饭。'), GuidedAnswer.offTopic);
  });

  test('new lessons can configure fixed variants or whole open choices', () {
    final repeat = SpokenAnswerRule.fromPractice({
      'accepted': ['I am Leo.'],
    });
    expect(repeat.assessmentTarget("I'm Leo.", 'I am Leo.'), 'I am Leo.');
    final choices = SpokenAnswerRule.fromPractice({
      'mode': 'open',
      'accepted': ['Turn left.', 'Go left.'],
    });
    expect(choices.classify('Which way?', 'Go left!'), GuidedAnswer.matches);
    expect(
      choices.classify('Which way?', "Don't turn left."),
      GuidedAnswer.offTopic,
    );
  });
}
