import 'dart:typed_data';
import 'dart:async';

import 'package:just_audio/just_audio.dart' show ProcessingState;

import 'speech_player_native.dart';
import 'step_playback_contract.dart';

class StepAudioPlayer {
  final _player = SpeechPlayer();
  StepAudioRun? _run;
  StreamSubscription<ProcessingState>? _completion;
  Timer? _watchdog;
  int _generation = 0;
  bool _closed = false;
  Future<void>? _releasing;
  final _audibility = StreamController<bool>.broadcast();
  Stream<bool> get playbackStateStream => _audibility.stream;
  Future<void> prepareMedia(Uint8List bytes, String hash) async {
    // The native player retains verified files. Web uses decoded AudioBuffers.
  }
  Future<void> prepareFeedbackMedia(
    String hash,
    Future<Uint8List> Function() load,
  ) async {}
  bool hasPreparedAddress(String hash) => false;
  Future<({double nameSeconds, double bodyStart})?> setFeedbackMedia(
    String hash,
    Future<Uint8List> Function() load,
    bool Function() current, {
    String? addressHash,
    bool predecoded = false,
  }) async {
    final bytes = await load();
    if (!_closed && current()) await setVerifiedMedia(bytes, hash);
    return null;
  }

  Future<void> setPostcardMedia(Uint8List wav, bool Function() current) async {
    if (!_closed && current()) {
      await _player.setSpeed(1);
      if (!_closed && current()) await _player.setInMemoryWav(wav);
    }
  }

  Future<void> setAddressMedia(
    Uint8List bytes,
    String hash,
    bool Function() current,
  ) async {
    if (!_closed && current()) await setVerifiedMedia(bytes, hash);
  }

  Stream<ProcessingState> get processingStateStream =>
      _player.processingStateStream;
  Duration get position => _player.position;
  Future<void> unlockFromGesture() => _player.unlockFromGesture();
  Future<void> setVerifiedMedia(Uint8List bytes, String hash) async {
    await _player.setSpeed(1);
    await _player.setVerifiedMedia(bytes, hash);
  }

  Future<void> prepareSlowReplay(bool Function() current) async {
    if (!_closed && current()) await _player.setSpeed(.75);
  }

  Future<void> seek(Duration position) => _player.seek(position);
  Future<void> play() async {
    final run = playBound('native', _generation + 1);
    if (!await run.started) {
      final result = await run.done;
      if (result.error != null) throw result.error!;
    }
  }

  StepAudioRun playBound(String clipId, int clipGeneration) {
    _run?.finish(StepPlaybackOutcome.cancelled);
    final run = _run = StepAudioRun(clipId, clipGeneration);
    final generation = ++_generation;
    unawaited(() async {
      try {
        await _completion?.cancel();
        if (_closed || generation != _generation) return;
        _completion = _player.processingStateStream.listen((state) {
          if (state == ProcessingState.completed && generation == _generation) {
            run.markStarted();
            run.finish(StepPlaybackOutcome.completed);
            _watchdog?.cancel();
            if (!_audibility.isClosed) _audibility.add(false);
          }
        });
        final from = _player.position;
        unawaited(
          _player.play().catchError((Object error) {
            if (generation == _generation)
              run.finish(StepPlaybackOutcome.failed, error);
          }),
        );
        final startup = Stopwatch()..start();
        while (!run.settled && _player.position <= from) {
          if (_closed || generation != _generation) return;
          if (startup.elapsedMilliseconds >= 2000)
            throw StateError('声音未开始播放，请重试本段');
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
        if (run.settled || _closed || generation != _generation) return;
        run.markStarted();
        _audibility.add(true);
        final elapsed = Stopwatch()..start();
        final budget = StepPlaybackWatchdog(
          durationSeconds:
              ((_player.duration ?? const Duration(seconds: 30)) - from)
                  .inMicroseconds /
              1000000,
        );
        _watchdog = Timer.periodic(const Duration(milliseconds: 100), (timer) {
          if (_closed || generation != _generation || run.settled) {
            timer.cancel();
            return;
          }
          if (budget.sample(
                elapsedMs: elapsed.elapsedMilliseconds,
                positionSeconds: _player.position.inMicroseconds / 1000000,
                foreground: true,
                running: _player.playing,
              ) !=
              null) {
            run.finish(
              StepPlaybackOutcome.interrupted,
              StateError('声音被系统中断，请重试本段'),
            );
            unawaited(pause());
          }
        });
      } catch (error) {
        if (generation == _generation)
          run.finish(StepPlaybackOutcome.failed, error);
      }
    }());
    return run;
  }

  Future<void> pause() async {
    final generation = ++_generation;
    _run?.finish(StepPlaybackOutcome.cancelled);
    _run = null;
    _watchdog?.cancel();
    _watchdog = null;
    await _completion?.cancel();
    _completion = null;
    if (generation != _generation) return;
    await _player.pause();
    if (!_audibility.isClosed) _audibility.add(false);
  }

  Future<void> prepareEffectMedia(
    StepEffect effect,
    String hash,
    Future<Uint8List> Function() load,
  ) async {}
  Future<void> playEffect(StepEffect effect) async {}
  void cancelEffects() {}
  Future<void> get effectsDrained async {}
  Future<void> drainOutput() async {}
  void releasePreparedMedia(String hash) {}
  void retainSharedMedia(String hash) {}
  void useDuplexSession() => _player.useDuplexSession();
  void usePlaybackSession() {}
  void restoreAudioSession() => _player.restoreAudioSession();
  Future<void> dispose() => _releasing ??= _dispose();
  Future<void> _dispose() async {
    _closed = true;
    await pause();
    await _player.dispose();
    await _audibility.close();
  }
}
