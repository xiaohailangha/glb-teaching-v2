import 'guided_digit_sequence.dart';
import 'pronunciation_feedback.dart';

enum GuidedAnswer { matches, related, offTopic, missingName, unclear }

enum GuidedSpellingContrastKind { doubleE, repeatedE }

typedef GuidedSpellingRival = ({GuidedSpellingContrastKind kind, String target});

Map? guidedSuccessReply(Map? invitation, String? acceptedAnswer) {
  final branches = invitation?['successBranches'];
  if (branches is! List || acceptedAnswer == null) return invitation;
  final words = invitation?['choiceKey'] is String
      ? SpokenAnswerRule.fromPractice(
          invitation!,
        ).normalizedInput(acceptedAnswer)
      : _words(acceptedAnswer).join(' ');
  if (words == null || words.isEmpty) return invitation;
  Map? reply;
  for (final branch in branches) {
    if (branch is! Map ||
        branch['patterns'] is! List ||
        branch['successClip'] is! String ||
        branch['resultBoard'] is! Map) {
      return invitation;
    }
    final patterns = branch['patterns'] as List;
    if (patterns.isEmpty || !patterns.every((value) => value is String)) {
      return invitation;
    }
    try {
      final matches = patterns.cast<String>().any(
        (pattern) => RegExp(pattern).hasMatch(words),
      );
      if (matches) {
        if (reply != null) return invitation;
        reply = branch;
      }
    } on FormatException {
      return invitation;
    }
  }
  return reply ?? invitation;
}

class SpokenAnswerRule {
  SpokenAnswerRule.fromPractice(Map practice)
    : mode =
          practice['mode'] as String? ??
          (practice['open'] == true ? 'open' : 'repeat'),
      rule =
          (practice['responseRule'] as Map?) ??
          (practice['open'] == true ? const {'kind': 'name'} : const {}),
      accepted = (practice['accepted'] as List? ?? const []).cast<String>();

  final String mode;
  final Map rule;
  final List<String> accepted;
  bool get open => mode == 'open';
  bool get asksForName => open && rule['kind'] == 'name';
  bool get usesMeaning => open && rule['kind'] == 'meaning';
  bool get _usesDigitSequence =>
      usesMeaning && rule['inputFormat'] == 'digit-sequence';
  bool get _usesCodeTokens =>
      usesMeaning && const {'code-tokens', 'email-tokens'}.contains(rule['inputFormat']);
  late final _blockedMeanings = _patterns(rule['reject']);
  late final _requiredMeanings = [
    for (final item in (rule['require'] as List? ?? const []).cast<Map>())
      (_patterns(item['patterns']), item['hint'] as String),
  ];

  static List<RegExp> _patterns(Object? patterns) =>
      (patterns as List? ?? const []).cast<String>().map(RegExp.new).toList();

  String? normalizedInput(String heard) => switch (rule['inputFormat']) {
    'digit-sequence' => normalizeGuidedDigitSequence(heard),
    'code-tokens' => _normalizeCodeTokens(heard),
    'email-tokens' => _normalizeEmailTokens(heard),
    _ => _words(heard).join(' '),
  };

  ({String target, String hint, bool recover, GuidedSpellingRival? rival})?
  spellingCheck(String heard) {
    final check = rule['spellingEvidence'];
    if (!usesMeaning || check is! Map || check['target'] is! String || check['hint'] is! String) {
      return null;
    }
    final spoken = normalizedInput(heard) ?? '';
    bool matches(Object? patterns) => patterns is List && patterns.whereType<String>().any(
      (pattern) => RegExp(pattern).hasMatch(spoken),
    );
    final ambiguous = matches(check['recoverWhen']);
    final verifyOnly = check['verifyWhen'];
    if (verifyOnly != null && !ambiguous && !matches(verifyOnly)) return null;
    var target = check['target'] as String;
    GuidedSpellingRival? rival;
    for (final alternative in (check['alternatives'] as List? ?? const []).whereType<Map>()) {
      final pattern = alternative['when'];
      final reference = alternative['target'];
      if (pattern is String && reference is String && RegExp(pattern).hasMatch(spoken)) {
        target = reference;
        final contrast = alternative['contrast'];
        if (contrast case {
          'kind': final String kind,
          'target': final String other,
        }) {
          final comparison = switch (kind) {
            'doubleE' => GuidedSpellingContrastKind.doubleE,
            'repeatedE' => GuidedSpellingContrastKind.repeatedE,
            _ => null,
          };
          if (comparison != null) rival = (kind: comparison, target: other);
        }
        break;
      }
    }
    return (
      target: target,
      hint: check['hint'] as String,
      recover: ambiguous,
      rival: rival,
    );
  }

