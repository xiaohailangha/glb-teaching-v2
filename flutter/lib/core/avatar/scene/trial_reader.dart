import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:record/record.dart';

import 'automatic_reader.dart';
import 'neural_utterance_gate.dart';
import 'speech_client.dart' show pcmToWav;
import 'trial_capture_contract.dart';
import 'trial_capture_platform.dart';
export 'trial_capture_contract.dart' show TrialUtterance, TrialCaptureReceipt;

/// The independent trial uses neural endpointing and one classroom WebSocket.
/// The formal AutomaticReader/LiveTranscript HTTP implementation is untouched.
class TrialReader extends AutomaticReader {
  TrialReader(
    Uri Function(String) endpoint,
    void Function(String, String) onState, {
    void Function(String)? onTranscript,
    Future<void> Function(Uint8List, Future<String>)? onGuidedUtterance,
    this.onTrialUtterance,
    this.onMicLevel,
    void Function()? onSpeechStart,
    bool Function()? acceptsFrame,
    AudioRecorder? audioRecorder,
    TrialNeuralVad Function(NeuralFrame, void Function(String))? vadFactory,
    TrialSpeechTransport Function(
      Uri,
      void Function(Map<String, dynamic>),
      void Function(String),
    )?
    transportFactory,
    DateTime Function()? now,
  }) : _vadFactory = vadFactory,
       _transportFactory = transportFactory,
       _connectionId = (now ?? DateTime.now)().microsecondsSinceEpoch
           .toString(),
       super(
         endpoint,
         onState,
         (_, _) {},
         audioRecorder: audioRecorder ?? createTrialRecorder(),
         onTranscript: onTranscript,
         onGuidedUtterance: onGuidedUtterance,
         onSpeechStart: onSpeechStart,
         acceptsFrame: acceptsFrame,
       );

  final TrialNeuralVad Function(NeuralFrame, void Function(String))?
  _vadFactory;
  final TrialSpeechTransport Function(
    Uri,
    void Function(Map<String, dynamic>),
    void Function(String),
  )?
  _transportFactory;
  final neuralGate = NeuralUtteranceGate();
  final Future<void> Function(TrialUtterance)? onTrialUtterance;
  final void Function(double)? onMicLevel;
  void Function(Uint8List, double)? onWakeFrame;
  int _lastMeterMs = -100;
  String _lessonVersion = '',
      _turnVersion = '',
      _turnLesson = '',
      _turnStep = '';
  String? _serverSessionId, _serverTurnId;
  int _answerGeneration = 0, _turnAnswerGeneration = 0;
  bool _earlyAnswer = false;
  String? get serverSessionId => _serverSessionId;
  void setTrialContext({
    required String lessonVersion,
    required int answerGeneration,
    bool early = false,
  }) {
    _lessonVersion = lessonVersion;
    _answerGeneration = answerGeneration;
    _earlyAnswer = early;
  }

  void setTrialEarly(bool early) => _earlyAnswer = early;
  final _history = NeuralPcmHistory();
  int _submittedSamples = 0, _lastFrameSamples = 0;
  int _historyFloorSample = 0, _onsetAfterSample = 0;
  TrialNeuralVad? _vad;
  TrialSpeechTransport? _transport;
  StreamSubscription<Uint8List>? _microphone;
  Timer? _flushTimer;
  Timer? _healthTimer;
  Timer? _turnReadyTimer;
  final _healthClock = Stopwatch()..start();
  int _lastRawArrivalMs = 0, _lastInferenceArrivalMs = 0;
  int _automaticRecoveries = 0;
  final _reconnectRandom = math.Random();
  Future<void>? _healthRecovery;
  final _network = BytesBuilder(copy: false);
  Future<void>? _startup, _stopping;
  Future<void>? _connectionRecovery;
  int _recoveryEpoch = -1;
  int _lastRearmGeneration = -1, _lastRearmBoundary = -1;
  Future<void>? _foregroundRecovery;
  Completer<String>? _finalTranscript;
  Completer<void>? _captureReceipt;
  Completer<TrialCaptureReceipt>? _sealedReceipt;
  String? lastCaptureId;
  final String _connectionId;
  int _captureEpoch = 0, _sampleGeneration = 0, _turn = 0, _cleanup = 0;
  bool _closed = false, _muted = true, _teacherPlaying = false;
  bool _turnOpen = false, _ready = false, _finishing = false;
  bool _fixed = true;
  bool get _freshInput {
    final device = recorder, now = _healthClock.elapsedMilliseconds;
    return (device is! TrialCaptureHealth ||
            (device as TrialCaptureHealth).captureHealthy) &&
        now - _lastRawArrivalMs <= 2000 &&
        (_submittedSamples <= _lastFrameSamples + 1024 ||
            now - _lastInferenceArrivalMs <= 2000);
  }

