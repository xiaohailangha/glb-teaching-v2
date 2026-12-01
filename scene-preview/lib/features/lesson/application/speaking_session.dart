import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../../core/avatar/scene/automatic_reader.dart';
import '../../auth/auth_api.dart';

class SpeakingResult {
  const SpeakingResult({
    required this.passed,
    this.confirmed = false,
    this.hint = '',
    this.replyKey,
    this.deferred = false,
    this.supported = false,
    this.words = const [],
  });
  final bool passed, confirmed, deferred, supported;
  final String hint;
  final String? replyKey;
  final List<Map<String, dynamic>> words;
}

typedef SpeakingReaderFactory = AutomaticReader Function(
  void Function(String, String) onState,
  void Function(String) onTranscript,
  Future<void> Function(Uint8List, Future<String>) onUtterance,
  void Function() onSpeechStart,
  bool Function() acceptsFrame,
);

class SpeakingSession {
  SpeakingSession({
    required this.api,
    required this.onResult,
    this.onInputError,
    SpeakingReaderFactory? readerFactory,
  }) : _readerFactory = readerFactory;
  final AuthApi api;
  final void Function(SpeakingResult) onResult;
  final void Function(String)? onInputError;
  final SpeakingReaderFactory? _readerFactory;
  final transcript = ValueNotifier<String>('');
  final modelAnswer = ValueNotifier<String>('');
  final feedback = ValueNotifier<String>('');
  final wordFeedback = ValueNotifier<List<Map<String, dynamic>>>(const []);
  final active = ValueNotifier<bool>(false);
  final String sessionId = DateTime.now().microsecondsSinceEpoch.toString();
  late final AutomaticReader _reader = _createReader();
  AutomaticReader _createReader() {
    void onTranscript(String text) {
      if (!_closed && active.value) transcript.value = text;
    }

    void onSpeechStart() {
      if (_closed || !active.value) return;
      _hintTimer?.cancel();
      _heard = true;
      feedback.value = '';
    }

    bool acceptsFrame() => !_closed && active.value && !_busy;
    return _readerFactory?.call(
          _state,
          onTranscript,
          _score,
          onSpeechStart,
          acceptsFrame,
        ) ??
        AutomaticReader.classroom(
          (path) => api.origin.resolve(path),
          _state,
          onTranscript: onTranscript,
          onGuidedUtterance: _score,
          onSpeechStart: onSpeechStart,
          acceptsFrame: acceptsFrame,
        );
  }

  Map<String, dynamic>? _practice;
  String _lesson = '', _step = '';
  int _generation = 0, _attempt = 0, _failed = 0;
  bool _closed = false, _early = false, _heard = false, _busy = false;
  bool _supported = false;
  bool _modelSuspended = false;
  bool _captureFault = false;
  Timer? _hintTimer;
  Future<void>? _starting;

  Future<void> _ensureCapture() {
    final pending = _starting;
    if (pending != null) return pending;
    if (_reader.enabled && !_captureFault) return Future<void>.value();
    // One permission request / stream for this classroom. Step changes only
    // replace the target, including while this first startup is still pending.
    return _starting = _reader.start().whenComplete(() => _starting = null);
  }

  void _state(String state, String message) {
    if (_closed) return;
    if (state == 'listening') _captureFault = false;
    if (state == 'error') {
      _captureFault = true;
      if (!active.value) return;
      feedback.value = message;
      _hintTimer?.cancel();
      active.value = false;
      _reader.playing = true;
      onInputError?.call(message);
    }
  }

  Future<void> begin(
    String lesson,
    String step,
    Map<String, dynamic> practice, {
    bool early = false,
  }) async {
    if (_closed) return;
    cancel();
    final generation = _generation;
    _practice = practice;
    _lesson = lesson;
    _step = step;
    _early = early;
    _failed = 0;
    active.value = true;
    final target =
        practice['target'] as String? ??
        (practice['modelAnswers'] as List?)?.firstOrNull as String? ??
        '';
    _reader.target(target, '$lesson:$step:$generation');
    _reader.playing = false;
    _reader.resumeCapture();
    try {
      await _ensureCapture();
    } catch (_) {
      if (!_closed && generation == _generation) {
        _state('error', '请允许麦克风，再重试本段');
      }
      rethrow;
    }
    if (_closed || generation != _generation) return;
    if (!active.value || !_reader.enabled) {
      throw StateError(feedback.value.isEmpty ? '麦克风未能开启' : feedback.value);
    }
    if (!_early) waitForAnswer();
  }

  void waitForAnswer() {
    _early = false;
    if (_closed || !active.value || !_reader.enabled || _busy) return;
    final answers = _practice?['modelAnswers'] as List?;
    if (_practice?['mode'] != 'open' || _heard || answers?.isEmpty != false)
      return;
    _hintTimer?.cancel();
    final generation = _generation;
    _hintTimer = Timer(const Duration(seconds: 2), () {
      if (!_closed && generation == _generation && active.value && !_heard) {
        modelAnswer.value = answers!.first as String;
        _supported = true;
      }
    });
  }

  Future<Map<String, dynamic>> _request(
    String endpoint,
    Map<String, dynamic> data,
  ) async {
    final response = await api.client
        .post(
          api.origin.resolve(endpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(data),
        )
        .timeout(const Duration(seconds: 12));
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200)
      throw StateError(result['error'] ?? '暂时未能确认，请再说一次');
    if (result['attemptId'] != data['attemptId'] ||
        result['sessionId'] != data['sessionId'] ||
        result['generation'] != data['generation']) {
      throw StateError('本次作答未能确认，请再说一次');
    }
    return result;
  }

