import 'trial_voice_capsule_entry.dart';

const trialVoiceCapsuleStore = _UnavailableStore();

class _UnavailableStore implements TrialVoiceCapsuleStore {
  const _UnavailableStore();

  @override
  Future<TrialVoiceCapsuleEntry?> rememberFirst(
    TrialVoiceCapsuleEntry entry,
  ) async => null;
}
