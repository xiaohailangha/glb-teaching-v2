import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'trial_voice_capsule_entry.dart';
import 'trial_voice_capsule_stub.dart'
    if (dart.library.js_interop) 'trial_voice_capsule_web.dart';
import 'trial_voice_postcard.dart';

export 'trial_voice_capsule_entry.dart';

typedef TrialVoiceComparison = ({
  TrialVoicePostcard beforePostcard,
  TrialVoicePostcard afterPostcard,
  String text,
});

class TrialVoiceCapsule {
  TrialVoiceCapsule(String? accountId, {TrialVoiceCapsuleStore? store})
    : _owner = sha256.convert(utf8.encode(accountId ?? 'guest')).toString(),
      _store = store ?? trialVoiceCapsuleStore;
  final String _owner;
  final TrialVoiceCapsuleStore _store;
  static const minimumAge = Duration(hours: 24);

  static bool preview(Uri uri) => uri.queryParameters['capsule'] == '1';

  Future<TrialVoiceComparison?> consider(
    String course,
    String step,
    TrialVoicePostcard sample, {
    required bool preview,
    DateTime? now,
  }) async {
    final key = '$_owner:$course:$step';
    if (key.length > 240 || sample.wavBytes.length <= 44) return null;
    final ms = (now ?? DateTime.now()).millisecondsSinceEpoch;
    try {
      final previous = await _store.rememberFirst(
        TrialVoiceCapsuleEntry(
          key: key,
          sample: _bounded(sample),
          savedAtMs: ms,
        ),
      );
      if (previous == null ||
          (!preview && ms - previous.savedAtMs < minimumAge.inMilliseconds))
        return null;
      return (
        beforePostcard: previous.sample,
        afterPostcard: sample,
        text: sample.text,
      );
    } catch (_) {
      // Disabled storage, privacy restrictions and quota errors are optional.
      return null;
    }
  }

  static TrialVoicePostcard _bounded(TrialVoicePostcard sample) {
    var wav = sample.wavBytes;
    if (wav.length > TrialVoiceCapsuleEntry.maxStoredWavBytes) {
      wav = Uint8List.fromList(
        wav.sublist(0, TrialVoiceCapsuleEntry.maxStoredWavBytes),
      );
      ByteData.sublistView(wav)
        ..setUint32(4, wav.length - 8, Endian.little)
        ..setUint32(40, wav.length - 44, Endian.little);
    }
    final text = String.fromCharCodes(sample.text.runes.take(180));
    return TrialVoicePostcard(wav, text, sample.score);
  }
}