  String? meaningCorrection(String heard) {
    if (!usesMeaning) return null;
    final actual = normalizedInput(heard);
    if (actual == null) {
      return rule['invalidInputHint'] as String? ??
          rule['rejectHint'] as String? ??
          (_usesCodeTokens ? '请按顺序说清字母和数字。' : '请按顺序把听到的数字重新说一遍。');
    }
    if (_blockedMeanings.any((pattern) => pattern.hasMatch(actual))) {
      return rule['rejectHint'] as String? ?? '请按这一轮给出的信息再说一次。';
    }
    for (final (patterns, hint) in _requiredMeanings) {
      if (!patterns.any((pattern) => pattern.hasMatch(actual))) return hint;
    }
    if (_usesDigitSequence && actual != rule['targetDigits']) {
      return rule['digitMismatchHint'] as String? ??
          rule['rejectHint'] as String? ??
          '数字的位数或顺序不同，请再听一次。';
    }
    return null;
  }

  String assessmentTarget(String display, String heard) {
    if (open) return display;
    return accepted.firstWhere(
      (variant) => guidedAnswer(variant, heard) == GuidedAnswer.matches,
      orElse: () => display,
    );
  }

  GuidedAnswer classify(String display, String heard) {
    if (asksForName) {
      return guidedAnswer(
        display,
        heard,
        open: true,
        frames: (rule['frames'] as List?)?.cast<String>(),
      );
    }
    if (open) {
      if (heard.trim().isEmpty) return GuidedAnswer.unclear;
      if (_usesDigitSequence || _usesCodeTokens) {
        final empty = _usesDigitSequence
            ? guidedDigitTranscriptEmpty(heard)
            : _codeTranscriptEmpty.hasMatch(heard);
        if (empty) return GuidedAnswer.unclear;
        return meaningCorrection(heard) == null
            ? GuidedAnswer.matches
            : GuidedAnswer.offTopic;
      }
      final words = _words(heard);
      if (words.isEmpty) return GuidedAnswer.unclear;
      final actual = words.join(' ');
      if (usesMeaning) {
        return meaningCorrection(heard) == null
            ? GuidedAnswer.matches
            : GuidedAnswer.offTopic;
      }
      return accepted.any((candidate) => _words(candidate).join(' ') == actual)
          ? GuidedAnswer.matches
          : GuidedAnswer.offTopic;
    }
    return guidedAnswer(assessmentTarget(display, heard), heard);
  }
}

String _clean(String text) =>
    text.toLowerCase().replaceAll(RegExp('[‘’]'), "'");

List<String> _words(String text) => RegExp(
  r"[a-z]+(?:'[a-z]+)?",
).allMatches(_clean(text)).map((m) => m[0]!).toList();

final _codeTranscriptEmpty = RegExp(r'^[\s,.!?;:]*$');
final _codeCharacters = RegExp(r"^[a-z0-9'\s,.!?;:\-]+$");
final _ambiguousCodeBoundary = RegExp(
  r"(^|[^a-z0-9])-|-(?:$|[^a-z0-9])|[0-9][.,][0-9]|(^|[^a-z])'|'(?:$|[^a-z])",
);
final _codeToken = RegExp(r"[a-z]+(?:'[a-z]+)*|[0-9]");

/// Keep each written digit as a separate token, also in runs such as B24.
/// Written separators can aid transcription, but ambiguous numeric groups
/// and unsupported characters must not disappear into a valid code.
String? _normalizeCodeTokens(String heard) {
  final text = _clean(heard).trim();
  if (!_codeCharacters.hasMatch(text) ||
      _ambiguousCodeBoundary.hasMatch(text)) {
    return null;
  }
  final tokens = _codeToken.allMatches(text).map((match) => match[0]!);
  return tokens.isEmpty ? null : tokens.join(' ');
}

final _emailAddress = RegExp(
  r"^(?:(its|it's|it is|my email is|my email address is)\s+)?"
  r"([a-z0-9]+(?:\.[a-z0-9]+)*)\s*@\s*"
  r"([a-z0-9]+(?:\.[a-z0-9]+)+)[.!?]?$",
);

String? _normalizeEmailTokens(String heard) {
  final text = _clean(heard).trim();
  if (!text.contains('@')) return _normalizeCodeTokens(text);
  final address = _emailAddress.firstMatch(text);
  if (address == null) return null;
  final local = address[2]!.split('.').map((group) => group.split('').join(' '));
  final host = address[3]!.split('.');
  return [if (address[1] case final prefix?) prefix, local.join(' dot '),
    'at', host.join(' dot ')].join(' ');
}

// For fixed reading these spellings sound the same. A disputed minimal pair
// such as no / now stays distinct.
String _soundKey(String word) => switch (word) {
  'eye' => 'i',
  'know' => 'no',
  "you're" => 'your',
  _ => word,
};

