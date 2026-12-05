import 'dart:async';

const stepAddressGapSeconds = .08;

enum StepEffect { pass, celebrate, softRetry, complete, micReady, highFive }

/// One immutable clip identity; native `ended` callbacks never complete another
/// clip, even when cancellation and a new source happen in the same event loop.
enum StepPlaybackOutcome { completed, cancelled, interrupted, failed }

class StepPlaybackResult {
  const StepPlaybackResult(
    this.clipId,
    this.generation,
    this.outcome, [
    this.error,
  ]);
  final String clipId;
  final int generation;
  final StepPlaybackOutcome outcome;
  final Object? error;
}

class StepAudioRun {
  StepAudioRun(this.clipId, this.generation);
  final String clipId;
  final int generation;
  final _started = Completer<bool>();
  final _done = Completer<StepPlaybackResult>();
  Future<bool> get started => _started.future;
  Future<StepPlaybackResult> get done => _done.future;
  bool get settled => _done.isCompleted;
  bool get hasStarted => _started.isCompleted && _didStart;
  bool _didStart = false;
  void markStarted() {
    if (settled || _started.isCompleted) return;
    _didStart = true;
    _started.complete(true);
  }

  void finish(StepPlaybackOutcome outcome, [Object? error]) {
    if (settled) return;
    if (!_started.isCompleted) _started.complete(false);
    _done.complete(StepPlaybackResult(clipId, generation, outcome, error));
  }
}

/// Foreground time only: a suspended tab cannot spend a clip's watchdog budget.
/// The caller may attempt one bounded context recovery before surfacing a stall.
class StepPlaybackWatchdog {
  StepPlaybackWatchdog({
    required this.durationSeconds,
    this.stallLimitMs = 1100,
  });
  final double durationSeconds;
  final int stallLimitMs;
  int _lastWall = 0, _foregroundMs = 0, _stalledMs = 0;
  bool _seen = false, _wasForeground = false;
  double _lastPosition = 0;
  String? sample({
    required int elapsedMs,
    required double positionSeconds,
    required bool foreground,
    required bool running,
  }) {
    if (!_seen) {
      _seen = true;
      _lastWall = elapsedMs;
      _lastPosition = positionSeconds;
      _wasForeground = foreground;
      return null;
    }
    final delta = (elapsedMs - _lastWall).clamp(0, 1000);
    _lastWall = elapsedMs;
    if (foreground && _wasForeground) {
      _foregroundMs += delta;
      if (running && positionSeconds > _lastPosition + .001) {
        _stalledMs = 0;
      } else {
        _stalledMs += delta;
      }
    }
    _lastPosition = positionSeconds;
    _wasForeground = foreground;
    if (_stalledMs >= stallLimitMs) return 'stalled';
    if (_foregroundMs > (durationSeconds * 1000).ceil() + 2000)
      return 'ended-missing';
    return null;
  }

  void recovered() => _stalledMs = 0;
}
