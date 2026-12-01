import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';
import 'package:snow_speaks/features/lesson/domain/guided_dialogue_choices.dart';

Map<String, Object> _rule(String pattern) => {
  'kind': 'meaning',
  'inputFormat': 'code-tokens',
  'require': [
    {
      'patterns': [pattern],
      'hint': '请确认刚读回的时刻。',
    },
  ],
};

Map<String, Object> _reply(String name, String pattern) => {
  'choiceId': name,
  'patterns': [pattern],
  'successClip': 'readback-$name',
  'resultBoard': {'en': name},
};

void main() {
  final original = _reply('original', r'^return it at 1 2 4 5$');
  final spare = _reply('spare', r'^use the spare until 1 3 0$');
  final proposal = {
    'mode': 'open',
    'choiceKey': 'plan',
    'responseRule': _rule(r'.+'),
    'successBranches': [original, spare],
  };
  final confirmation = {
    'mode': 'open',
    'followUp': {
      'choiceKey': 'plan',
      'paths': {
        'original': {
          'responseRule': _rule(r'^your pen at 1 2 4 5$'),
          'successClip': 'confirmed-original',
          'resultBoard': {'en': 'Original pen'},
        },
        'spare': {
          'responseRule': _rule(r'^the spare at 1 3 0$'),
          'successClip': 'confirmed-spare',
          'resultBoard': {'en': 'Spare pen'},
        },
      },
    },
  };

  test('chooses the played arrangement and its matching confirmation', () {
    final choices = GuidedDialogueChoices();
    expect(choices.practice(1, confirmation), isNull);
    final readback = choices.chosenReply(proposal, 'Return it at 12:45.');
    expect(readback, same(original));
    expect(choices.practice(1, confirmation), isNull);

    choices.remember(1, 10, proposal, readback!);
    expect(choices.priorReply(1, confirmation), same(original));
    final next = choices.practice(1, confirmation)!;
    expect(next['successClip'], 'confirmed-original');
    final condition = SpokenAnswerRule.fromPractice(next);
    expect(condition.classify('', 'Your pen at 12:45.'), GuidedAnswer.matches);
    expect(condition.classify('', 'The spare at 1:30.'), GuidedAnswer.offTopic);

    choices.remember(1, 10, proposal, spare);
    expect(choices.priorReply(1, confirmation), same(spare));
    final second = choices.practice(1, confirmation)!;
    expect(second['successClip'], 'confirmed-spare');
    final otherCondition = SpokenAnswerRule.fromPractice(second);
    expect(
      otherCondition.classify('', 'The spare at 1:30.'),
      GuidedAnswer.matches,
    );
    expect(
      otherCondition.classify('', 'Your pen at 12:45.'),
      GuidedAnswer.offTopic,
    );
  });

  test('the state is lesson-local and rewinding permits a new choice', () {
    final choices = GuidedDialogueChoices();
    choices.remember(1, 10, proposal, original);
    expect(choices.practice(2, confirmation), isNull);
    expect(choices.rewind(2, 0), isEmpty);
    expect(choices.rewind(1, 11), isEmpty);
    expect(choices.rewind(1, 10), {'plan'});
    expect(choices.practice(1, confirmation), isNull);
    choices.remember(1, 10, proposal, spare);
    choices.clear();
    expect(choices.practice(1, confirmation), isNull);
  });

  test('does not infer a choice from a missing or ambiguous reaction', () {
    final choices = GuidedDialogueChoices();
    expect(choices.chosenReply(proposal, 'Return it at 12:451.'), isNull);
    expect(choices.chosenReply(proposal, ''), isNull);
    final overlap = {
      ...proposal,
      'successBranches': [original, original],
    };
    expect(choices.chosenReply(overlap, 'Return it at 12:45.'), isNull);
    choices.remember(1, 10, proposal, {'choiceId': 'unmatched'});
    expect(choices.practice(1, confirmation), isNull);
    expect(choices.practice(1, proposal), same(proposal));
  });
}