  bool get ready => enabled && _transport?.connected == true && _freshInput;
  String _partial = '', _turnId = '', _lesson = '', _step = '';

  @override
  bool get playing => _muted;
  @override
  set playing(bool value) {
    if (_muted == value) return;
    _muted = value;
    if (value) _retireTurn(reason: 'muted');
  }

  void setTeacherPlaying(bool value) {
    if (_teacherPlaying == value) return;
    _teacherPlaying = value;
    // Playback owns the input boundary, even for an already open utterance.
    // Sample fences also reject late Worker results from the teacher's audio.
    _historyFloorSample = _onsetAfterSample = _submittedSamples;
    _history.clear();
    _vad?.protectThrough(_sampleGeneration, _submittedSamples);
    if (value) {
      _retireTurn(reason: 'teacher-start');
    } else {
      _resetNeural();
      _rearmModel('teacher-end');
    }
  }

  void _resetNeural() {
    neuralGate.reset();
    neuralGate.seedHistory(_history.after(_historyFloorSample / 16));
  }

  void _rearmModel(String reason) {
    if (!enabled ||
        _lastRearmGeneration == _sampleGeneration &&
            _lastRearmBoundary == _submittedSamples)
      return;
    _lastRearmGeneration = _sampleGeneration;
    _lastRearmBoundary = _submittedSamples;
    _vad?.rearm(_sampleGeneration, _submittedSamples, reason);
  }

  void _retireTurn({String reason = 'turn-retired'}) {
    _cleanup++;
    _turnReadyTimer?.cancel();
    _turnReadyTimer = null;
    if (_turnOpen || _finishing) {
      try {
        _transport?.control({
          'type': 'cancel',
          'generation': _turn,
          'turnId': _turnId,
        });
      } catch (_) {}
    }
    final finalText = _finalTranscript;
    if (finalText != null && !finalText.isCompleted)
      finalText.complete(_partial);
    _finalTranscript = null;
    final receipt = _captureReceipt;
    if (receipt != null && !receipt.isCompleted) receipt.complete();
    _captureReceipt = null;
    final sealed = _sealedReceipt;
    _sealedReceipt = null;
    if (sealed != null && !sealed.isCompleted)
      sealed.completeError(StateError('本次收音已取消'));
    _serverTurnId = null;
    lastCaptureId = null;
    _turnOpen = _ready = _finishing = false;
    _network.clear();
    _partial = '';
    busy = false;
    _resetNeural();
    _rearmModel(reason);
    onState('speech-end', '');
  }

  @override
  void target(String nextText, String nextKey, {bool recognizeOnly = false}) {
    final identity = nextKey.split(':');
    final valid = identity.length >= 3;
    if (valid && (identity[0] != _lesson || identity[1] != _step)) {
      _historyFloorSample = _submittedSamples;
      _history.clear();
    }
    if (nextText != text || nextKey != key) _retireTurn(reason: 'target');
    text = nextText;
    key = nextKey;
    recognitionOnly = recognizeOnly;
    _fixed = !recognizeOnly;
    if (valid) {
      _lesson = identity[0];
      _step = identity[1];
    }
  }

  @override
  void resumeCapture() {
    _retireTurn(reason: 'listen');
    _muted = false;
    _onsetAfterSample = _submittedSamples;
    unawaited(ensureReady().catchError((Object _) {}));
  }

