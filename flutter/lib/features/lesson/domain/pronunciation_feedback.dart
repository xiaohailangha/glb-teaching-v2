class WordFeedback {
  const WordFeedback(this.word, this.status, this.score, this.phone);
  final String word, status, phone;
  final double score;
  Map<String, Object> toJson() => {
    'word': word,
    'status': status,
    'score': score,
    'phone': phone,
  };
}

class PronunciationFeedback {
  PronunciationFeedback(
    this.target,
    Map result, {
    List<bool?>? transcriptWords,
    bool allowShortWordTolerance = true,
  }) {
    final expected = RegExp(r"[a-z]+(?:'[a-z]+)?")
        .allMatches(target.toLowerCase().replaceAll(RegExp('[‘’]'), "'"))
        .map((m) => m[0]!)
        .toList();
    final rows = (result['Words'] as List? ?? []).whereType<Map>().toList();
    final accuracy = (result['PronAccuracy'] as num?)?.toDouble() ?? -1;
    final completion = (result['PronCompletion'] as num?)?.toDouble() ?? 0;
    var cursor = 0;
    var supportedIsolatedWord = false;
    for (final (position, word) in expected.indexed) {
      Map? row;
      while (cursor < rows.length) {
        final candidate = rows[cursor];
        if (candidate['MatchTag'] == 1) {
          extra = true;
          cursor++;
          continue;
        }
        if (_wordKey(candidate['Word']) == word ||
            _wordKey(candidate['ReferenceWord']) == word) {
          row = candidate;
          cursor++;
        }
        break;
      }
      final score = (row?['PronAccuracy'] as num?)?.toDouble() ?? -1;
      final tag = row?['MatchTag'];
      final threshold =
          expected.length > 1 && const {'a', 'an', 'to'}.contains(word)
          ? 50
          : 65;
      var status = row == null || tag == 2
          ? 'missing'
          : tag == 3
          ? 'wrong'
          : tag != 0 || score < 0
          ? 'uncertain'
          // Reduced function words are evaluated in context. Missing/wrong
          // words still fail; a recognized weak vowel need not be stressed.
          : score < threshold
          ? 'practice'
          : 'good';
      final allPhones = _phones(row);
      // A clearly identified short word has no surrounding context to lift its
      // total score. Require agreement and clean phone alignment at this tier.
      supportedIsolatedWord =
          allowShortWordTolerance &&
          expected.length == 1 &&
          transcriptWords?.firstOrNull == true &&
          tag == 0 &&
          score >= 55 &&
          accuracy >= 62 &&
          _strongPhones(allPhones, 45);
      if (supportedIsolatedWord) status = 'good';
      final phones = allPhones
          .where(
            (p) =>
                p['PronAccuracy'] is num &&
                (p['PronAccuracy'] as num) >= 0 &&
                (p['PronAccuracy'] as num) < 60,
          )
          .toList();
      if (transcriptWords != null && status != 'good') {
        final heard = transcriptWords[position];
        phones.sort(
          (a, b) =>
              (a['PronAccuracy'] as num).compareTo(b['PronAccuracy'] as num),
        );
        final strongPhone =
            phones.isNotEmpty && (phones.first['PronAccuracy'] as num) < 45;
        final linkedStop =
            heard == true &&
            tag == 0 &&
            score >= 45 &&
            cursor < rows.length &&
            position + 1 < expected.length &&
            transcriptWords[position + 1] == true &&
            _unreleasedFinalT(
              row!,
              allPhones,
              rows[cursor],
              expected[position + 1],
            );
        status = switch (status) {
          'practice' when linkedStop => 'good',
          'missing' when heard == false && tag == 2 => 'missing',
          'wrong' when heard == false || heard == true && strongPhone =>
            'wrong',
          'practice' when heard != null && strongPhone => 'practice',
          'practice' when heard == true && expected.length > 1 && score >= 50 =>
            'good',
          _ => 'uncertain',
        };
      }
      if (tag == 0 && score >= 90 && _strongPhones(allPhones, 80)) {
        _strongWords.add(position);
      }
      words.add(
        WordFeedback(
          word,
          status,
          score,
          phones.isEmpty ? '' : phones.first['Phone']?.toString() ?? '',
        ),
      );
    }
    if (rows.skip(cursor).any((r) => r['MatchTag'] == 1)) extra = true;
    reliable = rows.isNotEmpty && accuracy >= 0 && completion >= .3;
    passed =
        reliable &&
        completion >= .98 &&
        (accuracy >= 75 || supportedIsolatedWord) &&
        words.isNotEmpty &&
        words.every((w) => w.status == 'good') &&
        !extra;
    confirmsIsolatedWord =
        expected.length == 1 && accuracy >= 85 && confirmsDisputedWord(0);
  }
  final String target;
  final words = <WordFeedback>[];
  final _strongWords = <int>{};
  bool reliable = false, passed = false, extra = false;
  late final bool confirmsIsolatedWord;
  bool confirmsDisputedWord(int position) =>
      passed && _strongWords.contains(position);
  WordFeedback? get confirmedFocus => words
      .where((w) => const {'wrong', 'missing', 'practice'}.contains(w.status))
      .firstOrNull;
  WordFeedback? get focus {
    for (final w in words) {
      if (w.status != 'good') return w;
    }
    return null;
  }

