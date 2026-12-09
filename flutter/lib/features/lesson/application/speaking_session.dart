import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/avatar/scene/automatic_reader.dart';
import '../../../core/avatar/scene/trial_reader.dart';
import '../../../core/avatar/scene/trial_capture_contract.dart';
import '../../auth/auth_api.dart';
import 'trial_atmosphere.dart';
import 'trial_voice_postcard.dart';

class SpeakingResult {
  const SpeakingResult({
    required this.passed,
    this.confirmed = false,
    this.hint = '',
    this.replyKey,
    this.deferred = false,
    this.supported = false,
    this.words = const [],
    this.transcript = '',
    this.early = false,
    this.snowEasterEgg = false,
    this.comfortEasterEgg = false,
    this.magicEasterEgg,
    this.lessonId,
    this.stepId,
    this.attemptId,
    this.postcard,
    this.meanMicLevel = 0,
  });
  final bool passed, confirmed, deferred, supported;
  final String hint;
  final String? replyKey;
  final List<Map<String, dynamic>> words;
  final String transcript;
  final bool early;
  final bool snowEasterEgg, comfortEasterEgg;
  final String? magicEasterEgg;
  final String? lessonId, stepId, attemptId;
  final TrialVoicePostcard? postcard;
  final double meanMicLevel;
}

typedef SpeakingReaderFactory = AutomaticReader Function(
  void Function(String, String) onState,
  void Function(String) onTranscript,
  Future<void> Function(Uint8List, Future<String>) onUtterance,
  void Function() onSpeechStart,
  bool Function() acceptsFrame,
);

typedef SpeakingTrialReaderFactory = AutomaticReader Function(
  void Function(String, String) onState,
  void Function(String) onTranscript,
  Future<void> Function(TrialUtterance) onUtterance,
  void Function() onSpeechStart,
  bool Function() acceptsFrame,
);

class _SpeakingRequestException extends StateError {
  _SpeakingRequestException(super.message, this.status, this.code);
  final int status;
  final String code;
}

class SpeakingSession {
  SpeakingSession({
    required this.api,
    required this.onResult,
    this.onInputError,
    this.lessonVersion = '',
    this.retryText,
    this.enableSnowEasterEgg = false,
    SpeakingReaderFactory? readerFactory,
    SpeakingTrialReaderFactory? trialReaderFactory,
  }) : _readerFactory = readerFactory,
       _trialReaderFactory = trialReaderFactory;
  final AuthApi api;
  final void Function(SpeakingResult) onResult;
  final void Function(String)? onInputError;
  final SpeakingReaderFactory? _readerFactory;
  final SpeakingTrialReaderFactory? _trialReaderFactory;
  final String lessonVersion;
  final String? Function(String category)? retryText;
  final bool enableSnowEasterEgg;
  String _retryText(String category) =>
      retryText?.call(category) ??
      (category == 'unclear' ? '这句请再说一遍。' : '再说一遍，我确认一下。');
  String? _trialSessionId;
  String? get trialSessionId =>
      _trialSessionId ??
      (_reader is TrialReader ? _reader.serverSessionId : null);
  final transcript = ValueNotifier<String>('');
  final modelAnswer = ValueNotifier<String>('');
  final feedback = ValueNotifier<String>('');
  final wordFeedback = ValueNotifier<List<Map<String, dynamic>>>(const []);
  final active = ValueNotifier<bool>(false);
  final voiceDetected = ValueNotifier<bool>(false);
  final micLevel = ValueNotifier<double>(0);
  ValueNotifier<bool> get voiceActivity => voiceDetected;
  final String sessionId = DateTime.now().microsecondsSinceEpoch.toString();
  late final AutomaticReader _reader = _createReader();
  AutomaticReader _createReader() {
    void onTranscript(String text) {
      if (!_closed && active.value) transcript.value = text;
    }

    void onSpeechStart() {
      if (_closed || !active.value) return;
      if (_practice?['mode'] != 'open') _hintTimer?.cancel();
      _utteranceEarly = _early;
      voiceDetected.value = true;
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
        _trialReaderFactory?.call(
          _state,
          onTranscript,
          _scoreReceipt,
          onSpeechStart,
          acceptsFrame,
        ) ??
        TrialReader(
          (path) => api.origin.resolve(path),
          _state,
          onTranscript: onTranscript,
          onTrialUtterance: _scoreReceipt,
          onSpeechStart: onSpeechStart,
          acceptsFrame: acceptsFrame,
          onMicLevel: (level) => micLevel.value = level,
        );
  }

  Map<String, dynamic>? _practice;
  String _lesson = '', _step = '';
  int _generation = 0, _attempt = 0, _failed = 0;
  bool _closed = false, _early = false, _busy = false;
  bool _supported = false;
  bool? _utteranceEarly;
  bool _modelSuspended = false;
  bool _captureFault = false;
  bool _answerDesired = false;
  Timer? _hintTimer;
  Future<void>? _starting;
  bool _paused = false, _submitted = false, _pauseRetainedScore = false;
  bool get canIdleNudge =>
      !_closed &&
      _answerDesired &&
      active.value &&
      !_busy &&
      !_modelSuspended &&
      !_paused &&
      !voiceDetected.value &&
      _inputReady;
  Completer<void>? _pauseRelease;
  Future<void>? _release;

  void _targetReader(
    String target,
    String lesson,
    String step,
    int generation, {
    required bool recognizeOnly,
  }) {
    final reader = _reader;
    if (reader is TrialReader) {
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(lessonVersion))
        throw StateError('课程版本未能确认，请重新选课');
      reader.setTrialContext(
        lessonVersion: lessonVersion,
        answerGeneration: generation,
        early: _early,
      );
    }
    reader.target(
      target,
      '$lesson:$step:$generation',
      recognizeOnly: recognizeOnly,
    );
  }