  @override
  Future<void> start() =>
      _startup ??= _start().whenComplete(() => _startup = null);

  bool get _vadAvailable {
    final vad = _vad;
    return vad is! TrialNeuralVadHealth ||
        (vad as TrialNeuralVadHealth).hasActiveLease;
  }

  /// Repair the socket independently of the resident microphone and VAD.
  Future<void> ensureReady() {
    if (_closed) return Future.error(StateError('收音已结束'));
    if (!_vadAvailable) return start();
    if (enabled && _microphone != null && !_freshInput)
      return resumeFromBackground();
    return enabled && _microphone != null ? _ensureConnection() : start();
  }

  /// Foreground recovery requires newly captured and newly inferred PCM. An
  /// open WebSocket alone cannot establish a working microphone/Worklet.
  Future<void> resumeFromBackground({
    Duration freshnessTimeout = const Duration(seconds: 2),
  }) =>
      _foregroundRecovery ??= _resumeFresh(freshnessTimeout)
          .whenComplete(() => _foregroundRecovery = null);

  Future<void> _resumeFresh(Duration timeout) async {
    _automaticRecoveries = 0;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (enabled && _microphone != null && _vadAvailable) {
        await _ensureConnection();
      } else {
        await start();
      }
      final device = recorder;
      if (device is TrialCaptureHealth) {
        try {
          await (device as TrialCaptureHealth).resumeCaptureDevice().timeout(
            timeout,
          );
        } catch (_) {
          /* The fresh-frame deadline also verifies resume. */
        }
      }
      final epoch = _captureEpoch, boundary = _submittedSamples;
      final elapsed = Stopwatch()..start();
      while (!_closed && epoch == _captureEpoch && elapsed.elapsed < timeout) {
        if (enabled &&
            _submittedSamples > boundary &&
            _lastFrameSamples > boundary &&
            _transport?.connected == true &&
            (device is! TrialCaptureHealth ||
                (device as TrialCaptureHealth).captureHealthy))
          return;
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      if (_closed || epoch != _captureEpoch) throw StateError('本次收音已取消');
      if (attempt == 0) await start();
    }
    const message = '麦克风尚未恢复，请点右箭头重试';
    _fault(message);
    throw StateError(message);
  }

  Future<void> _ensureConnection() {
    if (_closed) return Future.error(StateError('收音已结束'));
    if (_transport?.connected == true) return Future<void>.value();
    // The browser can expose CLOSED/CLOSING before delivering onclose.
    // Retire the previous ASR envelope before opening any replacement socket.
    if (_turnOpen || _finishing || _ready || neuralGate.speaking) {
      _retireTurn(reason: 'connection-lost');
      _transport?.invalidate();
    }
    onState('reconnecting', '正在恢复收音连接…');
    if (_connectionRecovery != null && _recoveryEpoch == _captureEpoch)
      return _connectionRecovery!;
    final epoch = _recoveryEpoch = _captureEpoch;
    late final Future<void> task;
    task = _connectWithRetries(epoch).whenComplete(() {
      if (identical(_connectionRecovery, task)) _connectionRecovery = null;
    });
    return _connectionRecovery = task;
  }

