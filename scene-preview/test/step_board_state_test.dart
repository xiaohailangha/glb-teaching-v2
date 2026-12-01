import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/step_board_state.dart';

void main() {
  late StepBoardState state;

  // Timeline times are local to one compressed audio clip. Empty focus events
  // deliberately terminate a word underline before the clip itself ends.
  final first = <String, dynamic>{
    'board': {'en': 'A pen, please.', 'zh': '请给我一支笔。'},
    'captionTimeline': [
      [0.0, 'A pen, please.'],
    ],
    'focusTimeline': [
      [0.12, 'pen', 0],
      [0.47, '', null],
      [0.62, 'please', 0],
      [0.96, '', null],
    ],
  };

  setUp(() => state = StepBoardState());
  tearDown(() => state.dispose());

  test(
    'local caption and focus enter and leave exactly at audio boundaries',
    () {
      state.show(first);
      expect(state.caption.value, '');
      expect(state.focus.value, ('', null));

      state.updateAudio(first, 0);
      expect(state.caption.value, 'A pen, please.');
      expect(state.focus.value, ('', null));
      state.updateAudio(first, 0.119999);
      expect(state.focus.value, ('', null));
      state.updateAudio(first, 0.12);
      expect(state.focus.value, ('pen', 0));
      state.updateAudio(first, 0.469999);
      expect(state.focus.value, ('pen', 0));
      state.updateAudio(first, 0.47);
      expect(state.focus.value, ('', null));
      state.updateAudio(first, 0.62);
      expect(state.focus.value, ('please', 0));
      state.updateAudio(first, 0.96);
      expect(state.focus.value, ('', null));
    },
  );

  test('backward seek recomputes caption and repeated-word occurrence', () {
    final repeated = <String, dynamic>{
      'board': {'en': 'Say it, say it.'},
      'captionTimeline': [
        [0.1, 'Say it,'],
        [0.8, 'say it.'],
      ],
      'focusTimeline': [
        [0.1, 'say', 0],
        [0.5, '', null],
        [0.8, 'say', 1],
        [1.2, '', null],
      ],
    };
    state.show(repeated);
    state.updateAudio(repeated, 0.8);
    expect(state.caption.value, 'say it.');
    expect(state.focus.value, ('say', 1));
    state.updateAudio(repeated, 0.3);
    expect(state.caption.value, 'Say it,');
    expect(state.focus.value, ('say', 0));
    state.updateAudio(repeated, 0);
    expect(state.caption.value, '');
    expect(state.focus.value, ('', null));
  });

  test(
    'changing to an unvoiced practice step clears the previous local track',
    () {
      state.show(first);
      state.updateAudio(first, 0.2);
      final practice = <String, dynamic>{
        'board': {'en': 'pen', 'zh': '笔'},
        'practice': {'mode': 'repeat', 'target': 'pen'},
      };
      state.show(practice);
      expect(state.board.value, {'en': 'pen', 'zh': '笔'});
      expect(state.caption.value, '');
      expect(state.focus.value, ('', null));
      state.updateAudio(practice, 10);
      expect(state.caption.value, '');
      expect(state.focus.value, ('', null));
    },
  );

  test(
    'audio ticks only notify changed local values and never rebuild board',
    () {
      state.show(first);
      var boardChanges = 0, captions = 0, focuses = 0;
      state.board.addListener(() => boardChanges++);
      state.caption.addListener(() => captions++);
      state.focus.addListener(() => focuses++);
      for (final position in [0.0, 0.01, 0.12, 0.2, 0.3, 0.47, 0.48]) {
        state.updateAudio(first, position);
      }
      expect(boardChanges, 0);
      expect(captions, 1);
      expect(focuses, 2);
      expect(state.board.value, first['board']);

      state.clearAudio();
      expect(captions, 2);
      expect(focuses, 2);
      expect(state.board.value, first['board']);
      state.clearAudio();
      expect(captions, 2);
      expect(focuses, 2);
    },
  );
}
