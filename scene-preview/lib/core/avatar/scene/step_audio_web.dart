import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:web/web.dart' as web;

import 'step_playback_contract.dart';
import 'step_feedback_splice_web.dart';
import 'step_shared_media_pool.dart';

extension type _StepNavigator(JSObject _) implements JSObject {
  external _StepAudioSession? get audioSession;
}

extension type _StepAudioSession(JSObject _) implements JSObject {
  external String get type;
  external set type(String value);
}

/// One shared classroom playback context with a separate buffer pool per course.
/// Downloads and decoding finish before play.
/// A new lightweight source node reuses a decoded buffer on every navigation.
class StepAudioPlayer {
  StepAudioPlayer() : _context = _retainContext();
  static web.AudioContext? _sharedContext;
  static int _owners = 0;
  static Timer? _idleContextClose;
  static final _sharedMedia = StepSharedMediaPool<web.AudioBuffer>();
  static final _feedbackMedia = StepSharedMediaPool<web.AudioBuffer>(
    maximumEntries: 28,
  );
  static final _feedbackDecoding = <String, Future<web.AudioBuffer>>{};
  static int get feedbackBufferCount => _feedbackMedia.length;
  static int get feedbackBufferBytes => _feedbackMedia.bytes;
  static final _decodeLanes = List<Future<void>>.generate(
    2,
    (_) => Future<void>.value(),
  );
  static int _nextDecodeLane = 0;
  static web.AudioContext _retainContext() {
    _idleContextClose?.cancel();
    _idleContextClose = null;
    if (_sharedContext == null || _sharedContext!.state == 'closed') {
      _sharedMedia.clear();
      _feedbackMedia.clear();
      _feedbackDecoding.clear();
      _sharedContext = web.AudioContext();
    }
    _owners++;
    return _sharedContext!;
  }

  final web.AudioContext _context;
  final _buffers = <String, web.AudioBuffer>{};
  final _decoding = <String, Future<void>>{};
  final _states = StreamController<ProcessingState>.broadcast();
  final _audibility = StreamController<bool>.broadcast();
  final _speechTracks = <web.AudioBufferSourceNode, web.GainNode>{};
  final _effects = <web.OscillatorNode, web.GainNode>{};
  web.AudioBufferSourceNode? _source;
  StepAudioRun? _run;
  Timer? _watchdog;
  Future<void>? _releasing;
  String? _selected, _previousSessionType;
  web.AudioBuffer? _selectedFeedback;
  web.AudioBuffer? get _selectedBuffer =>
      _selectedFeedback ?? _buffers[_selected];
  double _offset = 0, _startedAt = 0;
  int _generation = 0;
  bool _playing = false, _closed = false, _audible = false;
  Stream<bool> get playbackStateStream => _audibility.stream;
  void _setAudible(bool value) {
    if (_audible == value) return;
    _audible = value;
    if (!_audibility.isClosed) _audibility.add(value);
  }

  Future<void> prepareMedia(Uint8List bytes, String hash) =>
      _decoding.putIfAbsent(hash, () async {
        final shared = _sharedMedia.get(hash);
        if (shared != null) {
          if (_closed) throw StateError('课程声音已释放');
          _buffers[hash] = shared;
          return;
        }
        final lane = _nextDecodeLane++ % _decodeLanes.length;
        final ready = _decodeLanes[lane];
        final finished = Completer<void>();
        _decodeLanes[lane] = finished.future;
        try {
          await ready;
          if (_closed) throw StateError('课程声音已释放');
          final buffer = await _context
              .decodeAudioData(Uint8List.fromList(bytes).buffer.toJS)
              .toDart
              .timeout(const Duration(seconds: 12));
          if (_closed) throw StateError('课程声音已释放');
          _buffers[hash] = buffer;
        } catch (_) {
          _decoding.remove(hash);
          rethrow;
        } finally {
          finished.complete();
        }
      });

