import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'step_playback_contract.dart';

typedef _Note = ({
  double hz,
  double delay,
  double duration,
  double peak,
  double? slide,
});

_Note _note(
  double hz,
  double delay,
  double duration,
  double peak, {
  double? slide,
}) => (hz: hz, delay: delay, duration: duration, peak: peak, slide: slide);

List<_Note> _score(StepEffect effect) => switch (effect) {
  StepEffect.pass => [_note(659.25, 0, .085, .21), _note(880, .084, .096, .23)],
  StepEffect.celebrate => [
    _note(523.25, 0, .062, .20),
    _note(659.25, .061, .062, .21),
    _note(783.99, .122, .062, .22),
    _note(1046.5, .183, .085, .23),
  ],
  StepEffect.softRetry => [
    _note(329.63, 0, .058, .17),
    _note(293.66, .057, .065, .16),
  ],
  StepEffect.complete => [
    _note(261.63, 0, .400, .095),
    _note(329.63, .008, .379, .050),
    _note(392, .015, .397, .042),
    _note(523.25, .025, .375, .033),
  ],
  StepEffect.micReady => [_note(590, 0, .056, .17, slide: 450)],
};

class _EffectRun {
  _EffectRun(this.bus, this.outputTail);
  final web.GainNode bus;
  final Duration outputTail;
  final nodes = <web.OscillatorNode, web.GainNode>{};
  final finished = Completer<void>();
  Timer? watchdog;
  bool cancelling = false;
}

/// Local oscillators share the classroom clock. A run settles after its last
/// source ends, or after all of its nodes have been disconnected.
class StepWebEffects {
  StepWebEffects(this.context, this.changed);
  final web.AudioContext context;
  final void Function() changed;
  _EffectRun? _run;
  int _generation = 0;
  bool get playing => _run != null;
  late final web.PeriodicWave _wave = context.createPeriodicWave(
    [0.toJS, 0.toJS, 0.toJS].toJS,
    [0.toJS, 1.toJS, .13.toJS].toJS,
  );

  Future<void> play(StepEffect effect) async {
    final old = _run;
    cancel();
    final generation = _generation;
    if (old != null) await old.finished.future;
    if (generation != _generation) return;
    if (context.state != 'running') {
      try {
        await context.resume().toDart.timeout(
          const Duration(milliseconds: 350),
        );
      } catch (_) {
        return;
      }
    }
    if (generation != _generation || context.state != 'running') return;
    final run = _run = _EffectRun(
      context.createGain(),
      effect == StepEffect.micReady ? _micOutputTail() : Duration.zero,
    );
    try {
      run.bus.connect(context.destination);
      changed();
      final now = context.currentTime;
      final notes = _score(effect);
      for (final note in notes) {
        final oscillator = context.createOscillator(),
            gain = context.createGain();
        run.nodes[oscillator] = gain;
        final start = now + note.delay, end = start + note.duration;
        final attack = note.duration * .18;
        oscillator.setPeriodicWave(_wave);
        oscillator.frequency.setValueAtTime(note.hz, start);
        if (note.slide case final double finish) {
          oscillator.frequency.exponentialRampToValueAtTime(finish, end);
        }
        gain.gain.setValueAtTime(0, start);
        gain.gain.linearRampToValueAtTime(note.peak, start + attack);
        gain.gain.linearRampToValueAtTime(
          note.peak * .65,
          start + note.duration * .50,
        );
        gain.gain.linearRampToValueAtTime(0, end);
        oscillator.connect(gain);
        gain.connect(run.bus);
        oscillator.addEventListener(
          'ended',
          ((web.Event _) {
            _remove(run, oscillator);
            if (run.nodes.isEmpty) {
              if (run.cancelling || run.outputTail == Duration.zero) {
                _finish(run);
              } else {
                run.watchdog?.cancel();
                run.watchdog = Timer(run.outputTail, () => _finish(run));
              }
            }
          }).toJS,
        );
        oscillator.start(start);
        oscillator.stop(end);
      }
      final duration = notes
          .map((note) => note.delay + note.duration)
          .reduce((a, b) => a > b ? a : b);
      run.watchdog = Timer(
        Duration(milliseconds: (duration * 1000).ceil() + 350),
        () => _finish(run),
      );
    } catch (_) {
      _finish(run);
    }
    await run.finished.future;
  }

  Duration _micOutputTail() {
    var latency = 0.0;
    try {
      latency = context.baseLatency + context.outputLatency;
    } catch (_) {}
    // Keep the reader gated through the device output buffer and a PCM frame.
    return Duration(
      milliseconds: ((latency.isFinite ? latency : 0) * 1000 + 18)
          .round()
          .clamp(30, 120),
    );
  }

  void cancel() {
    ++_generation;
    final run = _run;
    if (run == null || run.cancelling) return;
    run.cancelling = true;
    if (context.state != 'running') {
      _finish(run);
      return;
    }
    final now = context.currentTime;
    run.bus.gain.setValueAtTime(1, now);
    run.bus.gain.linearRampToValueAtTime(0, now + .008);
    for (final node in run.nodes.keys) {
      try {
        node.stop(now + .008);
      } catch (_) {}
    }
    run.watchdog?.cancel();
    run.watchdog = Timer(const Duration(milliseconds: 26), () => _finish(run));
  }

  void dispose() {
    cancel();
    if (_run case final run?) _finish(run);
  }

  void _remove(_EffectRun run, web.OscillatorNode source) {
    final gain = run.nodes.remove(source);
    if (gain == null) return;
    source.disconnect();
    gain.disconnect();
  }

  void _finish(_EffectRun run) {
    if (run.finished.isCompleted) return;
    run.watchdog?.cancel();
    for (final source in run.nodes.keys.toList()) {
      try {
        source.stop();
      } catch (_) {}
      _remove(run, source);
    }
    run.bus.disconnect();
    if (identical(_run, run)) _run = null;
    changed();
    run.finished.complete();
  }
}