  bool _currentScore(int generation) =>
      !_closed &&
      generation == _generation &&
      (active.value || _pauseRetainedScore);

  Future<void> _waitWhilePaused(int generation) async {
    while (!_closed && generation == _generation && _paused) {
      await _pauseRelease?.future;
    }
  }

  Future<void> _ensureCapture() {
    final pending = _starting;
    if (pending != null) return pending;
    final reader = _reader;
    if (reader is TrialReader) {
      return _starting = reader.ensureReady().whenComplete(
        () => _starting = null,
      );
    }
    if (reader.enabled && !_captureFault) return Future<void>.value();
    // One permission request / stream for this classroom. Step changes only
    // replace the target, including while this first startup is still pending.
    return _starting = _reader.start().whenComplete(() => _starting = null);
  }

  /// Warm the local neural worker and resident microphone during course preload.
  Future<void> prepareCapture() => _ensureCapture();

  void setWakeFrameListener(void Function(Uint8List, double)? listener) {
    final reader = _reader;
    if (reader is TrialReader) reader.onWakeFrame = listener;
  }

  bool get wakeCaptureAvailable =>
      !_closed && !active.value && _reader is TrialReader && _reader.enabled;

  /// Use the actual playback boundary, including its short fade-out tail.
  void setTeacherPlaying(bool playing) {
    if (playing && !_closed) micLevel.value = 0;
    final reader = _reader;
    if (reader is TrialReader) reader.setTeacherPlaying(playing);
  }