  Future<web.AudioBuffer> _feedbackBuffer(
    String hash,
    Future<Uint8List> Function() load,
  ) {
    final existing = _feedbackMedia.get(hash);
    if (existing != null) return Future.value(existing);
    return _feedbackDecoding.putIfAbsent(hash, () async {
      try {
        final bytes = await load();
        if (!identical(_context, _sharedContext)) {
          throw StateError('课堂声音已释放');
        }
        final buffer = await _context
            .decodeAudioData(Uint8List.fromList(bytes).buffer.toJS)
            .toDart
            .timeout(const Duration(seconds: 8));
        if (identical(_context, _sharedContext)) {
          _feedbackMedia.put(
            hash,
            buffer,
            buffer.length * buffer.numberOfChannels * 4,
          );
        }
        return buffer;
      } finally {
        if (identical(_context, _sharedContext)) _feedbackDecoding.remove(hash);
      }
    });
  }

  Future<void> prepareFeedbackMedia(
    String hash,
    Future<Uint8List> Function() load,
  ) async {
    await _feedbackBuffer(hash, load);
  }

  bool hasPreparedAddress(String hash) =>
      !_closed && _buffers.containsKey(hash);

  Future<({double nameSeconds, double bodyStart})?> setFeedbackMedia(
    String hash,
    Future<Uint8List> Function() load,
    bool Function() current, {
    String? addressHash,
  }) async {
    final buffer = await _feedbackBuffer(hash, load);
    if (_closed || !current()) return null;
    await pause();
    if (_closed || !current()) return null;
    _selected = hash;
    _selectedFeedback = buffer;
    _offset = 0;
    final address = _buffers[addressHash];
    if (address != null) {
      try {
        final mix = spliceStepFeedbackBuffers(_context, address, buffer);
        _selectedFeedback = mix.buffer;
        return (nameSeconds: mix.nameSeconds, bodyStart: mix.bodyStart);
      } catch (_) {
        // The same reserved public recording is already selected.
      }
    }
    return null;
  }

  Future<void> setAddressMedia(
    Uint8List bytes,
    String hash,
    bool Function() current,
  ) async {
    if (!_buffers.containsKey(hash)) await prepareMedia(bytes, hash);
    if (!_closed && current()) await setVerifiedMedia(bytes, hash);
  }

  Future<void> unlockFromGesture() async {
    if (_closed) return;
    await _context.resume().toDart.timeout(const Duration(milliseconds: 1200));
  }

  void releasePreparedMedia(String hash) {
    _buffers.remove(hash);
    _decoding.remove(hash);
  }

  void retainSharedMedia(String hash) {
    final buffer = _buffers[hash];
    if (buffer != null && !_closed) {
      _sharedMedia.put(
        hash,
        buffer,
        buffer.length * buffer.numberOfChannels * 4,
      );
    }
  }

  Future<void> setVerifiedMedia(Uint8List bytes, String hash) async {
    if (_closed || !_buffers.containsKey(hash)) {
      throw StateError('本课声音尚未准备完成');
    }
    await pause();
    _selected = hash;
    _selectedFeedback = null;
    _offset = 0;
  }

  Duration get position => Duration(
    microseconds:
        ((_playing ? _context.currentTime - _startedAt : _offset) * 1000000)
            .round(),
  );
  Stream<ProcessingState> get processingStateStream => _states.stream;

  Future<void> seek(Duration position) async {
    await pause();
    final length = _selectedBuffer?.duration ?? 0;
    _offset = (position.inMicroseconds / 1000000).clamp(0, length).toDouble();
  }

  StepAudioRun playBound(String clipId, int clipGeneration) {
    final run = StepAudioRun(clipId, clipGeneration);
    _run?.finish(StepPlaybackOutcome.cancelled);
    _run = run;
    final generation = ++_generation;
    unawaited(_startBound(run, generation));
    return run;
  }

  Future<void> play() async {
    final run = playBound(_selected ?? '', _generation + 1);
    if (!await run.started) {
      final result = await run.done;
      if (result.error != null) throw result.error!;
    }
  }

