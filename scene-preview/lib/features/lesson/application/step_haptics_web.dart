import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../core/avatar/scene/step_playback_contract.dart';
import 'step_haptics_contract.dart';

StepHaptics createStepHaptics() => _WebStepHaptics();

class _WebStepHaptics implements StepHaptics {
  Completer<void>? _active;
  Timer? _timer;
  bool _micCue = false, _stopping = false;
  int _generation = 0;
  static const _micTail = Duration(milliseconds: 20);

  bool _vibrate(JSAny pattern) {
    try {
      final navigator = web.window.navigator;
      if (!navigator.has('vibrate')) return false;
      return navigator.callMethod<JSBoolean>('vibrate'.toJS, pattern).toDart;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> play(StepEffect effect) async {
    final pattern = switch (effect) {
      StepEffect.pass => [15],
      StepEffect.celebrate => [18, 55, 25],
      StepEffect.complete => [20, 60, 35],
      StepEffect.micReady => [10],
      StepEffect.highFive => [17],
      StepEffect.softRetry => <int>[],
    };
    if (pattern.isEmpty) return;
    final old = _active;
    cancel();
    final generation = _generation;
    if (old != null) await old.future;
    if (generation != _generation) return;
    final JSAny request = pattern.length == 1
        ? pattern.single.toJS
        : pattern.map((value) => value.toJS).toList().toJS;
    if (!_vibrate(request)) return;
    _micCue = effect == StepEffect.micReady;
    _stopping = false;
    final completion = _active = Completer<void>();
    final duration = Duration(milliseconds: pattern.reduce((a, b) => a + b));
    _timer = Timer(duration + (_micCue ? _micTail : Duration.zero), _finish);
    await completion.future;
  }

  @override
  Future<void> get drained => _active?.future ?? Future<void>.value();

  @override
  void cancel() {
    _generation++;
    if (_active == null || _stopping) return;
    _stopping = true;
    _vibrate(0.toJS);
    _timer?.cancel();
    if (_micCue) {
      _timer = Timer(_micTail, _finish);
    } else {
      _finish();
    }
  }

  void _finish() {
    final completion = _active;
    _active = null;
    _timer = null;
    completion?.complete();
  }
}
