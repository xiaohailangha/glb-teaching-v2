import 'package:flutter/foundation.dart';

class StepBoardState {
  final board = ValueNotifier<Map<String, dynamic>>(const {});
  final caption = ValueNotifier<String>('');
  final focus = ValueNotifier<(String, int?)>(('', null));
  Map<String, dynamic>? _clip;
  List<List> _captions = const [], _marks = const [];
  int _captionIndex = -1, _focusIndex = -1;
  double _lastSeconds = -1;
  int timelineComparisons = 0;

  void show(Map<String, dynamic> step) {
    board.value = Map<String, dynamic>.from(step['board'] as Map? ?? {});
    caption.value = '';
    focus.value = ('', null);
    _resetTimeline();
  }

  void updateAudio(Map<String, dynamic> step, double seconds) {
    if (!identical(_clip, step)) {
      _resetTimeline();
      _clip = step;
      _captions = (step['captionTimeline'] as List? ?? []).cast<List>();
      _marks = (step['focusTimeline'] as List? ?? []).cast<List>();
    }
    _captionIndex = _position(_captions, _captionIndex, seconds);
    _focusIndex = _position(_marks, _focusIndex, seconds);
    _lastSeconds = seconds;
    final captionEntry = _captionIndex < 0 ? null : _captions[_captionIndex];
    caption.value = captionEntry?[1] as String? ?? '';
    final focusEntry = _focusIndex < 0 ? null : _marks[_focusIndex];
    focus.value = focusEntry == null
        ? ('', null)
        : (focusEntry[1] as String, focusEntry[2] as int?);
  }

  int _position(List<List> rows, int cursor, double seconds) {
    if (seconds < _lastSeconds) {
      var low = 0, high = rows.length;
      while (low < high) {
        final middle = (low + high) ~/ 2;
        timelineComparisons++;
        if ((rows[middle][0] as num) <= seconds) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      return low - 1;
    }
    while (cursor + 1 < rows.length) {
      timelineComparisons++;
      if ((rows[cursor + 1][0] as num) > seconds) break;
      cursor++;
    }
    return cursor;
  }

  void _resetTimeline() {
    _clip = null;
    _captions = _marks = const [];
    _captionIndex = _focusIndex = -1;
    _lastSeconds = -1;
  }

  void clearAudio() {
    _resetTimeline();
    caption.value = '';
    focus.value = ('', null);
  }

  void dispose() {
    board.dispose();
    caption.dispose();
    focus.dispose();
  }
}
