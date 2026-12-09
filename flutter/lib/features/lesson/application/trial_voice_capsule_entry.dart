import 'trial_voice_postcard.dart';

class TrialVoiceCapsuleEntry {
  const TrialVoiceCapsuleEntry({
    required this.key,
    required this.sample,
    required this.savedAtMs,
  });

  static const capacity = 50;
  // Keep the binary payload below 8,000,000 bytes with room for metadata.
  static const maxStoredWavBytes = 158000;
  final String key;
  final TrialVoicePostcard sample;
  final int savedAtMs;
}

abstract interface class TrialVoiceCapsuleStore {
  /// Insert an unseen key or return its original recording atomically.
  Future<TrialVoiceCapsuleEntry?> rememberFirst(TrialVoiceCapsuleEntry entry);
}