  void _state(String state, String message) {
    if (_closed) return;
    if (state == 'speech-end') voiceDetected.value = false;
    if (state == 'unclear' && active.value && !_early) {
      feedback.value = message;
      onResult(
        SpeakingResult(
          passed: false,
          hint: message,
          transcript: transcript.value,
        ),
      );
    }
    if (state == 'reconnecting' || state == 'starting') {
      if (_answerDesired && !_modelSuspended && !_paused) {
        voiceDetected.value = false;
        active.value = false;
        _hintTimer?.cancel();
        feedback.value = message;
      }
    }
    if (state == 'listening') {
      _captureFault = false;
      if (_answerDesired && !_modelSuspended && !_paused) feedback.value = '';
      if (_answerDesired &&
          !_modelSuspended &&
          !_paused &&
          !_busy &&
          _inputReady) {
        active.value = true;
        if (!_early) waitForAnswer();
      }
    }
    if (state == 'error') {
      voiceDetected.value = false;
      _captureFault = true;
      final wanted = _answerDesired;
      _answerDesired = false;
      feedback.value = message;
      _hintTimer?.cancel();
      active.value = false;
      _reader.playing = true;
      if (wanted && !_modelSuspended) onInputError?.call(message);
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
    _answerDesired = true;
    active.value = true;
    final target =
        practice['target'] as String? ??
        (practice['modelAnswers'] as List?)?.firstOrNull as String? ??
        '';
    _targetReader(
      target,
      lesson,
      step,
      generation,
      recognizeOnly: practice['mode'] == 'open',
    );
    _reader.playing = false;
    _reader.resumeCapture();
    try {
      await _ensureCapture();
    } catch (error) {
      if (!_closed && generation == _generation) {
        _state(
          'error',
          feedback.value.isNotEmpty
              ? feedback.value
              : error is StateError
              ? error.message.toString()
              : '收音暂时未能恢复，请重试本段',
        );
      }
      rethrow;
    }
    if (_closed || generation != _generation) return;
    if (!active.value || !_reader.enabled) {
      throw StateError(feedback.value.isEmpty ? '麦克风未能开启' : feedback.value);
    }
    if (!_early) waitForAnswer();
  }

  bool get _inputReady =>
      _reader is TrialReader ? _reader.ready : _reader.enabled;

  void waitForAnswer() {
    _early = false;
    final reader = _reader;
    if (reader is TrialReader) reader.setTrialEarly(false);
    if (_closed || _paused || !active.value || !_reader.enabled) return;
    final answers = _practice?['modelAnswers'] as List?;
    if (_practice?['mode'] != 'open' ||
        answers?.isEmpty != false ||
        modelAnswer.value.isNotEmpty ||
        _hintTimer?.isActive == true)
      return;
    _hintTimer?.cancel();
    final generation = _generation;
    _hintTimer = Timer(const Duration(seconds: 2), () {
      if (!_closed && generation == _generation && active.value) {
        showModelAnswer();
      }
    });
  }

  void showModelAnswer() {
    final answers = _practice?['modelAnswers'] as List?;
    if (_closed || _practice?['mode'] != 'open' || answers?.isNotEmpty != true)
      return;
    _supported = true;
    _hintTimer?.cancel();
    modelAnswer.value = answers!.first as String;
  }

  Future<Map<String, dynamic>> _request(
    String endpoint,
    Map<String, dynamic> data,
  ) async {
    final body = jsonEncode(data);
    Future<http.Response> post() => api.client
        .post(
          api.origin.resolve(endpoint),
          headers: {'Content-Type': 'application/json'},
          body: body,
        )
        .timeout(const Duration(seconds: 12));
    http.Response response;
    try {
      response = await post();
    } on http.ClientException {
      if (data['protocol'] != 2) rethrow;
      if (_closed || data['generation'] != _generation) rethrow;
      // Only a transport failure retries. The immutable body keeps the same
      // receipt and attempt so a lost response cannot charge assessment twice.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (_closed || data['generation'] != _generation)
        throw StateError('本次作答已取消');
      response = await post();
    }
    final result =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200)
      throw _SpeakingRequestException(
        result['error'] ?? '暂时未能确认，请再说一次',
        response.statusCode,
        result['code'] as String? ?? 'TRIAL_UNAVAILABLE',
      );
    if (result['attemptId'] != data['attemptId'] ||
        result['sessionId'] != data['sessionId'] ||
        result['generation'] != data['generation']) {
      throw StateError('本次作答未能确认，请再说一次');
    }
    return result;
  }

  Future<void> _score(Uint8List wav, Future<String> captured) =>
      _scoreAttempt(wav: wav, captured: captured);

  Future<void> _scoreReceipt(TrialUtterance utterance) =>
      _scoreAttempt(utterance: utterance);