  Future<void> _connectWithRetries(int epoch) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_closed || epoch != _captureEpoch) throw StateError('本次收音已取消');
      if (attempt > 0)
        await Future<void>.delayed(
          Duration(
            milliseconds:
                (attempt == 1 ? 250 : 750) + _reconnectRandom.nextInt(151),
          ),
        );
      if (_closed || epoch != _captureEpoch) throw StateError('本次收音已取消');
      try {
        await _transport!.connect();
        if (_closed || epoch != _captureEpoch) throw StateError('本次收音已取消');
        if (!_transport!.connected) throw StateError('连接尚未恢复');
        if (enabled) onState('listening', '');
        return;
      } catch (_) {
        if (_closed || epoch != _captureEpoch) throw StateError('本次收音已取消');
        _transport?.invalidate();
      }
    }
    const message = '网络连接未恢复，请点右箭头重试';
    if (!_closed && epoch == _captureEpoch) onState('error', message);
    throw StateError(message);
  }

  Future<void> _start() async {
    await stop();
    if (_closed) return;
    final epoch = ++_captureEpoch;
    onState('starting', '正在准备麦克风');
    try {
      final vad = _vad = (_vadFactory ?? createTrialVad)(_frame, (message) {
        if (!_closed && epoch == _captureEpoch) _fault(message);
      });
      final uri = endpoint('/api/auth/guided/live');
      final websocket = uri.replace(
        scheme: uri.scheme == 'https' ? 'wss' : 'ws',
      );
      _transport ??= (_transportFactory ?? createTrialTransport)(
        websocket,
        _event,
        _networkFault,
      );
      await Future.wait([vad.start(), _ensureConnection()]);
      if (_closed || epoch != _captureEpoch) return;
      vad.reset(_sampleGeneration);
      if (!await recorder.hasPermission()) throw StateError('请允许麦克风');
      if (_closed || epoch != _captureEpoch) return;
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: false,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      if (_closed || epoch != _captureEpoch) {
        await recorder.cancel();
        return;
      }
      enabled = true;
      _lastRawArrivalMs = _lastInferenceArrivalMs =
          _healthClock.elapsedMilliseconds;
      _microphone = stream.listen(
        ingestPcm,
        onError: (Object _) {
          if (!_closed && epoch == _captureEpoch) _fault('麦克风中断，请重试');
        },
        onDone: () {
          if (!_closed && epoch == _captureEpoch) _fault('麦克风已暂停，请点右箭头恢复');
        },
      );
      _flushTimer = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => _flush(),
      );
      _healthTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _checkFreshness(),
      );
      onState('listening', '');
    } catch (error) {
      if (!_closed && epoch == _captureEpoch)
        _fault(error is StateError ? error.message.toString() : '收音未能准备好，请重试');
      rethrow;
    }
  }

  void _fault(String message) {
    if (_closed) return;
    enabled = false;
    _retireTurn();
    onState('error', message);
    // A broken Worker or ended track must not keep native capture resources.
    unawaited(stop());
  }

  void _networkFault(String message) {
    if (_closed) return;
    if (message == trialConnectionReplacedMessage ||
        message == trialLoginExpiredMessage) {
      _fault(message);
      return;
    }
    _retireTurn(reason: 'connection-lost');
    _transport?.invalidate();
    // During initial startup, the current connect loop owns its retries.
    if (!enabled) return;
    unawaited(_ensureConnection().catchError((Object _) {}));
  }

  void _checkFreshness() {
    if (_closed || !enabled || _muted || _healthRecovery != null) return;
    final now = _healthClock.elapsedMilliseconds;
    final device = recorder;
    final deviceBad =
        device is TrialCaptureHealth &&
        !(device as TrialCaptureHealth).captureHealthy;
    final pcmStalled = now - _lastRawArrivalMs > 2000;
    final workerStalled =
        _submittedSamples > _lastFrameSamples + 1024 &&
        now - _lastInferenceArrivalMs > 2000;
    // Zero-valued but fresh PCM is ordinary quiet. Only a stopped clock,
    // failed device state or an actual inference backlog permits recovery.
    if (!deviceBad && !pcmStalled && !workerStalled) return;
    if (_automaticRecoveries >= 1) {
      _fault('收音已中断，请点右箭头恢复');
      return;
    }
    _automaticRecoveries++;
    onState('reconnecting', '正在恢复麦克风…');
    _healthRecovery = start()
        .catchError((Object _) {})
        .whenComplete(() => _healthRecovery = null);
  }

  @override
  void ingestPcm(Uint8List bytes) {
    if (_closed || !enabled) return;
    if (bytes.isNotEmpty) {
      _lastRawArrivalMs = _healthClock.elapsedMilliseconds;
      _submittedSamples += bytes.length ~/ 2;
      _vad?.add(bytes, _sampleGeneration);
      final meter = onMicLevel;
      if (meter != null &&
          !_muted &&
          !_teacherPlaying &&
          !busy &&
          acceptsFrame?.call() != false &&
          _lastRawArrivalMs - _lastMeterMs >= 55) {
        _lastMeterMs = _lastRawArrivalMs;
        final pcm = ByteData.sublistView(bytes);
        double sum = 0;
        var count = 0;
        for (var i = 0; i + 1 < bytes.length; i += 8) {
          final value = pcm.getInt16(i, Endian.little) / 32768;
          sum += value * value;
          count++;
        }
        if (count > 0)
          meter(((math.sqrt(sum / count) - .003) * 7).clamp(0.0, 1.0));
      }
    }
  }

  void _frame(
    Uint8List pcm,
    double probability,
    int serial, [
    int? capturedEndSamples,
  ]) {
    if (_closed || !enabled || serial != _sampleGeneration) return;
    final endSample = capturedEndSamples ?? _lastFrameSamples + pcm.length ~/ 2;
    if (endSample <= _lastFrameSamples) return;
    _lastInferenceArrivalMs = _healthClock.elapsedMilliseconds;
    if (_teacherPlaying) {
      _lastFrameSamples = endSample;
      if (_submittedSamples < endSample) _submittedSamples = endSample;
      _historyFloorSample = _submittedSamples;
      _history.clear();
      return;
    }
    final missingSamples = endSample - _lastFrameSamples - pcm.length ~/ 2;
    if (_lastFrameSamples > 0 && missingSamples > 1600) {
      _lastFrameSamples = endSample;
      _historyFloorSample = endSample;
      _history.clear();
      _retireTurn(reason: 'pcm-gap');
      onState('unclear', '声音有些中断，请再说一次');
      return;
    }
    _lastFrameSamples = endSample;
    if (_submittedSamples < endSample) _submittedSamples = endSample;
    final endMs = endSample / 16;
    final usable = NeuralPcmHistory.afterFloor(
      pcm,
      endMs,
      _historyFloorSample / 16,
    );
    if (usable.isEmpty) return;
    if (_muted && !busy) onWakeFrame?.call(usable, probability);
    _history.add(usable, endMs);
    if (_muted || busy || text.isEmpty || acceptsFrame?.call() == false) return;
    if (_transport?.connected != true) {
      unawaited(_ensureConnection().catchError((Object _) {}));
      return;
    }
    // Only samples captured after the listening boundary may start an answer.
    final protected = !neuralGate.speaking && endSample <= _onsetAfterSample;
    final onset = neuralGate.add(usable, protected ? 0 : probability);
    if (onset) {
      onSpeechStart?.call();
      onState('speech-start', '');
      onTranscript?.call('');
      _partial = '';
      _turn++;
      _turnId = '$_connectionId-$_turn';
      _turnOpen = true;
      _ready = false;
      _finalTranscript = Completer<String>();
      _captureReceipt = Completer<void>();
      _turnVersion = _lessonVersion;
      _turnLesson = _lesson;
      _turnStep = _step;
      _turnAnswerGeneration = _answerGeneration;
      if (onTrialUtterance != null) {
        _sealedReceipt = Completer<TrialCaptureReceipt>();
        // Cancellation before endpoint is expected and may have no consumer.
        _sealedReceipt!.future.ignore();
      }
      _network.add(neuralGate.buffered); // Includes the entire 500 ms lead-in.
      final turn = _turn, id = _turnId;
      _turnReadyTimer = Timer(const Duration(seconds: 3), () {
        if (_closed || turn != _turn || id != _turnId || !_turnOpen || _ready)
          return;
        _retireTurn(reason: 'turn-ready-timeout');
        onState('unclear', '收音连接暂时繁忙，请再说一次');
      });
      try {
        _transport!.control({
          'type': 'start',
          'generation': _turn,
          'turnId': _turnId,
          'lessonId': _lesson,
          'stepId': _step,
          if (onTrialUtterance != null) ...{
            'protocol': 2,
            'lessonVersion': _turnVersion,
            'mode': _fixed ? 'repeat' : 'open',
            'answerGeneration': _turnAnswerGeneration,
            'early': _earlyAnswer,
            if (_serverSessionId != null) 'sessionId': _serverSessionId,
          },
        });
      } catch (_) {
        _networkFault('实时收音暂时未连接，请重试');
        return;
      }
    } else if (neuralGate.speaking) {
      _network.add(usable);
    }
    if (_network.length > 128 * 1024) {
      _networkFault('网络暂时繁忙，请重试');
      return;
    }
    if (neuralGate.bufferedBytes > 640000) {
      _historyFloorSample = endSample;
      _history.clear();
      _retireTurn(reason: 'utterance-limit');
      onState('unclear', '这一句有些长，请分一句再说');
      return;
    }
    _finishIfReady();
  }

  void _flush({bool all = false}) {
    if (_closed || !_ready || (!_turnOpen && !_finishing) || _network.isEmpty)
      return;
    final data = _network.takeBytes();
    var offset = 0;
    try {
      while (data.length - offset >= 3200 || all && offset < data.length) {
        final end = (offset + 3200).clamp(0, data.length);
        _transport!.pcm(Uint8List.sublistView(data, offset, end));
        offset = end;
        // Catch up the onset burst once; regular flushes send 100 ms each.
        if (!all) break;
      }
      if (offset < data.length)
        _network.add(Uint8List.sublistView(data, offset));
    } catch (_) {
      _networkFault('网络暂时繁忙，请重试');
    }
  }

  void _event(Map<String, dynamic> event) {
    if (_closed || event['generation'] != _turn || event['turnId'] != _turnId)
      return;
    if (onTrialUtterance != null && (_turnOpen || _finishing)) {
      try {
        if (event['type'] == 'ready') {
          final session = event['sessionId'],
              serverTurn = event['serverTurnId'];
          if (session is! String ||
              serverTurn is! String ||
              !RegExp(r'^[a-f0-9]{48}$').hasMatch(session) ||
              !RegExp(r'^[a-f0-9]{48}$').hasMatch(serverTurn) ||
              _serverSessionId != null && session != _serverSessionId) {
            throw StateError('收音会话未能确认');
          }
          _serverSessionId = session;
          _serverTurnId = serverTurn;
        }
        if ((event['type'] == 'capture' || event['type'] == 'ended') &&
            event['receipt'] is Map) {
          final receipt = TrialCaptureReceipt.fromJson(
            Map<String, dynamic>.from(event['receipt'] as Map),
          );
          if (receipt.sessionId != _serverSessionId ||
              receipt.serverTurnId != _serverTurnId ||
              receipt.lessonVersion != _turnVersion) {
            throw StateError('收音凭据与本题不一致');
          }
          final sealed = _sealedReceipt;
          if (sealed != null && !sealed.isCompleted) sealed.complete(receipt);
        }
      } catch (_) {
        _retireTurn(reason: 'receipt-mismatch');
        onState('unclear', '本次声音未能确认，请重新说一次');
        return;
      }
    }
    if ((_turnOpen || _finishing) && event['captureId'] is String) {
      lastCaptureId = event['captureId'] as String;
      final receipt = _captureReceipt;
      if (receipt != null && !receipt.isCompleted) receipt.complete();
    }
    if (event['type'] == 'ready' && _turnOpen) {
      _turnReadyTimer?.cancel();
      _turnReadyTimer = null;
      _ready = true;
      _flush(all: true);
      _finishIfReady();
    } else if (event['type'] == 'asr' && (_turnOpen || _finishing)) {
      if (event['text'] is String) {
        _partial = event['text'] as String;
        if (!_finishing) onTranscript?.call(_partial);
      }
      if (event['slice_type'] == 2) neuralGate.cloudEnded = true;
      _finishIfReady();
    } else if (event['type'] == 'ended') {
      if (event['text'] is String && (event['text'] as String).isNotEmpty)
        _partial = event['text'] as String;
      final finalText = _finalTranscript;
      if (finalText != null && !finalText.isCompleted)
        finalText.complete(_partial);
    } else if (event['type'] == 'error' && (_turnOpen || _finishing)) {
      _networkFault(event['error'] as String? ?? '实时收音暂时未能确认，请重试');
    }
  }

  void _finishIfReady() {
    if (!_turnOpen ||
        !_ready ||
        _finishing ||
        !neuralGate.ready(fixed: _fixed, target: text, transcript: _partial))
      return;
    unawaited(_finish());
  }

  Future<void> _finish() async {
    final token = ++_cleanup;
    // The protocol2 path uploads PCM only through WebSocket. Avoid even making
    // a PCM copy unless a successful answer requests it for local playback.
    final pcm = onTrialUtterance == null ? neuralGate.buffered : null;
    final recordedBytes = neuralGate.bufferedBytes;
    final meanMicLevel = neuralGate.meanMicLevel;
    final receiptFuture = _sealedReceipt?.future;
    final turnLesson = _turnLesson, turnStep = _turnStep, target = text;
    final answerGeneration = _turnAnswerGeneration;
    final partial = _partial;
    final fast = _fixed && NeuralUtteranceGate.completeTarget(text, partial);
    _finishing = true;
    busy = true;
    _flush(all: true);
    if (_closed || token != _cleanup) return;
    _turnOpen = false;
    onState('speech-end', '');
    lastCaptureTimings = {
      'preRollMs': 500,
      'retainedHistoryMs': NeuralUtteranceGate.preRollBytes ~/ 32,
      'endpointWaitMs': neuralGate.quietMilliseconds.round(),
      'recordedMs': recordedBytes ~/ 32,
      'cloudSentenceEnd': neuralGate.cloudEnded ? 1 : 0,
      'exactTargetEnd': fast ? 1 : 0,
    };
    try {
      _transport!.control({
        'type': 'end',
        'generation': _turn,
        'turnId': _turnId,
      });
      final sealed = onTrialUtterance == null
          ? null
          : await receiptFuture!.timeout(const Duration(seconds: 2));
      if (onTrialUtterance == null)
        await _captureReceipt!.future.timeout(const Duration(seconds: 2));
      if (_closed || token != _cleanup) return;
      if (onTrialUtterance == null && lastCaptureId == null)
        throw StateError('实时声音未能确认');
      // Fixed repeats already have an authenticated PCM receipt. Let server
      // SOE and final ASR run together; its reply supplies authoritative text.
      final captured = _fixed
          ? Future.value(partial)
          : _finalTranscript!.future.timeout(
              const Duration(milliseconds: 3200),
              onTimeout: () => partial,
            );
      if (onTrialUtterance != null) {
        await onTrialUtterance!(
          TrialUtterance(
            receipt: Future.value(sealed!),
            transcript: captured,
            lessonId: turnLesson,
            stepId: turnStep,
            answerGeneration: answerGeneration,
            target: target,
            meanMicLevel: meanMicLevel,
            timings: lastCaptureTimings.cast<String, int>(),
            readLocalPcm: () =>
                !_closed && token == _cleanup ? neuralGate.buffered : null,
          ),
        );
      } else {
        await onGuidedUtterance?.call(pcmToWav(pcm!), captured);
      }
    } catch (_) {
      if (!_closed && token == _cleanup) onState('unclear', '这次暂时没确认，再说一次');
    } finally {
      if (!_closed && token == _cleanup) {
        _finishing = false;
        busy = false;
        _resetNeural();
        _rearmModel('utterance-ended');
      }
    }
  }

  @override
  Future<void> stop() =>
      _stopping ??= _stop().whenComplete(() => _stopping = null);
  Future<void> _stop() async {
    _captureEpoch++;
    if (_transport?.connected != true) _transport?.invalidate();
    _sampleGeneration++;
    _lastRearmGeneration = _lastRearmBoundary = -1;
    _submittedSamples = _lastFrameSamples = 0;
    _historyFloorSample = _onsetAfterSample = 0;
    _history.clear();
    enabled = false;
    _flushTimer?.cancel();
    _flushTimer = null;
    _healthTimer?.cancel();
    _healthTimer = null;
    _retireTurn();
    final subscription = _microphone;
    _microphone = null;
    await subscription?.cancel();
    if (subscription != null) await recorder.cancel();
    final vad = _vad;
    _vad = null;
    await vad?.dispose();
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    await stop();
    await _transport?.dispose();
    _transport = null;
    await recorder.dispose();
    client.close();
  }
}
