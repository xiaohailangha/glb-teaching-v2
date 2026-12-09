import 'package:flutter_test/flutter_test.dart';

import '../lib/features/lesson/application/step_board_state.dart';

void main() {
  test(
    'audio position drives exact boundaries, seeking and single-line captions',
    () {
      final board = StepBoardState();
      final clip = <String, dynamic>{
        'captionTimeline': [
          [0, 'Say again?'],
        ],
        'focusTimeline': [
          [.2, 'Say', 0],
          [.6, 'again', 0],
          [1.2, '', null],
        ],
      };
      board.updateAudio(clip, .5);
      expect(board.caption.value, 'Say again?');
      expect(board.focus.value, ('Say', 0));
      board.updateAudio(clip, .6);
      expect(board.focus.value, ('again', 0));
      board.updateAudio(clip, 1.2);
      expect(board.focus.value, ('', null));
      board.updateAudio(clip, .1);
      expect(board.focus.value, ('', null));
      board.updateAudio(clip, .2);
      expect(board.focus.value, ('Say', 0));
      board.clearAudio();
      expect(board.caption.value, '');
      board.dispose();
    },
  );
  test('stage trace avoids scanning every future mark on every audio tick', () {
    final board = StepBoardState(),
        rows = [
          for (var i = 0; i < 100; i++) [i / 10, 'word', i],
        ];
    final clip = <String, dynamic>{
      'captionTimeline': [
        [0, 'A complete sentence.'],
      ],
      'focusTimeline': rows,
    };
    for (var frame = 0; frame < 600; frame++)
      board.updateAudio(clip, frame / 60);
    final previousComparisons = 600 * (rows.length + 1);
    expect(board.timelineComparisons, lessThan(previousComparisons ~/ 20));
    expect(board.caption.value, 'A complete sentence.');
    board.dispose();
  });
}
