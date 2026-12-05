import 'package:flutter/services.dart';

import '../../../core/avatar/scene/step_playback_contract.dart';
import 'step_haptics_contract.dart';

StepHaptics createStepHaptics() => _NativeStepHaptics();

class _NativeStepHaptics implements StepHaptics {
  int _generation = 0;
  Future<void>? _active;

  @override
  Future<void> play(StepEffect effect) async {
    if (effect == StepEffect.softRetry) return;
    final generation = ++_generation;
    final active = _active;
    if (active != null) await active;
    if (generation != _generation) return;
    final next = _run(effect, generation);
    _active = next;
    try {
      await next;
    } finally {
      if (identical(_active, next)) _active = null;
    }
  }

  Future<void> _run(StepEffect effect, int generation) async {
    try {
      switch (effect) {
        case StepEffect.highFive:
        case StepEffect.pass:
          await HapticFeedback.lightImpact();
        case StepEffect.celebrate:
          await HapticFeedback.mediumImpact();
          await Future<void>.delayed(const Duration(milliseconds: 73));
          if (generation == _generation) await HapticFeedback.lightImpact();
        case StepEffect.complete:
          await HapticFeedback.lightImpact();
          await Future<void>.delayed(const Duration(milliseconds: 80));
          if (generation == _generation) await HapticFeedback.mediumImpact();
        case StepEffect.micReady:
          await HapticFeedback.selectionClick();
          // Flutter dispatches a one-shot pulse. Keep its mechanical tail out
          // of the answer window, including when the user cancels that cue.
          await Future<void>.delayed(const Duration(milliseconds: 55));
        case StepEffect.softRetry:
          return;
      }
    } catch (_) {
      // A device can omit the system haptic channel.
    }
  }

  @override
  Future<void> get drained => _active ?? Future<void>.value();

  // Flutter's one-shot haptics cannot retract a pulse already dispatched.
  @override
  void cancel() => _generation++;
}
