import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import '../../../core/avatar/scene/trial_capture_contract.dart';
import '../../../core/avatar/scene/trial_capture_platform.dart';

/// A local consumer of the classroom's existing VAD and PCM lease.
class TrialWakeListener {
  TrialWakeListener({
    required this.origin,
    required this.client,
    required this.onEgg,
    required this.manualOnly,
    bool enabled = true,
    DateTime Function()? clock,
  }) : _enabled = enabled,
       _clock = clock ?? DateTime.now;

  final Uri origin;
  final http.Client client;
  final void Function(String) onEgg;
  final bool manualOnly;
  final DateTime Function() _clock;
  final _pcm = BytesBuilder();
  static const _minBytes = 19200, _maxBytes = 128000, _tailBytes = 14400;
  int _lastVoice = 0, _epoch = 0;
  bool _enabled, _paused = false, _teacher = false, _held = false;
  bool _waitForSilence = false;
  int _overflowSilence = 0;
  DateTime? _resume, _retryAt;
  Completer<void>? _abort;

  void setEnabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (!value) _discardPending();
  }

  void setPaused(bool value) {
    if (_paused == value) return;
    _paused = value;
    if (value) _discardPending();
  }

  void setTeacherPlaying(bool value) {
    if (_teacher == value) return;
    _teacher = value;
    if (value) {
      clear();
      _held = false;
    } else {
      _resume = _clock().add(const Duration(milliseconds: 300));
    }
  }

  bool get _canListen =>
      _enabled &&
      !_paused &&
      !_teacher &&
      _abort == null &&
      !(_resume?.isAfter(_clock()) ?? false) &&
      !(_retryAt?.isAfter(_clock()) ?? false);

  bool beginHold() {
    if (!manualOnly || !_canListen) return false;
    clear();
    return _held = true;
  }

  void endHold({required bool submit}) {
    if (!_held) return;
    _held = false;
    if (submit && _canListen) {
      _finish();
    } else {
      clear();
    }
  }

  void clear() {
    _pcm.clear();
    _lastVoice = 0;
    _waitForSilence = false;
    _overflowSilence = 0;
  }

  void add(Uint8List bytes, double speechProbability) {
    if (!_canListen || (manualOnly && !_held) || bytes.isEmpty) return;
    final voiced = speechProbability >= .55;
    if (_waitForSilence) {
      _overflowSilence = voiced ? 0 : _overflowSilence + bytes.length;
      if (!manualOnly && _overflowSilence >= _tailBytes) clear();
      return;
    }
    if (_pcm.isEmpty && !voiced) return;
    final nextSize = _pcm.length + bytes.length;
    if ((voiced && nextSize > _maxBytes) ||
        nextSize > _maxBytes + _tailBytes + bytes.length) {
      clear();
      _waitForSilence = true;
      return;
    }
    _pcm.add(bytes);
    if (voiced) _lastVoice = _pcm.length;
    if (!manualOnly && _pcm.length - _lastVoice >= _tailBytes) _finish();
  }

  void _finish() {
    if (_lastVoice < _minBytes || _waitForSilence) {
      clear();
      return;
    }
    final all = _pcm.takeBytes();
    final speech = Uint8List.sublistView(all, 0, _lastVoice);
    clear();
    unawaited(_submit(speech));
  }

  Future<void> _submit(Uint8List pcm) async {
    final epoch = _epoch;
    final abort = _abort = Completer<void>();
    final request =
        http.AbortableRequest(
            'POST',
            origin.resolve('/api/auth/guided/trial-wake'),
            abortTrigger: abort.future,
          )
          ..headers['Content-Type'] = 'application/octet-stream'
          ..bodyBytes = pcm;
    try {
      final response = await http.Response.fromStream(
        await client.send(request),
      ).timeout(const Duration(seconds: 4));
      if (epoch != _epoch) return;
      if (response.statusCode == 429) {
        final seconds =
            int.tryParse(response.headers['retry-after'] ?? '') ?? 60;
        _retryAt = _clock().add(Duration(seconds: seconds.clamp(1, 60)));
      }
      if (response.statusCode != 200) return;
      final body = jsonDecode(response.body);
      final egg = body is Map ? body['egg'] : null;
      if (egg is String) onEgg(egg);
    } catch (_) {
      // Wake loss is optional and is independent of the current answer.
    } finally {
      if (!abort.isCompleted) abort.complete();
      if (identical(_abort, abort)) _abort = null;
    }
  }

  void _discardPending() {
    _epoch++;
    _held = false;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    clear();
  }

  void dispose() => setPaused(true);
}

/// Captures only the welcome wake stream. No scoring turn or classroom socket.
class TrialWakeCapture {
  TrialWakeCapture(
    this.listener, {
    AudioRecorder? recorder,
    TrialNeuralVad Function(NeuralFrame, void Function(String))? vadFactory,
  }) : _recorder = recorder ?? createTrialRecorder(),
       _vadFactory = vadFactory ?? createTrialVad;

  final TrialWakeListener listener;
  final AudioRecorder _recorder;
  final TrialNeuralVad Function(NeuralFrame, void Function(String)) _vadFactory;
  TrialNeuralVad? _vad;
  StreamSubscription<Uint8List>? _pcm;
  Future<void>? _starting, _release;
  bool _closed = false;

  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    try {
      final vad = _vad = _vadFactory((pcm, probability, generation, [end]) {
        if (!_closed && generation == 0) listener.add(pcm, probability);
      }, (_) => unawaited(release()));
      await vad.start();
      if (_closed || !await _recorder.hasPermission() || _closed) return;
      vad.reset(0);
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: false,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      if (_closed) return;
      _pcm = stream.listen(
        (pcm) {
          if (!_closed) vad.add(pcm, 0);
        },
        onError: (Object _) => unawaited(release()),
        onDone: () => unawaited(release()),
      );
    } catch (_) {
      // Denied or interrupted wake capture leaves the welcome page usable.
      unawaited(release());
    }
  }

  Future<void> release() {
    if (_release case final active?) return active;
    _closed = true;
    listener.dispose();
    return _release = Future.wait<void>([
      _pcm?.cancel() ?? Future<void>.value(),
      _recorder.dispose(),
      _vad?.dispose() ?? Future<void>.value(),
    ]).then<void>((_) {}, onError: (Object _) {});
  }
}
