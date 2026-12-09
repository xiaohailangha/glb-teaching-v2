/// Counts new rendered scene frames, rather than ticker callbacks or repeated
/// presentations of a held GPU image. All samples use the same monotonic clock.
class RenderedFrameMeter {
  final _times = <double>[];
  double? _latestTime;
  static const windowSeconds = 3.0;

  void record(double seconds) {
    if (!seconds.isFinite || (_latestTime != null && seconds < _latestTime!)) {
      throw ArgumentError('Frame time must be finite and monotonic');
    }
    _latestTime = seconds;
    if (_times.isEmpty || seconds > _times.last) _times.add(seconds);
    _prune(seconds);
  }

  void _prune(double now) {
    while (_times.isNotEmpty && _times.first < now - windowSeconds) {
      _times.removeAt(0);
    }
  }

  double fps(double now) {
    if (!now.isFinite || (_latestTime != null && now < _latestTime!)) {
      throw ArgumentError('Observation time must follow the rendered frame');
    }
    _prune(now);
    if (_times.length < 2) return 0;
    return (_times.length - 1) / (now - _times.first);
  }

  /// Median cadence over a populated sample window.
  double? medianFps(double now) {
    _prune(now);
    if (_times.length < 2 || _times.last - _times.first < 1.5) return null;
    final intervals = [
      for (var i = 1; i < _times.length; i++) _times[i] - _times[i - 1],
    ]..sort();
    final middle = intervals.length ~/ 2;
    final period = intervals.length.isEven
        ? (intervals[middle - 1] + intervals[middle]) / 2
        : intervals[middle];
    return 1 / period;
  }

  void reset() {
    _times.clear();
    _latestTime = null;
  }
}
