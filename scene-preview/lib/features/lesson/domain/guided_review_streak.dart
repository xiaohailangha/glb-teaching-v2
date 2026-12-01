import 'pronunciation_feedback.dart';

class GuidedReviewStreak {
  static const limit = 4;
  int _attempts = 0;
  int _confirmed = 0;
  int? _wordPosition;

  int get attempts => _attempts;
  int get confirmed => _confirmed;
  bool get needsConfirmation => _confirmed != _attempts;
  int? get wordPosition => needsConfirmation ? null : _wordPosition;

  bool record(PronunciationFeedback? report, {required bool matchesBoard}) {
    if (_attempts >= limit) return false;
    final reliable = report != null && report.reliable && !report.passed;
    final issues = [
      if (reliable)
        for (final (position, word) in report.words.indexed)
          if (const {'wrong', 'missing', 'practice'}.contains(word.status))
            position,
    ];
    if (issues.isNotEmpty) _confirmed++;
    final position =
        reliable &&
            matchesBoard &&
            issues.length == 1 &&
            report.words.every((word) => word.status != 'uncertain')
        ? issues.single
        : null;
    if (_attempts == 0) {
      _wordPosition = position;
    } else if (_wordPosition != position) {
      _wordPosition = null;
    }
    return ++_attempts == limit;
  }
}