bool guidedSingleWord(String text) => _words(text).length == 1;

bool _sameWord(String expected, String heard, {required bool isolated}) =>
    expected == heard ||
    (isolated && expected == 'tea' && const {'t', 'tee'}.contains(heard));

/// Per-position transcript evidence only when the alignment is unambiguous.
List<bool?> guidedWordAgreement(String target, String heard) {
  final expected = _words(target).map(_soundKey).toList();
  final actual = _words(heard).map(_soundKey).toList();
  final agreement = List<bool?>.filled(expected.length, null);
  if (actual.isEmpty) return agreement;
  if (expected.length == actual.length) {
    final positions = [
      for (var i = 0; i < expected.length; i++)
        _sameWord(expected[i], actual[i], isolated: expected.length == 1),
    ];
    if (positions.where((matches) => !matches).length <= 1) return positions;
  } else if (expected.length == actual.length + 1) {
    final omissions = [
      for (var i = 0; i < expected.length; i++)
        if (expected.take(i).followedBy(expected.skip(i + 1)).join(' ') ==
            actual.join(' '))
          i,
    ];
    if (omissions.length == 1) {
      return [for (var i = 0; i < expected.length; i++) i != omissions.single];
    }
  }
  return agreement;
}

/// Use acoustic evidence for one disputed word surrounded by a clear sentence.
bool guidedReadingPasses(
  GuidedAnswer answer,
  List<bool?> agreement,
  PronunciationFeedback report, {
  bool allowAcousticOnly = false,
}) {
  if (!report.passed) return false;
  if (answer == GuidedAnswer.matches) return true;
  if (allowAcousticOnly &&
      answer == GuidedAnswer.unclear &&
      agreement.length == 1 &&
      agreement.single == null) {
    return report.confirmsIsolatedWord;
  }
  if (answer != GuidedAnswer.related ||
      agreement.length < 3 ||
      agreement.contains(null) ||
      agreement.where((word) => word == false).length != 1) {
    return false;
  }
  return report.confirmsDisputedWord(agreement.indexOf(false));
}

GuidedAnswer guidedAnswer(
  String target,
  String heard, {
  bool open = false,
  List<String>? frames,
}) {
  if (heard.trim().isEmpty) return GuidedAnswer.unclear;
  if (open) {
    final normalized = _clean(heard)
        .replaceFirst(RegExp(r'^[\s,!.?]+'), '')
        .replaceFirst(RegExp(r'[\s,!.?]+$'), '');
    final content = normalized.replaceFirst(
      RegExp(r'^(?:hi|hello|hey)\b[\s,!.?]*'),
      '',
    );
    if (content.isEmpty) return GuidedAnswer.missingName;
    final options = frames ?? const ["i'm", 'i am', "my name's", 'my name is'];
    final frame = options
        .map(_clean)
        .where((prefix) => content == prefix || content.startsWith('$prefix '))
        .firstOrNull;
    if (frame == null) return GuidedAnswer.offTopic;
    final name = content.substring(frame.length).trim();
    if (name.isEmpty) return GuidedAnswer.missingName;
    final nameWords = RegExp(
      r"[\p{L}]+(?:[-'][\p{L}]+)*",
      unicode: true,
    ).allMatches(name).map((m) => m[0]!).toList();
    const nonNames = {
      'hungry',
      'tired',
      'fine',
      'good',
      'okay',
      'ok',
      'here',
      'there',
      'not',
      'eating',
      'home',
      'sorry',
      'today',
      'called',
      'um',
      'uh',
      'starving',
      'excited',
      'ready',
      'happy',
      'name',
      'a',
      'an',
      'the',
      '我',
      '不知道',
      '没吃饭',
      '今天',
      '饿了',
    };
    return nameWords.isNotEmpty &&
            nameWords.length <= 4 &&
            !nameWords.any(nonNames.contains) &&
            !RegExp(r'\d').hasMatch(name)
        ? GuidedAnswer.matches
        : GuidedAnswer.offTopic;
  }
  if (RegExp(r'\p{Script=Han}', unicode: true).hasMatch(heard)) {
    return GuidedAnswer.unclear;
  }
  final expected = _words(target).map(_soundKey).toList();
  final actual = _words(heard).map(_soundKey).toList();
  if (actual.isEmpty || expected.isEmpty) return GuidedAnswer.offTopic;
  if (expected.join(' ') == actual.join(' ')) return GuidedAnswer.matches;
  if (actual.length == 1 && expected.length == 1) {
    return _sameWord(expected.single, actual.single, isolated: true)
        ? GuidedAnswer.matches
        : GuidedAnswer.related;
  }
  if (expected.any(actual.contains)) return GuidedAnswer.related;
  return GuidedAnswer.offTopic;
}
