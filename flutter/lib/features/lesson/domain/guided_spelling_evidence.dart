import 'dart:math' as math;
import 'dart:typed_data';

import 'guided_pcm_samples.dart';

class GuidedSpellingEvidence {
  const GuidedSpellingEvidence(this.matches, this.reason);

  final bool matches;
  final String reason;
  static const _explicitCodes = {'zero', 'one', 'two', 'three', 'four', 'five',
    'six', 'seven', 'eight', 'nine', 'double', 'dot', 'eff', 'oh', 'ex'};
  static const _consonants = {'b','ch','d','dh','f','g','hh','jh','k','l','m','n',
    'ng','p','r','s','sh','t','th','v','w','y','z','zh'};

  static GuidedSpellingEvidence compare(String reference, Map result, Uint8List wav) {
    const unclear = GuidedSpellingEvidence(false, 'insufficient-evidence');
    final samples = GuidedPcmSamples.fromWav(wav);
    final words = result['Words'];
    if (samples == null || words is! List || words.any((word) => word is! Map)) {
      return unclear;
    }
    final expected = RegExp(r"[a-z0-9]+(?:'[a-z]+)?")
        .allMatches(reference.toLowerCase().replaceAll('’', "'"))
        .map((match) => match[0]!)
        .toList();
    if (expected.isEmpty) return unclear;
    final aligned = <({String word, int start, int end, double rms})>[];
    for (final entry in words.cast<Map>()) {
      final tag = entry['MatchTag'];
      final start = entry['MemBeginTime'];
      final end = entry['MemEndTime'];
      if (tag == 1) {
        if (start is int && end is int && end - start >= 35 && samples.rms(start, end) >= .008) {
          return const GuidedSpellingEvidence(false, 'additional-sound');
        }
        continue;
      }
      if (tag != 0 || start is! int || end is! int) return unclear;
      final lastSlot = aligned.length == expected.length - 1;
      if (aligned.length == expected.length || start < 0 ||
          math.min(end, samples.durationMs) - start < 30 ||
          end > samples.durationMs + (lastSlot ? 180 : 0)) {
        return unclear;
      }
      final spoken = entry['Word'];
      final target = entry['ReferenceWord'];
      final word = expected[aligned.length];
      if (spoken is! String || target is! String ||
          _spellingWord(spoken) != word || _spellingWord(target) != word) {
        return unclear;
      }
      final accuracy = entry['PronAccuracy'];
      final rms = samples.rms(start, end);
      final threshold = word.length == 1 ? 50 : _explicitCodes.contains(word) ? 65 : 20;
      if (accuracy is! num || accuracy < threshold || rms < .006) {
        return unclear;
      }
      if (word == 'why' && !_hasLetterYPhones(entry['PhoneInfos'], start, end, samples)) {
        return const GuidedSpellingEvidence(false, 'letter-sound-unconfirmed');
      }
      if (word.length == 1 || _explicitCodes.contains(word)) {
        final phones = entry['PhoneInfos'];
        if (phones is! List || phones.isEmpty || !phones.indexed.every((record) {
          final (index, phone) = record;
          if (phone is! Map) return false;
          final from = phone['MemBeginTime'];
          final to = phone['MemEndTime'];
          final sound = phone['Phone'];
          final quality = phone['PronAccuracy'];
          final linkedDouble = word == 'double' && index == phones.length - 1 && sound == 'l';
          final consonant = sound is String && _consonants.contains(sound.toLowerCase()) && !linkedDouble;
          return from is int && to is int &&
              from >= start - 10 && math.min(to, samples.durationMs) - from >= 15 &&
              (!consonant || quality is num && quality >= 55);
        })) {
          return const GuidedSpellingEvidence(false, 'letter-sound-unconfirmed');
        }
      }
      if (aligned.isNotEmpty) {
        final last = aligned.last;
        if (start < last.end) return unclear;
        if (last.word == word && word.length == 1 &&
            !_hasSeparateSound(samples, last.end, start, math.min(last.rms, rms))) {
          return const GuidedSpellingEvidence(false, 'adjacent-repetition-unconfirmed');
        }
      }
      aligned.add((word: word, start: start, end: end, rms: rms));
    }
    return aligned.length == expected.length
        ? const GuidedSpellingEvidence(true, 'present-in-order')
        : unclear;
  }

  // A provider can align the vowel of Y with the sound of I. When the scoring
  // reference spells out the homophone, also require the initial /w/ in PCM.
  static bool _hasLetterYPhones(Object? infos, int start, int end, GuidedPcmSamples samples) {
    if (infos is! List) return false;
    int? consonantEnd;
    for (final phone in infos.whereType<Map>()) {
      final from = phone['MemBeginTime'];
      final to = phone['MemEndTime'];
      final quality = phone['PronAccuracy'];
      if (from is! int || to is! int || from < start || to > end ||
          math.min(to, samples.durationMs) - from < 35 ||
          quality is! num || quality < 55 || samples.rms(from, to) < .006) {
        continue;
      }
      if (phone['Phone'] == 'w') consonantEnd = to;
      if (phone['Phone'] == 'ay' && consonantEnd != null && from >= consonantEnd) return true;
    }
    return false;
  }

  static bool _hasSeparateSound(GuidedPcmSamples samples, int previousEnd, int nextStart, double amplitude) {
    for (var from = previousEnd - 35; from + 20 <= nextStart + 35; from += 5) {
      if (samples.rms(from, from + 20) <= amplitude * .35) return true;
    }
    return false;
  }

  static String _spellingWord(String value) => value.toLowerCase().replaceFirst(RegExp(r'_[0-9]+$'), '');
}
