import 'ipa_sounds.dart';

/// Written English sound units, independent of which recordings are available.
/// A two-character diphthong or affricate is one unit, not two letter tiles.
final _sounds = {
  ...ipaSounds.keys,
  'aʊ',
  'ɔɪ',
  'əʊ',
  'ɪə',
  'eə',
  'ʊə',
  'tʃ',
  'dʒ',
  't͡ʃ',
  'd͡ʒ',
  't͜ʃ',
  'd͜ʒ',
  'ɜː',
  'ɒ',
  'ɚ',
  'ɝ',
  'ɝː',
  'u',
  'x',
  'ɫ',
  'ɾ',
  'ʔ',
}.toList()..sort((a, b) => b.length.compareTo(a.length));

final _modifier = RegExp(
  r'[\u0300-\u036f\u1ab0-\u1aff\u1dc0-\u1dff\u20d0-\u20ff\ufe20-\ufe2fːˑʰʷʲ˞]',
);

class IpaUnit {
  const IpaUnit(this.text, {this.isSound = false});
  final String text;
  final bool isSound;
}

/// Keeps the original transcription intact. Stress marks, syllable dots and
/// slashes remain notation; length/diacritics stay attached to their sound.
List<IpaUnit> ipaUnits(String transcription) {
  final units = <IpaUnit>[];
  var cursor = 0;
  while (cursor < transcription.length) {
    final sound = _sounds
        .where((s) => transcription.startsWith(s, cursor))
        .firstOrNull;
    if (sound == null) {
      units.add(IpaUnit(transcription[cursor++]));
      continue;
    }
    final start = cursor;
    cursor += sound.length;
    while (cursor < transcription.length &&
        _modifier.hasMatch(transcription[cursor])) {
      final tie =
          transcription[cursor] == '\u0361' ||
          transcription[cursor] == '\u035c';
      cursor++;
      if (tie && cursor < transcription.length) {
        cursor++;
      }
    }
    units.add(IpaUnit(transcription.substring(start, cursor), isSound: true));
  }
  return units;
}
