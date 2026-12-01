import 'dart:math' as math;
import 'dart:typed_data';

import 'guided_pcm_samples.dart';

/// One assessment of the same original recording against a particular reference.
class SpellingContrastAssessment {
  const SpellingContrastAssessment({
    required this.referenceTokens,
    required this.result,
  });

  factory SpellingContrastAssessment.fromReference({
    required String reference,
    required Map result,
  }) {
    final normalized = reference.toLowerCase().replaceAll('’', "'");
    return SpellingContrastAssessment(
      referenceTokens: [
        for (final token in _words.allMatches(normalized)) token[0]!,
      ],
      result: result,
    );
  }

  static final _words = RegExp(r"[a-z0-9]+(?:'[a-z]+)?");

  final List<String> referenceTokens;
  final Map result;
}

enum SpellingContrastVerdict {
  doubleSupported,
  competingWSupported,
  repeatedESupported,
  insufficient;

  bool get allowsRecovery =>
      this == doubleSupported || this == repeatedESupported;
}

/// Acoustic recovery for two explicitly selected English spelling contrasts.
/// The caller also applies the existing anchored transcript recovery rule.
class GuidedSpellingContrast {
  const GuidedSpellingContrast._();

  static const _insufficient = SpellingContrastVerdict.insufficient;
  static const _wordToleranceMs = 10;
  static const _minimumSoundRms = .006;

  /// Compare the terminal tokens DOUBLE E and W E after the same frame.
  /// [positiveVerified] is the existing App raw spelling verdict for [positive]
  /// on this exact WAV. A competing W or missing evidence prevents recovery.
  static SpellingContrastVerdict compareDoubleE({
    required Uint8List wav,
    required SpellingContrastAssessment positive,
    required SpellingContrastAssessment? competing,
    required int doubleIndex,
    required bool positiveVerified,
  }) {
    final pcm = _read16k(wav);
    if (pcm == null || competing == null || doubleIndex < 0)
      return _insufficient;
    final base = _Aligned.read(positive, pcm);
    final rival = _Aligned.read(competing, pcm);
    if (base == null ||
        rival == null ||
        !base.hasCompleteAlignment ||
        !rival.hasCompleteAlignment ||
        base.words.length != doubleIndex + 2 ||
        rival.words.length != doubleIndex + 2) {
      return _insufficient;
    }

    final doubleWord = base.words[doubleIndex];
    final wWord = rival.words[doubleIndex];
    final finalWord = base.words[doubleIndex + 1];
    final rivalFinal = rival.words[doubleIndex + 1];
    if (doubleWord.label != 'double' ||
        wWord.label != 'w' ||
        finalWord.label != 'e' ||
        rivalFinal.label != 'e') {
      return _insufficient;
    }
    for (var i = 0; i < doubleIndex; i++) {
      final a = base.words[i];
      final b = rival.words[i];
      if (a.label != b.label || a.time.overlap(b.time) < .7 * _shorter(a, b)) {
        return _insufficient;
      }
    }

    final e = finalWord.phone('iy');
    final rivalE = rivalFinal.phone('iy');
    if (e == null ||
        rivalE == null ||
        !e.hasSound(85, 80) ||
        !rivalE.hasSound(75, 70) ||
        !e.time.within(finalWord.time, _wordToleranceMs) ||
        !rivalE.time.within(rivalFinal.time, _wordToleranceMs) ||
        e.time.overlap(rivalE.time) < .65 * _shorter(e, rivalE)) {
      return _insufficient;
    }

    final glide = wWord.phone('y');
    final vowel = wWord.phone('uw');
    if (glide == null ||
        vowel == null ||
        !glide.validPhone ||
        !vowel.validPhone ||
        !glide.time.within(wWord.time, _wordToleranceMs) ||
        !vowel.time.within(wWord.time, _wordToleranceMs) ||
        vowel.time.from < glide.time.to - _wordToleranceMs ||
        glide.realMs < 20 ||
        vowel.realMs < 20) {
      return _insufficient;
    }
    if (glide.hasSound(65, 25, .002) &&
        vowel.hasSound(55, 30, .002) &&
        vowel.time.to <= e.time.from + _wordToleranceMs &&
        vowel.time.to <= rivalE.time.from + _wordToleranceMs) {
      return SpellingContrastVerdict.competingWSupported;
    }
    // A high-quality short W must still veto recovery if timings overlap E.
    if (!positiveVerified || vowel.quality > 25 || vowel.realMs > 60) {
      return _insufficient;
    }

    const core = ['d', 'ah', 'b', 'ah', 'l'];
    final phones = doubleWord.phones;
    if (phones.length != core.length) return _insufficient;
    for (var i = 0; i < core.length; i++) {
      final phone = phones[i];
      if (phone.label != core[i] ||
          !phone.time.within(doubleWord.time, _wordToleranceMs) ||
          (i > 0 &&
              phone.time.from < phones[i - 1].time.to - _wordToleranceMs) ||
          (i < core.length - 1 && !phone.hasSound(75, 20))) {
        return _insufficient;
      }
    }
    final closingL = phones.last;
    final linkedToE =
        vowel.time.overlap(e.time) >= 15 &&
        vowel.time.from <= e.time.from + 180 &&
        vowel.time.from >= closingL.time.from - 20;
    return closingL.hasSound(70, 25) || linkedToE
        ? SpellingContrastVerdict.doubleSupported
        : _insufficient;
  }

