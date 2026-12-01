const _spokenDigits = {
  'zero': '0',
  'oh': '0',
  'o': '0',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
};

final _digitGroup = RegExp(r'^[0-9]+$');
final _numericParens = RegExp(r'\(([0-9]+)\)');
final _allowed = RegExp(r"^[a-z0-9'\s,.\-!?]+$");
final _looseHyphen = RegExp(r'(^|[^a-z0-9])-|-(?:$|[^a-z0-9])');
final _separators = RegExp(r'[\s,.\-!?]+');
final _emptyTranscript = RegExp(r'^[\s,.!?]*$');

bool guidedDigitTranscriptEmpty(String heard) =>
    _emptyTranscript.hasMatch(heard);

/// Converts a complete spoken or grouped digit string without losing zeroes.
/// An unsupported token invalidates the whole answer.
String? normalizeGuidedDigitSequence(String heard) {
  final text = heard.toLowerCase().replaceAll(RegExp('[‘’]'), "'").trim();
  final value = text.replaceAllMapped(_numericParens, (m) => ' ${m[1]!} ');
  if (!_allowed.hasMatch(value) || _looseHyphen.hasMatch(value)) return null;

  final tokens = value
      .split(_separators)
      .where((token) => token.isNotEmpty)
      .toList();
  var first = 0;
  // Only these exact, unambiguous lead-ins can be removed.
  if (tokens.firstOrNull == "it's") {
    first = 1;
  } else if (tokens.length >= 2 && tokens[0] == 'it' && tokens[1] == 'is') {
    first = 2;
  } else if (tokens.length >= 3 &&
      tokens[0] == 'the' &&
      tokens[1] == 'number' &&
      tokens[2] == 'is') {
    first = 3;
  }

  final digits = StringBuffer();
  for (var i = first; i < tokens.length; i++) {
    final repeat = tokens[i] == 'double';
    if (repeat && ++i == tokens.length) return null;
    final token = tokens[i];
    final group =
        _spokenDigits[token] ?? (_digitGroup.hasMatch(token) ? token : null);
    if (group == null || (repeat && group.length != 1)) return null;
    digits.write(group);
    if (repeat) digits.write(group);
  }
  return digits.isEmpty ? null : digits.toString();
}