  Future<void> _startBound(StepAudioRun run, int generation) async {
    try {
      if (_closed) throw StateError('课程声音已释放');
      await _context.resume().toDart.timeout(
        const Duration(milliseconds: 1200),
      );
      if (_closed || generation != _generation || run.settled) return;
      if (_context.state != 'running') throw StateError('声音被系统暂停，请点右箭头重试');
      final buffer = _selectedBuffer;
      if (buffer == null) throw StateError('本课声音尚未准备完成');
      final source = _context.createBufferSource()..buffer = buffer;
      final gain = _context.createGain(), now = _context.currentTime;
      gain.gain.setValueAtTime(0, now);
      gain.gain.linearRampToValueAtTime(1, now + .005);
      source.connect(gain);
      gain.connect(_context.destination);
      _speechTracks[source] = gain;
      _source = source;
      _startedAt = _context.currentTime - _offset;
      _playing = true;
      final ended = ((web.Event _) {
        _speechTracks.remove(source);
        source.disconnect();
        gain.disconnect();
        _setAudible(_speechTracks.isNotEmpty);
        if (_closed || generation != _generation || !identical(source, _source))
          return;
        if (!run.hasStarted && _context.currentTime > _startedAt + _offset)
          run.markStarted();
        _offset = buffer.duration;
        _playing = false;
        _source = null;
        _watchdog?.cancel();
        _watchdog = null;
        run.finish(
          run.hasStarted
              ? StepPlaybackOutcome.completed
              : StepPlaybackOutcome.failed,
          run.hasStarted ? null : StateError('声音未开始播放，请点右箭头重试'),
        );
        _states.add(ProcessingState.completed);
      }).toJS;
      source.addEventListener('ended', ended);
      source.start(0, _offset);
      final startedClock = _context.currentTime;
      final startup = Stopwatch()..start();
      while (!run.settled && _context.currentTime <= startedClock + .001) {
        if (_closed || generation != _generation) return;
        if (startup.elapsedMilliseconds >= 800)
          throw StateError('声音未开始播放，请点右箭头重试');
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
      if (run.settled || _closed || generation != _generation) return;
      run.markStarted();
      _setAudible(true);
      final elapsed = Stopwatch()..start();
      final budget = StepPlaybackWatchdog(
        durationSeconds: buffer.duration - _offset,
      );
      var recoveryAttempts = 0, recovering = false;
      _watchdog?.cancel();
      _watchdog = Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (_closed || generation != _generation || run.settled) {
          timer.cancel();
          return;
        }
        final issue = budget.sample(
          elapsedMs: elapsed.elapsedMilliseconds,
          positionSeconds: position.inMicroseconds / 1000000,
          foreground: !web.document.hidden,
          running: _context.state == 'running',
        );
        if (issue == null || recovering) return;
        if (issue == 'stalled' && recoveryAttempts++ == 0) {
          recovering = true;
          unawaited(
            _context
                .resume()
                .toDart
                .timeout(const Duration(milliseconds: 1200))
                .then((_) {
                  budget.recovered();
                })
                .catchError((Object _) {})
                .whenComplete(() => recovering = false),
          );
          return;
        }
        _failRun(run, generation, StateError('声音被系统中断，请点右箭头重试'));
      });
    } catch (error) {
      _failRun(run, generation, error);
    }
  }

  void _failRun(StepAudioRun run, int generation, Object error) {
    if (generation != _generation || run.settled) return;
    run.finish(
      run.hasStarted
          ? StepPlaybackOutcome.interrupted
          : StepPlaybackOutcome.failed,
      error,
    );
    cancelEffects();
    unawaited(pause());
  }

  void _removeSpeech(web.AudioBufferSourceNode source, {bool stop = true}) {
    final gain = _speechTracks.remove(source);
    if (stop) {
      try {
        source.stop();
      } catch (_) {}
    }
    try {
      source.disconnect();
    } catch (_) {}
    try {
      gain?.disconnect();
    } catch (_) {}
  }

  void cancelEffects() {
    for (final entry in _effects.entries.toList()) {
      try {
        entry.key.stop();
      } catch (_) {}
      entry.key.disconnect();
      entry.value.disconnect();
    }
    _effects.clear();
  }

  Future<void> pause() async {
    if (_playing)
      _offset = (_context.currentTime - _startedAt)
          .clamp(0, _selectedBuffer?.duration ?? double.infinity)
          .toDouble();
    _playing = false;
    ++_generation;
    _watchdog?.cancel();
    _watchdog = null;
    _run?.finish(StepPlaybackOutcome.cancelled);
    _run = null;
    final source = _source;
    _source = null;
    // A rapid arrow burst retains at most the immediately previous fade tail.
    for (final old in _speechTracks.keys.toList()) {
      if (!identical(old, source)) _removeSpeech(old);
    }
    if (source != null) {
      final gain = _speechTracks[source];
      if (gain != null) {
        final now = _context.currentTime;
        gain.gain.cancelScheduledValues(now);
        gain.gain.setValueAtTime(gain.gain.value, now);
        gain.gain.linearRampToValueAtTime(0, now + .045);
        try {
          source.stop(now + .045);
        } catch (_) {}
        // A suspended context may never dispatch ended. Reclaim the faded node
        // by wall time too; this does not drive captions or claim completion.
        Timer(const Duration(milliseconds: 55), () {
          if (!identical(source, _source)) {
            _removeSpeech(source);
            _setAudible(_speechTracks.isNotEmpty);
          }
        });
      }
    }
  }

  /// A separate quiet local track mixes with speech without network or TTS.
  void feedbackTone({bool early = false}) {
    if (_closed || _context.state != 'running') return;
    for (var i = 0; i < 2; i++) {
      final oscillator = _context.createOscillator(),
          gain = _context.createGain();
      final start = _context.currentTime + i * .055;
      oscillator.type = 'sine';
      oscillator.frequency.value =
          (early ? 880.0 : 660.0) * (i == 0 ? 1 : 1.25);
      gain.gain.setValueAtTime(0, start);
      gain.gain.linearRampToValueAtTime(.014, start + .012);
      gain.gain.linearRampToValueAtTime(0, start + .105);
      oscillator.connect(gain);
      gain.connect(_context.destination);
      _effects[oscillator] = gain;
      oscillator.addEventListener(
        'ended',
        ((web.Event _) {
          _effects.remove(oscillator);
          oscillator.disconnect();
          gain.disconnect();
        }).toJS,
      );
      oscillator.start(start);
      oscillator.stop(start + .11);
    }
  }

  void useDuplexSession() {
    if (_previousSessionType != null) return;
    try {
      final session = _StepNavigator(web.window.navigator).audioSession;
      if (session == null) return;
      _previousSessionType = session.type;
      session.type = 'play-and-record';
    } catch (_) {}
  }

  void restoreAudioSession() {
    final previous = _previousSessionType;
    _previousSessionType = null;
    if (previous == null) return;
    try {
      final session = _StepNavigator(web.window.navigator).audioSession;
      if (session?.type == 'play-and-record') session!.type = previous;
    } catch (_) {}
  }

  Future<void> dispose() => _releasing ??= _dispose();
  Future<void> _dispose() async {
    if (_closed) return;
    _closed = true;
    await pause();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    for (final entry in _speechTracks.entries.toList()) {
      try {
        entry.key.stop();
      } catch (_) {}
      entry.key.disconnect();
      entry.value.disconnect();
    }
    for (final entry in _effects.entries.toList()) {
      try {
        entry.key.stop();
      } catch (_) {}
      entry.key.disconnect();
      entry.value.disconnect();
    }
    _speechTracks.clear();
    _effects.clear();
    _setAudible(false);
    restoreAudioSession();
    _buffers.clear();
    _decoding.clear();
    _selectedFeedback = null;
    _owners--;
    if (_owners == 0 && identical(_context, _sharedContext)) {
      // Course handoff frees the entire old pool before the next decoder runs,
      // while retaining this small shared context for the synchronous handoff.
      // Leaving the classroom closes it after this finite 500 ms grace period.
      _idleContextClose?.cancel();
      _idleContextClose = Timer(const Duration(milliseconds: 500), () {
        if (_owners != 0 || !identical(_context, _sharedContext)) return;
        _sharedContext = null;
        _sharedMedia.clear();
        _feedbackMedia.clear();
        _feedbackDecoding.clear();
        unawaited(
          _context
              .close()
              .toDart
              .timeout(const Duration(milliseconds: 1200))
              .catchError((Object _) => null),
        );
      });
    }
    await _states.close();
    await _audibility.close();
  }
}
