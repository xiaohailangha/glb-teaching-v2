import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/guided_answer.dart';

void main() {
  final left = {
    'patterns': [r'\b(?:left|left hand) door$'],
    'successClip': 'answer-left',
    'resultCaptionTimeline': [
      [0.0, 'Yes. The door on the left.'],
    ],
    'resultBoard': {'en': 'Left door', 'zh': '左门'},
  };
  final right = {
    'patterns': [r'\bright door$'],
    'successClip': 'answer-right',
    'resultCaptionTimeline': [
      [0.0, 'No. The one on the left.'],
    ],
    'resultBoard': {'en': 'Left door', 'zh': '左门'},
  };
  final original = {
    'successClip': 'answer-neutral',
    'resultCaptionTimeline': [
      [0.0, 'The one on the left.'],
    ],
    'resultBoard': {'en': 'Left door', 'zh': '左门'},
  };
  final practice = {
    ...original,
    'successBranches': [left, right],
  };

  test('selects an entire reply only for one unambiguous branch', () {
    expect(
      guidedSuccessReply(practice, 'Do you mean the left-hand door?'),
      same(left),
    );
    expect(
      guidedSuccessReply(practice, 'Do you mean the RIGHT door?'),
      same(right),
    );
    expect(guidedSuccessReply(practice, 'Which door?'), same(practice));
  });

  test('keeps the normal reply on overlaps and absent or malformed data', () {
    final overlapping = {
      ...practice,
      'successBranches': [
        left,
        {
          ...right,
          'patterns': [r'\bdoor$'],
        },
      ],
    };
    final malformed = {
      ...practice,
      'successBranches': [
        left,
        {
          ...right,
          'patterns': ['('],
        },
      ],
    };
    expect(
      guidedSuccessReply(overlapping, 'The left door?'),
      same(overlapping),
    );
    expect(guidedSuccessReply(malformed, 'The left door?'), same(malformed));
    expect(guidedSuccessReply(practice, null), same(practice));
    expect(guidedSuccessReply(original, 'Which door?'), same(original));
    expect(guidedSuccessReply(null, 'Which door?'), isNull);
  });
}