  Future<void> _scoreAttempt({
    Uint8List? wav,
    Future<String>? captured,
    TrialUtterance? utterance,
  }) async {
    if (_closed || !active.value || _busy) return;
    if (utterance != null &&
        (utterance.lessonId != _lesson ||
            utterance.stepId != _step ||
            utterance.answerGeneration != _generation))
      return;
    final generation = _generation, practice = _practice!;
    final meanMicLevel = utterance?.meanMicLevel ?? 0.0;
    // Credit barge-in at real VAD onset, even if the teacher finishes before
    // the learner's utterance ends or cloud assessment returns.
    final wasEarly = _utteranceEarly ?? _early;
    _utteranceEarly = null;
    _busy = true;
    _submitted = false;
    voiceDetected.value = false;
    try {
      final receipt = utterance == null
          ? null
          : await utterance.receipt.timeout(const Duration(seconds: 4));
      if (receipt != null && receipt.lessonVersion != lessonVersion)
        throw StateError('本次录音版本未能确认，请重新说一次');
      if (!_currentScore(generation)) return;
      if (receipt != null) _trialSessionId = receipt.sessionId;
      final heard = receipt != null
          ? transcript.value
          : await captured!.timeout(
              const Duration(seconds: 3),
              onTimeout: () =>
                  !_closed && generation == _generation && active.value
                  ? transcript.value
                  : '',
            );
      if (!_currentScore(generation)) return;
      transcript.value = heard;
      _attempt++;
      final identity = {
        'lessonId': _lesson,
        'stepId': _step,
        'sessionId': receipt?.sessionId ?? sessionId,
        'generation': generation,
        'attemptId':
            '${enableSnowEasterEgg ? 'magic-' : ''}$sessionId-$generation-$_attempt',
      };
      if (receipt != null)
        identity.addAll({
          'protocol': 2,
          'lessonVersion': lessonVersion,
          'serverTurnId': receipt.serverTurnId,
          'captureId': receipt.captureId,
          'supported': _supported,
          if (enableSnowEasterEgg) ...{
            'snowEasterEgg': true,
            'comfortEasterEgg': true,
          },
        });
      final resultIdentity = (
        lesson: _lesson,
        step: _step,
        attempt: identity['attemptId'] as String,
      );
      Future<bool> handleEasterEgg(Map<String, dynamic> response) async {
        final egg = response['easterEgg'];
        final atmosphere = TrialWeather.modeForEasterEgg(egg);
        final magic = (atmosphere != null && egg != 'snow') || egg == 'cheers';
        if (!enableSnowEasterEgg ||
            receipt == null ||
            !(magic || egg == 'snow' || egg == 'comfort')) {
          return false;
        }
        await _waitWhilePaused(generation);
        if (_currentScore(generation)) {
          transcript.value = '';
          onResult(
            SpeakingResult(
              passed: false,
              snowEasterEgg: egg == 'snow',
              comfortEasterEgg: egg == 'comfort',
              magicEasterEgg: magic ? egg as String : null,
              lessonId: resultIdentity.lesson,
              stepId: resultIdentity.step,
              attemptId: resultIdentity.attempt,
            ),
          );
        }
        return true;
      }

      TrialVoicePostcard? postcard(String text, double score) {
        if (text.trim().isEmpty) return null;
        final pcm = utterance?.readLocalPcm?.call();
        final cropped = pcm == null
            ? (wav == null
                  ? null
                  : TrialVoicePostcard.trimCapture(wav, wav: true))
            : TrialVoicePostcard.trimCapture(pcm);
        return cropped == null
            ? null
            : TrialVoicePostcard(cropped, text.trim(), score);
      }

      SpeakingResult result;
      if (practice['mode'] == 'open') {
        if (receipt == null && heard.trim().isEmpty) {
          result = SpeakingResult(passed: false, hint: _retryText('unclear'));
        } else {
          _submitted = true;
          final response = await _request('/api/auth/guided/judge-open', {
            ...identity,
            if (receipt == null) 'studentTranscript': heard,
          });
          if (await handleEasterEgg(response)) return;
          final finalTranscript =
              response['asrTranscript'] as String? ??
              (receipt == null ? heard : '');
          final pass =
              response['passed'] == true &&
              (receipt == null || response['confirmed'] == true);
          final replyKey = response['replyKey'] as String?;
          if (receipt != null &&
              replyKey != null &&
              !(practice['replyKeys'] as List? ?? []).contains(replyKey))
            throw StateError('本次回应未能确认，请再说一次');
          if (!_currentScore(generation)) return;
          transcript.value = finalTranscript;
          if (!pass && response['showModelAnswer'] == true) {
            showModelAnswer();
          }
          result = SpeakingResult(
            passed: pass,
            confirmed: response['confirmed'] == true,
            supported: _supported,
            hint: response['hint'] as String? ?? '',
            replyKey: replyKey,
            meanMicLevel: meanMicLevel,
            transcript: finalTranscript,
            postcard: pass
                ? postcard(
                    finalTranscript,
                    TrialVoicePostcard.openScore(
                      response,
                      clearAsr: receipt?.asrStatus == 'final',
                    ),
                  )
                : null,
            early: pass && wasEarly,
            lessonId: resultIdentity.lesson,
            stepId: resultIdentity.step,
            attemptId: resultIdentity.attempt,
          );
        }
      } else {
        final target = practice['target'] as String;
        _submitted = true;
        final response = await _request('/api/auth/guided/step-oral', {
          ...identity,
          if (receipt == null) ...{
            'audio': base64Encode(wav!),
            'asrTranscript': heard,
          },
        });
        if (await handleEasterEgg(response)) return;
        if (!_currentScore(generation)) return;
        final finalTranscript =
            response['asrTranscript'] as String? ??
            (receipt == null ? heard : '');
        transcript.value = finalTranscript;
        final judgement = response['judgement'] as Map;
        final pass =
            judgement['passed'] == true &&
            (receipt == null || judgement['confirmed'] == true);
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
          meanMicLevel: meanMicLevel,
          transcript: finalTranscript,
          postcard: pass
              ? postcard(target, TrialVoicePostcard.repeatScore(response) ?? 80)
              : null,
          early: pass && wasEarly,
          lessonId: resultIdentity.lesson,
          stepId: resultIdentity.step,
          attemptId: resultIdentity.attempt,
        );
      }
      await _waitWhilePaused(generation);
      if (!_currentScore(generation)) return;
      if (result.passed) {
        _answerDesired = false;
        active.value = false;
        _hintTimer?.cancel();
        modelAnswer.value = '';
        _reader.playing = true;
        onResult(result);
      } else if (!_early) {
        if (result.confirmed) _failed++;
        feedback.value = result.hint;
        wordFeedback.value = result.words;
        if (_failed >= 4) {
          _answerDesired = false;
          active.value = false;
          _reader.playing = true;
          _hintTimer?.cancel();
          onResult(
            SpeakingResult(
              passed: false,
              deferred: true,
              hint: '这一句留到复习，我们继续。',
              transcript: result.transcript,
              lessonId: resultIdentity.lesson,
              stepId: resultIdentity.step,
              attemptId: resultIdentity.attempt,
            ),
          );
        } else {
          onResult(result);
        }
      }
    } catch (error) {
      await _waitWhilePaused(generation);
      if (_currentScore(generation) && !_early) {
        feedback.value =
            error is _SpeakingRequestException &&
                [401, 409, 410, 429].contains(error.status)
            ? error.message.toString()
            : _retryText(
                transcript.value.trim().isEmpty ? 'unclear' : 'uncertain',
              );
        onResult(
          SpeakingResult(
            passed: false,
            hint: feedback.value,
            transcript: transcript.value,
            lessonId: _lesson,
            stepId: _step,
            attemptId: '$sessionId-$generation-$_attempt',
          ),
        );
      }
    } finally {
      if (!_closed && generation == _generation) {
        _busy = false;
        _submitted = false;
        _pauseRetainedScore = false;
        if (_answerDesired && !_modelSuspended && !_paused && _inputReady)
          active.value = true;
        if (active.value) {
          _reader.playing = false;
          _reader.resumeCapture();
          // A failed utterance during narration must not suppress help forever.
          // Each resumed answer window gets its own silence deadline.
          _utteranceEarly = null;
          if (!_early) waitForAnswer();
        }
      }
    }
  }

  void cancel() {
    _generation++;
    _hintTimer?.cancel();
    active.value = false;
    micLevel.value = 0;
    _answerDesired = false;
    voiceDetected.value = false;
    _busy = false;
    _utteranceEarly = null;
    _supported = false;
    _modelSuspended = false;
    _submitted = _pauseRetainedScore = _paused = false;
    final paused = _pauseRelease;
    _pauseRelease = null;
    if (paused != null && !paused.isCompleted) paused.complete();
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
    _answerDesired = false;
    _utteranceEarly = null;
    _hintTimer?.cancel();
    active.value = false;
    micLevel.value = 0;
    voiceDetected.value = false;
    _busy = false;
    _reader.playing = true;
    _reader.target('', 'model:$token');
    return token;
  }

  Future<void> resumeAfterModel(int token) async {
    if (_closed || token != _generation || !_modelSuspended) return;
    _modelSuspended = false;
    final practice = _practice;
    if (practice == null) return;
    final target =
        practice['target'] as String? ??
        (practice['modelAnswers'] as List?)?.firstOrNull as String? ??
        '';
    _targetReader(
      target,
      _lesson,
      _step,
      _generation,
      recognizeOnly: practice['mode'] == 'open',
    );
    _utteranceEarly = null;
    _answerDesired = true;
    active.value = false;
    _reader.resumeCapture();
    try {
      await _ensureCapture();
      if (_closed || token != _generation) return;
      if (!_inputReady) throw StateError('收音连接尚未恢复，请点右箭头重试');
      _captureFault = false;
      feedback.value = '';
      active.value = true;
      if (!_early) waitForAnswer();
    } catch (error) {
      if (_closed || token != _generation) return;
      _answerDesired = false;
      active.value = false;
      final message = feedback.value.isNotEmpty
          ? feedback.value
          : error is StateError
          ? error.message.toString()
          : '收音未恢复，请点右箭头重试';
      feedback.value = message;
      throw StateError(message);
    }
  }

  Future<void> pause() async {
    if (_closed || _paused) return;
    _paused = true;
    _pauseRelease = Completer<void>();
    _hintTimer?.cancel();
    active.value = false;
    micLevel.value = 0;
    voiceDetected.value = false;
    _reader.playing = true;
    if (_submitted && _busy) {
      // A submitted judgement belongs to this question and survives a dialog.
      _pauseRetainedScore = true;
    } else if (_answerDesired && !_modelSuspended) {
      // The interrupted, unsubmitted recording must not submit its tail later.
      _generation++;
      _busy = false;
      _utteranceEarly = null;
      _reader.target('', 'pause:$_generation');
    }
  }

  Future<void> resume() async {
    if (_closed || !_paused) return;
    if (_answerDesired && !_modelSuspended) {
      await _ensureCapture();
      if (_closed || !_paused) return;
      if (!_inputReady) throw StateError('收音尚未恢复，请重试本段');
      if (!_pauseRetainedScore) {
        final practice = _practice;
        if (practice != null) {
          final target =
              practice['target'] as String? ??
              (practice['modelAnswers'] as List?)?.firstOrNull as String? ??
              '';
          _targetReader(
            target,
            _lesson,
            _step,
            _generation,
            recognizeOnly: practice['mode'] == 'open',
          );
          _reader.playing = false;
          _reader.resumeCapture();
        }
      }
      active.value = !_busy;
    }
    _paused = false;
    final paused = _pauseRelease;
    _pauseRelease = null;
    if (paused != null && !paused.isCompleted) paused.complete();
    if (_answerDesired && !_modelSuspended && !_busy && !_early)
      waitForAnswer();
  }

  Future<void> releaseCapture() => _reader.stop();

  Future<void> resumeCaptureAfterBackground() async {
    final reader = _reader;
    if (reader is TrialReader) {
      await reader.resumeFromBackground();
    } else {
      await _ensureCapture();
    }
  }

  Future<void> release() => _release ??= () async {
    if (_closed) return;
    cancel();
    _closed = true;
    await _reader.dispose();
    transcript.dispose();
    modelAnswer.dispose();
    feedback.dispose();
    wordFeedback.dispose();
    active.dispose();
    voiceDetected.dispose();
    micLevel.dispose();
  }();

  void dispose() {
    unawaited(release());
  }
}
