enum LeoMoment {
  opening,
  progress,
  encouragement,
  closing;

  // Trial contexts are aliases so formal exhaustive switches keep their exact
  // four-value contract. The trial's category key carries the precise context.
  static const early = LeoMoment.progress;
  static const streak = LeoMoment.progress;
  static const recovered = LeoMoment.encouragement;
}

/// Limits personalization across lesson restarts within the same visit.
class LeoClassroomAddress {
  LeoClassroomAddress({Duration Function()? elapsed, this.trialMode = false})
    : _elapsed = elapsed ?? _classroomClock();
  final bool trialMode;
  bool _previousNamed = false;

  /// A real ordinary utterance separates named turns; silence is not a turn.
  void markPlain() => _previousNamed = false;

  static Duration Function() _classroomClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  final Duration Function() _elapsed;
  final _addressed = <String, Set<LeoMoment>>{};
  Duration? _lastAddress;
  bool _welcomed = false;

  bool canAddress(String? nickname, String lesson, LeoMoment moment) {
    final name = nickname?.trim() ?? '';
    if (trialMode) return name.isNotEmpty && !_previousNamed;
    final addressed = _addressed[lesson];
    final last = _lastAddress;
    return name.isNotEmpty &&
        (addressed?.length ?? 0) < 2 &&
        !(addressed?.contains(moment) ?? false) &&
        (moment != LeoMoment.opening || !_welcomed) &&
        (last == null || _elapsed() - last >= const Duration(seconds: 75));
  }

  bool markAddressed(String? nickname, String lesson, LeoMoment moment) {
    if (!canAddress(nickname, lesson, moment)) return false;
    if (trialMode) {
      _previousNamed = true;
      return true;
    }
    _addressed.putIfAbsent(lesson, () => {}).add(moment);
    _lastAddress = _elapsed();
    if (moment == LeoMoment.opening) _welcomed = true;
    return true;
  }
}