  Future<void> _score(Uint8List wav, Future<String> captured) async {
    if (_closed || !active.value || _busy) return;
    final generation = _generation, practice = _practice!;
    final wasEarly = _early;
    _busy = true;
    try {
      final heard = await captured.timeout(
        const Duration(seconds: 3),
        onTimeout: () => !_closed && generation == _generation && active.value
            ? transcript.value
            : '',
      );
      if (_closed || generation != _generation || !active.value) return;
      transcript.value = heard;
      _attempt++;
      final identity = {
        'lessonId': _lesson,
        'stepId': _step,
        'sessionId': sessionId,
        'generation': generation,
        'attemptId': '$sessionId-$generation-$_attempt',
      };
      SpeakingResult result;
      if (practice['mode'] == 'open') {
        if (heard.trim().isEmpty) {
          result = const SpeakingResult(passed: false, hint: '这次没听清，再说一次。');
        } else {
          final response = await _request('/api/auth/guided/judge-open', {
            ...identity,
            'studentTranscript': heard,
          });
          result = SpeakingResult(
            passed: response['passed'] == true,
            confirmed: response['confirmed'] == true,
            supported: _supported,
            hint: response['hint'] as String? ?? '',
            replyKey: response['replyKey'] as String?,
          );
        }
      } else {
        final target = practice['target'] as String;
        final response = await _request('/api/auth/guided/step-oral', {
          ...identity,
          'audio': base64Encode(wav),
          'asrTranscript': heard,
        });
        final judgement = response['judgement'] as Map;
        final pass = judgement['passed'] == true;
        final red = (judgement['redWords'] as List? ?? const [])
            .whereType<String>()
            .toSet();
        final redPositions = (response['redPositions'] as List? ?? const [])
            .whereType<int>()
            .toSet();
        final words = RegExp(r"[a-z]+(?:'[a-z]+)?")
            .allMatches(target.toLowerCase().replaceAll(RegExp('[‘’]'), "'"))
            .map((match) => match[0]!)
            .toList();
        final marks = <Map<String, dynamic>>[
          for (final (position, word) in words.indexed)
            if (!pass && red.contains(word) && redPositions.contains(position))
              {'word': word, 'status': 'wrong', 'position': position},
        ];
        result = SpeakingResult(
          passed: pass,
          confirmed:
              judgement['source'] != 'fallback' &&
              judgement['confirmed'] == true,
          hint: judgement['hint'] as String? ?? '',
          words: marks,
        );
      }
      if (_closed || generation != _generation || !active.value) return;
      if (result.passed) {
        active.value = false;
        _hintTimer?.cancel();
        modelAnswer.value = '';
        _reader.playing = true;
        onResult(result);
      } else if (!wasEarly) {
        if (result.confirmed) _failed++;
        feedback.value = result.hint;
        wordFeedback.value = result.words;
        if (_failed >= 4) {
          active.value = false;
          _reader.playing = true;
          _hintTimer?.cancel();
          onResult(
            const SpeakingResult(
              passed: false,
              deferred: true,
              hint: '这一句留到复习，我们继续。',
            ),
          );
        } else {
          onResult(result);
        }
      }
    } catch (_) {
      if (!_closed && generation == _generation && active.value && !wasEarly) {
        feedback.value = '这次暂时没确认，再说一次。';
      }
    } finally {
      if (!_closed && generation == _generation) {
        _busy = false;
        if (active.value) {
          _reader.resumeCapture();
          // A failed utterance during narration must not suppress help forever.
          // Each resumed answer window gets its own silence deadline.
          _heard = false;
          if (!_early) waitForAnswer();
        }
      }
    }
  }

  void cancel() {
    _generation++;
    _hintTimer?.cancel();
    active.value = false;
    _busy = false;
    _heard = false;
    _supported = false;
    _modelSuspended = false;
    _reader.playing = true;
    _reader.target('', 'cancelled:$_generation');
    transcript.value = '';
    modelAnswer.value = '';
    feedback.value = '';
    wordFeedback.value = const [];
  }

  int suspendForModel() {
    if (_closed) return _generation;
    // Retire the scoring callback's cleanup without resetting this practice's
    // confirmed failure count or the correction currently visible on the board.
    final token = ++_generation;
    _modelSuspended = true;
    _hintTimer?.cancel();
    active.value = false;
    _busy = false;
    _reader.playing = true;
    _reader.target('', 'model:$token');
    return token;
  }

  void resumeAfterModel(int token) {
    if (_closed || token != _generation || !_modelSuspended) return;
    _modelSuspended = false;
    final practice = _practice;
    if (practice == null || !_reader.enabled) return;
    final target =
        practice['target'] as String? ??
        (practice['modelAnswers'] as List?)?.firstOrNull as String? ??
        '';
    _reader.target(target, '$_lesson:$_step:$_generation');
    _heard = false;
    active.value = true;
    _reader.resumeCapture();
    if (!_early) waitForAnswer();
  }

  Future<void> pause() async {
    if (_closed) return;
    cancel();
  }

  void dispose() {
    if (_closed) return;
    cancel();
    _closed = true;
    unawaited(_reader.dispose());
    transcript.dispose();
    modelAnswer.dispose();
    feedback.dispose();
    wordFeedback.dispose();
    active.dispose();
  }
}
