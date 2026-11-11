import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/ipa_units.dart';

void main() {
  List<String> sounds(String text) =>
      ipaUnits(text)
          .where((unit) => unit.isSound)
          .map((unit) => unit.text)
          .toList();

  test(
    'English diphthongs, affricates and length marks stay in whole units',
    () {
      expect(sounds('/aɪ eɪ əʊ aʊ ɔɪ ɪə eə ʊə/'), [
        'aɪ',
        'eɪ',
        'əʊ',
        'aʊ',
        'ɔɪ',
        'ɪə',
        'eə',
        'ʊə',
      ]);
      expect(sounds('/tʃ iː z dʒ uː/'), ['tʃ', 'iː', 'z', 'dʒ', 'uː']);
      expect(sounds('/ɑː ɔː ɜː iː uː/'), ['ɑː', 'ɔː', 'ɜː', 'iː', 'uː']);
    },
  );

  test(
    'lesson words use real sounds, not spelling or arbitrary joined pairs',
    () {
      expect(sounds('/ɔːlˈðəʊ/'), ['ɔː', 'l', 'ð', 'əʊ']);
      expect(sounds('/haʊˈevə/'), ['h', 'aʊ', 'e', 'v', 'ə']);
      expect(sounds('/ˈdɪfɪkəlti/'), [
        'd',
        'ɪ',
        'f',
        'ɪ',
        'k',
        'ə',
        'l',
        't',
        'i',
      ]);
      expect(sounds('/ər/'), ['ə', 'r']);
      expect(sounds('/triː dres kæts bedz/'), [
        't',
        'r',
        'iː',
        'd',
        'r',
        'e',
        's',
        'k',
        'æ',
        't',
        's',
        'b',
        'e',
        'd',
        'z',
      ]);
    },
  );

  test('diacritics and tie bars stay with sounds; transcription is never rewritten', () {
    const text = '/ˌt͡ʃiː.ˈd͜ʒʊ t̬ aɪ̯ k͡p/';
    expect(sounds(text), ['t͡ʃ', 'iː', 'd͜ʒ', 'ʊ', 't̬', 'aɪ̯', 'k͡p']);
    expect(ipaUnits(text).map((unit) => unit.text).join(), text);
    expect(sounds('/ˈ.ˌ/'), isEmpty);
  });
}
