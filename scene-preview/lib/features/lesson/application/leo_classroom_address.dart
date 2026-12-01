enum LeoMoment { opening, progress, encouragement, closing }

/// Limits personalization across lesson restarts within the same visit.
class LeoClassroomAddress {
  LeoClassroomAddress({Duration Function()? elapsed})
    : _elapsed = elapsed ?? _classroomClock();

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
    _addressed.putIfAbsent(lesson, () => {}).add(moment);
    _lastAddress = _elapsed();
    if (moment == LeoMoment.opening) _welcomed = true;
    return true;
  }
}
