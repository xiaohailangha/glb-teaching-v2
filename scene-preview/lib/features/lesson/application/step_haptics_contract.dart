import '../../../core/avatar/scene/step_playback_contract.dart';

abstract interface class StepHaptics {
  Future<void> play(StepEffect effect);
  Future<void> get drained;
  void cancel();
}
