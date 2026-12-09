final _word = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)?");
final _between = RegExp(r'''^[\s,.!?:;…—-]*$''');
String _token(String value) => value.toLowerCase().replaceAll('’', "'");
String englishReplayKey(String value) =>
    _word.allMatches(value).map((m) => _token(m[0]!)).join(' ');

typedef ReviewReplayLink = ({int start, int end, String key});

/// Matches whole words, preferring one cached sentence over its word clips.
List<ReviewReplayLink> reviewReplayLinks(String text, Iterable<String> keys) {
  final candidates = <String, List<List<String>>>{};
  for (final key in keys.where((key) => key.isNotEmpty)) {
    final words = key.split(' ');
    (candidates[words.first] ??= []).add(words);
  }
  for (final group in candidates.values) {
    group.sort((left, right) => right.length.compareTo(left.length));
  }
  final tokens = _word.allMatches(text).toList();
  final links = <ReviewReplayLink>[];
  for (var i = 0; i < tokens.length; i++) {
    for (final phrase
        in candidates[_token(tokens[i][0]!)] ?? const <List<String>>[]) {
      if (i + phrase.length > tokens.length) continue;
      var match = true;
      for (var j = 1; j < phrase.length; j++) {
        final next = tokens[i + j], prior = tokens[i + j - 1];
        if (_token(next[0]!) != phrase[j] ||
            !_between.hasMatch(text.substring(prior.end, next.start))) {
          match = false;
          break;
        }
      }
      if (!match) continue;
      links.add((
        start: tokens[i].start,
        end: tokens[i + phrase.length - 1].end,
        key: phrase.join(' '),
      ));
      i += phrase.length - 1;
      break;
    }
  }
  return links;
}