  /// Compare terminal L E E with the otherwise identical L E reference.
  /// The current E/E boundary from the service can be offset, so the two
  /// aligned vowels must each overlap a separately observed raw energy span.
  static SpellingContrastVerdict compareRepeatedE({
    required Uint8List wav,
    required SpellingContrastAssessment positive,
    required SpellingContrastAssessment? singleE,
    required int firstEIndex,
  }) {
    final pcm = _read16k(wav);
    if (pcm == null || singleE == null || firstEIndex < 1) return _insufficient;
    final base = _Aligned.read(positive, pcm);
    final single = _Aligned.read(singleE, pcm);
    if (base == null ||
        single == null ||
        !single.hasAlignedTokens(allowInsertions: true) ||
        !base.hasCompleteAlignment ||
        base.words.length != firstEIndex + 2 ||
        single.tokens.length != firstEIndex + 1 ||
        single.tokens.last != 'e') {
      return _insufficient;
    }
    for (var i = 0; i < firstEIndex; i++) {
      if (base.tokens[i] != single.tokens[i]) return _insufficient;
    }

    final l = base.words[firstEIndex - 1];
    final firstWord = base.words[firstEIndex];
    final secondWord = base.words[firstEIndex + 1];
    if (l.label != 'l' ||
        !l.quality.isFinite ||
        l.quality < 80 ||
        firstWord.label != 'e' ||
        secondWord.label != 'e' ||
        firstWord.phones.length != 1 ||
        secondWord.phones.length != 1) {
      return _insufficient;
    }
    final first = firstWord.phones.single;
    final second = secondWord.phones.single;
    if (first.label != 'iy' ||
        second.label != 'iy' ||
        !first.hasSound(90, 80) ||
        !second.hasSound(90, 80) ||
        !first.time.within(firstWord.time, _wordToleranceMs) ||
        !second.time.within(secondWord.time, _wordToleranceMs)) {
      return _insufficient;
    }

    final pulses = _Pcm(pcm).energySpans(l.time.to);
    if (pulses.length != 2 ||
        pulses[1].from - pulses[0].to < 45 ||
        !pulses[0].coveredBy(first.time, .75) ||
        !pulses[1].coveredBy(second.time, .75)) {
      return _insufficient;
    }
    final inserted = single.words
        .where((word) => word.tag == 1 && word.rms >= .008 && word.realMs >= 65)
        .toList();
    final matched = single.words.where((w) => w.tag == 0 && w.label == 'e');
    if (inserted.length != 1 ||
        matched.isEmpty ||
        !pulses[0].coveredBy(inserted.single.time, .70) ||
        !pulses[1].coveredBy(matched.last.time, .75)) {
      return _insufficient;
    }
    return SpellingContrastVerdict.repeatedESupported;
  }

  static GuidedPcmSamples? _read16k(Uint8List wav) {
    final samples = GuidedPcmSamples.fromWav(wav, requireWholeSamples: true);
    return samples?.sampleRate == 16000 ? samples : null;
  }

  static double _shorter(_Scored a, _Scored b) => math.min(a.realMs, b.realMs);
}

class _Span {
  const _Span(this.from, this.to);

  final int from;
  final int to;

  int get duration => to - from;

  bool within(_Span outer, int tolerance) =>
      from >= outer.from - tolerance && to <= outer.to + tolerance;

  int overlap(_Span other) =>
      math.max(0, math.min(to, other.to) - math.max(from, other.from));

  bool coveredBy(_Span other, double fraction) =>
      (overlap(other) / duration * 10000).round() >= fraction * 10000;
}

class _Scored {
  _Scored(this.label, this.time, this.quality, GuidedPcmSamples pcm)
    : realMs = pcm.realMilliseconds(time.from, time.to),
      rms = pcm.rms(time.from, time.to);

  final String label;
  final _Span time;
  final double quality;
  final double realMs;
  final double rms;

