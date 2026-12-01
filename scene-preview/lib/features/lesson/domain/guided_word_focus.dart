final guidedEnglishWord = RegExp(r"[A-Za-z]+(?:['’‘][A-Za-z]+)?");

String normalizeGuidedWord(String word) =>
    word.toLowerCase().replaceAll(RegExp('[’‘]'), "'");

List<String> guidedWordKeys(String text) => guidedEnglishWord
    .allMatches(text)
    .map((word) => normalizeGuidedWord(word[0]!))
    .toList();

/// Locate the authored phrase by whole words and keep the board's offsets.
/// Punctuation may separate the words, and a contraction counts as one word.
({int start, int end})? guidedFocusRange(
  String text,
  String phrase,
  int? occurrence,
) {
  final target = guidedWordKeys(phrase);
  if (target.isEmpty || (occurrence != null && occurrence < 0)) return null;
  final words = guidedEnglishWord.allMatches(text).toList();
  final keys = words.map((word) => normalizeGuidedWord(word[0]!)).toList();
  var matches = 0;
  ({int start, int end})? uniqueRange;
  for (var i = 0; i <= words.length - target.length; i++) {
    if (!target.indexed.every((item) => keys[i + item.$1] == item.$2)) {
      continue;
    }
    final range = (
      start: words[i].start,
      end: words[i + target.length - 1].end,
    );
    if (occurrence == matches) return range;
    if (occurrence == null) {
      if (uniqueRange != null) return null;
      uniqueRange = range;
    }
    matches++;
  }
  return uniqueRange;
}

/// Timeline times are relative to the actual audio source, including seeks.
(String, int?) guidedFocusAt(
  List<List> entries,
  double seconds, {
  double? end,
  String fallback = '',
}) {
  if (seconds < 0 || (end != null && seconds >= end)) return ('', null);
  if (entries.isEmpty) return (fallback, null);
  for (var i = entries.length - 1; i >= 0; i--) {
    final entry = entries[i];
    if ((entry[0] as num) <= seconds)
      return (entry[1] as String, entry[2] as int?);
  }
  return ('', null);
}
