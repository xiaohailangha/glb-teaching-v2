import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class _EffectRun {
  _EffectRun(this.source, this.gain, this.start, this.end, this.outputTail);
  final web.AudioBufferSourceNode source;
  final web.GainNode gain;
  final double start, end;
  final Duration outputTail;
  final finished = Completer<void>();
  Timer? deadline;
  bool detached = false, cancelling = false;
}

/// One short recording at a time on the classroom's playback clock.
class StepWebEffects {
  StepWebEffects(this.context, this.changed);

  final web.AudioContext context;
  final void Function() changed;
  _EffectRun? _run;
  int _generation = 0;
  bool get playing => _run != null;
  Future<void> get drained => _run?.finished.future ?? Future<void>.value();
  static const _edge = .005;
  static const _cancelFade = .010;

  Future<void> play(web.AudioBuffer buffer, {required bool drainOutput}) async {
    final old = _run;
    cancel();
    final generation = _generation;
    if (old != null) await old.finished.future;
    if (generation != _generation || context.state != 'running') return;

    final source = context.createBufferSource()..buffer = buffer;
    final gain = context.createGain();
    final start = context.currentTime, end = start + buffer.duration;
    final edge = buffer.duration < _edge * 2 ? buffer.duration / 2 : _edge;
    final run = _run = _EffectRun(
      source,
      gain,
      start,
      end,
      drainOutput ? _micOutputTail() : Duration.zero,
    );
    try {
      gain.gain.setValueAtTime(0, start);
      gain.gain.linearRampToValueAtTime(1, start + edge);
      gain.gain.setValueAtTime(1, end - edge);
      gain.gain.linearRampToValueAtTime(0, end);
      source.connect(gain);
      gain.connect(context.destination);
      source.addEventListener('ended', ((web.Event _) => _detach(run)).toJS);
      changed();
      source.start(start);
      run.deadline = Timer(
        Duration(milliseconds: (buffer.duration * 1000).ceil() + 350),
        () => _detach(run, stop: true),
      );
    } catch (_) {
      _detach(run, stop: true);
    }
    await run.finished.future;
  }

  Duration _micOutputTail() {
    var latency = 0.0;
    try {
      latency = context.baseLatency + context.outputLatency;
    } catch (_) {}
    // Cover the device's output buffer and one PCM frame before reopening VAD.
    return Duration(
      milliseconds: ((latency.isFinite ? latency : 0) * 1000 + 18)
          .round()
          .clamp(30, 120),
    );
  }

  void cancel() {
    ++_generation;
    final run = _run;
    if (run == null || run.detached || run.cancelling) return;
    run.cancelling = true;
    if (context.state != 'running') {
      _detach(run, stop: true);
      return;
    }

    final now = context.currentTime;
    final gain = run.gain.gain;
    final level = ((now - run.start) / _edge).clamp(
      0.0,
      ((run.end - now) / _edge).clamp(0.0, 1.0),
    );
    gain.cancelScheduledValues(now);
    gain.setValueAtTime(level, now);
    gain.linearRampToValueAtTime(0, now + _cancelFade);
    try {
      run.source.stop(now + _cancelFade);
    } catch (_) {}
    run.deadline?.cancel();
    run.deadline = Timer(
      const Duration(milliseconds: 34),
      () => _detach(run, stop: true),
    );
  }

  void _detach(_EffectRun run, {bool stop = false}) {
    if (run.detached) return;
    run.detached = true;
    run.deadline?.cancel();
    if (stop) {
      try {
        run.source.stop();
      } catch (_) {}
    }
    run.source.disconnect();
    run.gain.disconnect();
    if (run.outputTail == Duration.zero) {
      _finish(run);
    } else {
      run.deadline = Timer(run.outputTail, () => _finish(run));
    }
  }

  void dispose() {
    cancel();
    if (_run case final run?) {
      _detach(run, stop: true);
      _finish(run);
    }
  }

  void _finish(_EffectRun run) {
    if (run.finished.isCompleted) return;
    run.deadline?.cancel();
    if (identical(_run, run)) _run = null;
    changed();
    run.finished.complete();
  }
}