  bool get validPhone =>
      time.from >= 0 &&
      time.duration > 0 &&
      quality.isFinite &&
      quality >= 0 &&
      quality <= 100;

  bool hasSound(
    double threshold,
    int minimumMs, [
    double minimumRms = GuidedSpellingContrast._minimumSoundRms,
  ]) =>
      validPhone &&
      quality >= threshold &&
      realMs >= minimumMs &&
      rms >= minimumRms;

  static _Span? timeOf(Map raw) {
    final from = raw['MemBeginTime'], to = raw['MemEndTime'];
    return from is int && to is int ? _Span(from, to) : null;
  }

  static double qualityOf(Map raw) {
    final score = raw['PronAccuracy'];
    return score is num ? score.toDouble() : double.nan;
  }
}

class _Word extends _Scored {
  _Word(
    super.label,
    super.time,
    super.quality,
    super.pcm,
    this.spoken,
    this.tag,
    this.phones,
  );

  final String spoken;
  final int tag;
  final List<_Scored> phones;

  _Scored? phone(String label) {
    for (final phone in phones) {
      if (phone.label == label) return phone;
    }
    return null;
  }

  static final _indexedLetter = RegExp(r'_[0-9]+$');

  static _Word? read(Map raw, GuidedPcmSamples pcm) {
    final word = raw['Word'],
        target = raw['ReferenceWord'],
        tag = raw['MatchTag'];
    final time = _Scored.timeOf(raw);
    if (word is! String || target is! String || tag is! int || time == null)
      return null;
    final phones = <_Scored>[];
    final rawPhones = raw['PhoneInfos'];
    if (rawPhones is List) {
      for (final rawPhone in rawPhones) {
        if (rawPhone is! Map || rawPhone['Phone'] is! String) return null;
        final time = _Scored.timeOf(rawPhone);
        if (time == null) return null;
        phones.add(
          _Scored(
            rawPhone['Phone'] as String,
            time,
            _Scored.qualityOf(rawPhone),
            pcm,
          ),
        );
      }
    }
    String normalize(String value) =>
        value.toLowerCase().replaceFirst(_indexedLetter, '');
    return _Word(
      normalize(target),
      time,
      _Scored.qualityOf(raw),
      pcm,
      normalize(word),
      tag,
      phones,
    );
  }
}

class _Aligned {
  const _Aligned(this.tokens, this.words);

  final List<String> tokens;
  final List<_Word> words;

  bool get hasCompleteAlignment => hasAlignedTokens();

  bool hasAlignedTokens({bool allowInsertions = false}) {
    var slot = 0;
    var priorEnd = 0;
    for (final word in words) {
      if (word.time.from < priorEnd || word.time.to <= word.time.from) {
        return false;
      }
      priorEnd = word.time.to;
      if (word.tag == 1 && allowInsertions) continue;
      if (slot >= tokens.length ||
          word.label != tokens[slot] ||
          word.spoken != tokens[slot] ||
          word.tag != 0 ||
          word.realMs < 25 ||
          word.rms < .004) {
        return false;
      }
      slot++;
    }
    return slot == tokens.length;
  }

  static _Aligned? read(
    SpellingContrastAssessment source,
    GuidedPcmSamples pcm,
  ) {
    final words = source.result['Words'];
    if (words is! List) return null;
    final aligned = <_Word>[];
    for (final raw in words) {
      if (raw is! Map) return null;
      final word = _Word.read(raw, pcm);
      if (word == null) return null;
      aligned.add(word);
    }
    return _Aligned(source.referenceTokens, aligned);
  }
}

class _Pcm {
  const _Pcm(this.samples);

  static const _windowMs = 20;
  static const _stepMs = 5;
  static const _joinGapMs = 25;
  static const _minimumPulseMs = 65;
  final GuidedPcmSamples samples;
  List<_Span> energySpans(int after) {
    final trace = <({int at, double rms})>[];
    var peak = 0.0;
    final duration = samples.durationMs;
    for (
      var at = math.max(0, after);
      at + _windowMs <= duration;
      at += _stepMs
    ) {
      final energy = samples.rms(at, at + _windowMs);
      peak = math.max(peak, energy);
      trace.add((at: at, rms: energy));
    }
    final cutoff = math.max(.008, peak * .18);
    final spans = <_Span>[];
    int? first, last;
    void closeSpan() {
      if (first != null &&
          last != null &&
          last + _windowMs - first >= _minimumPulseMs) {
        spans.add(_Span(first, last + _windowMs));
      }
    }

    for (final window in trace) {
      if (window.rms < cutoff) continue;
      if (last == null || window.at - last > _joinGapMs) {
        closeSpan();
        first = window.at;
      }
      last = window.at;
    }
    closeSpan();
    return spans;
  }
}
