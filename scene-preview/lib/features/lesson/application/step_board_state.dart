import 'package:flutter/foundation.dart';

class StepBoardState {
  final board = ValueNotifier<Map<String, dynamic>>(const {});
  final caption = ValueNotifier<String>('');
  final focus = ValueNotifier<(String, int?)>(('', null));

  void show(Map<String, dynamic> step) {
    board.value = Map<String, dynamic>.from(step['board'] as Map? ?? {});
    caption.value = '';
    focus.value = ('', null);
  }

  void updateAudio(Map<String, dynamic> step, double seconds) {
    final captions = (step['captionTimeline'] as List? ?? []).cast<List>();
    final marks = (step['focusTimeline'] as List? ?? []).cast<List>();
    final captionEntry = captions
        .where((entry) => (entry[0] as num) <= seconds)
        .lastOrNull;
    caption.value = captionEntry?[1] as String? ?? '';
    final focusEntry = marks
        .where((entry) => (entry[0] as num) <= seconds)
        .lastOrNull;
    focus.value = focusEntry == null
        ? ('', null)
        : (focusEntry[1] as String, focusEntry[2] as int?);
  }

  void clearAudio() {
    caption.value = '';
    focus.value = ('', null);
  }

  void dispose() {
    board.dispose();
    caption.dispose();
    focus.dispose();
  }
}