  String get message {
    if (!reliable) return '这次没听清，不算读错。靠近一点，再试一次。';
    if (passed) return '这句读好了！';
    final w = focus;
    if (w == null) return extra ? '听到多出的声音，我们再读完整句。' : '把整句连起来再试一次。';
    final lead = switch (w.status) {
      'missing' => '没听到 ${w.word}',
      'wrong' => '${w.word} 没有匹配上',
      'uncertain' => '${w.word} 还没听清',
      _ => '${w.word} 需要再练',
    };
    final sound =
        phoneNames[w.phone.replaceAll(RegExp(r'[0-9]'), '').toLowerCase()];
    return '$lead。${sound == null ? '' : '重点听 /$sound/。'}${wordGuide[w.word] ?? '先听示范，留意重音和结尾。'}';
  }
}

List<Map> _phones(Map? word) =>
    (word?['PhoneInfos'] as List? ?? const []).whereType<Map>().toList();

bool _strongPhones(Iterable<Map> phones, int minimum) =>
    phones.isNotEmpty &&
    phones.every((phone) {
      final score = phone['PronAccuracy'];
      final tag = phone['MatchTag'];
      return score is num && score >= minimum && (tag == null || tag == 0);
    });

bool _unreleasedFinalT(Map word, List<Map> phones, Map next, String nextWord) {
  if (phones.length < 2 ||
      phones.last['Phone'] != 't' ||
      !_strongPhones(phones.take(phones.length - 1), 75) ||
      next['MatchTag'] != 0 ||
      _wordKey(next['Word']) != nextWord) {
    return false;
  }
  final first = _phones(next).firstOrNull;
  final end = word['MemEndTime'];
  final onset = next['MemBeginTime'];
  return first != null &&
      const {'p', 'b', 't', 'd', 'k', 'g'}.contains(first['Phone']) &&
      _strongPhones([first], 75) &&
      end is num &&
      onset is num &&
      (onset - end).abs() <= 120;
}

String _wordKey(Object? value) => (value?.toString() ?? '')
    .toLowerCase()
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp(r"[^a-z']"), '');

const wordGuide = <String, String>{
  'green': '/ɡr/ 连起来，结尾 /n/ 不额外加元音。',
  'yellow': '重音在前，结尾 /əʊ/ 自然滑动。',
  'blue': '/b/ 接 /l/，一口气读到 /uː/，只有一个音节。',
  'big': '中间 /ɪ/ 短一些，结尾 /ɡ/ 不额外加元音。',
  'small': '/sm/ 连起来，结尾保留 /l/。',
  'one': '先圆唇发 /w/，结尾是 /n/。',
  'two': '/t/ 后直接接 /uː/，只有一个音节。',
  'three': '舌尖轻触上下齿之间发 /θ/，自然接 /r/ 和 /iː/。',
  'four': '上齿轻触下唇发 /f/，接长元音 /ɔː/。',
  'five': '/aɪ/ 自然滑动，结尾 /v/ 声带振动。',
  'apples': '保留完整苹果的读音，结尾加 /z/，不要多加一个音节。',
  'bananas': '重音仍在中间，结尾加 /z/，不要读成 /s/。',
  'water': '重音在前，/ɔː/ 舒展一些，后面的 /tə/ 轻读。',
  'milk': '/ɪ/ 短一些，结尾 /lk/ 连起来，不额外加元音。',
  'tea': '/t/ 后接 /iː/，只有一个音节。',
  'coffee': '两个音节，重音在前；后面的 fi 轻一些。',
  'some': '结尾 /m/ 合拢双唇；在句子里可以轻读。',
  'please': '/p/ 接 /l/，结尾 /z/ 声带振动，不是 /s/。',
  'thank': '舌尖轻触上下齿之间发 /θ/；结尾 /ŋk/ 连起来。',
  'you': '/j/ 平滑接 /uː/，不要拆成两个音节。',
  'apple': '前面的 /æ/ 嘴张开、舌位靠前；后面 /əl/ 轻读。',
  'banana': '三个音节，中间 /nɑː/ 重读，两端 /ə/ 轻读。',
  'want': '先圆唇发 /w/，结尾保留 /nt/，不要额外加一个元音。',
  'eat': '/iː/ 嘴角展开，结尾 /t/ 短促，不要读成两个音节。',
  'red': '/r/ 舌尖不要碰上腭，/e/ 短一些，结尾是 /d/。',
  'i': '/aɪ/ 从张口滑向较小口形，一口气读完。',
  'a': '独立读 /eɪ/；放回句子时通常轻读 /ə/。',
  'an': '句子中轻读 /ən/，/n/ 自然接到 apple 的开头。',
  'to': '独立读 /tuː/；to eat 连在一起读，不必刻意停顿。',
};

const phoneNames = <String, String>{
  'ae': 'æ',
  'ah': 'ə',
  'ax': 'ə',
  'iy': 'iː',
  'ih': 'ɪ',
  'ay': 'aɪ',
  'ey': 'eɪ',
  'eh': 'e',
  'uw': 'uː',
  'n': 'n',
  'p': 'p',
  't': 't',
  'd': 'd',
  'l': 'l',
  'w': 'w',
  'r': 'r',
  'b': 'b',
};
