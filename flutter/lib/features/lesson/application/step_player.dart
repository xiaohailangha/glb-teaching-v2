import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;

import '../../auth/auth_api.dart';
import '../../../core/avatar/scene/step_audio.dart';
import '../../../core/avatar/scene/teaching_math.dart';
import '../../../core/avatar/scene/phonetic_references.dart';
import '../domain/ipa_units.dart';
import '../domain/ipa_sounds.dart';
import 'lesson_controller.dart';
import 'step_address_prefix.dart';
import 'step_board_state.dart';
import 'trial_feedback_bank.dart';

class StepPlayer {
  StepPlayer({
    required this.avatar,
    required this.api,
    required this.root,
    required this.board,
    StepAudioPlayer? audio,
    http.Client? mediaClient,
    this.feedbackBank,
  }) : _audio = audio ?? StepAudioPlayer(),
       _mediaClient = mediaClient ?? http.Client() {
    _audibility = _audio.playbackStateStream.listen(
      (value) => onPlaybackChanged?.call(value),
    );
  }
  final LessonController avatar;
  final AuthApi api;
  final Uri root;
  final StepBoardState board;
  final StepAudioPlayer _audio;
  final http.Client _mediaClient;
  final TrialFeedbackBank? feedbackBank;
  final _cache = <String, Future<Uint8List>>{};
  final _ready = <String>{};
  final _wantedHashes = <String>{};
  final _phonetics = <String, Map<String, dynamic>>{};
  Future<void>? _preparation;
  bool _prepared = false;
  late final StreamSubscription<bool> _audibility;
  void Function(bool playing)? onPlaybackChanged;
  void Function(Map<String, dynamic> clip)? onClipStarted;
  int _effectEpoch = 0;

  Future<void> playEffect(StepEffect effect) async {
    final epoch = _effectEpoch;
    if (effect == StepEffect.complete) {
      await _warmEffect(effect)
          .timeout(const Duration(milliseconds: 600), onTimeout: () {});
    }
    if (!_closed && epoch == _effectEpoch) await _audio.playEffect(effect);
  }

  Future<void> _warmEffect(StepEffect effect) async {
    final bank = feedbackBank;
    if (bank != null && !_closed) await _prepareEffect(_audio, bank, effect);
  }

  Future<void> get effectsDrained => _audio.effectsDrained;
  void cancelEffects() {
    _effectEpoch++;
    _audio.cancelEffects();
  }

  Future<void> drainOutput() => _audio.drainOutput();

  static Future<void> warmEffects(
    StepAudioPlayer audio,
    TrialFeedbackBank bank,
  ) async {
    // The microphone cue is used first. The other recordings decode in the
    // same context without holding up entry or any classroom playback.
    for (final effect in const [
      StepEffect.micReady,
      StepEffect.pass,
      StepEffect.celebrate,
      StepEffect.softRetry,
    ]) {
      await _prepareEffect(audio, bank, effect);
    }
  }

  static Future<void> _prepareEffect(
    StepAudioPlayer audio,
    TrialFeedbackBank bank,
    StepEffect effect,
  ) async {
    final clip = bank.effects[effect];
    if (clip == null) return;
    try {
      await audio.prepareEffectMedia(
        effect,
        clip['sha256'] as String,
        () => bank.read(clip),
      );
    } catch (_) {
      // Effects are optional when a verified buffer cannot be prepared.
    }
  }

  StepAudioRun? _playback;
  StepPlaybackResult? lastPlaybackResult;
  Future<void>? _releasing;
  Ticker? _clock;
  int _generation = 0;
  int _preparationEpoch = 0;
  bool _closed = false;
  bool lastPlaybackNamed = false;
  bool get prepared => _prepared;
  bool hasClip(Map<String, dynamic> clip) =>
      _prepared && _ready.contains(clip['audio']?['sha256']);
  Map<String, dynamic>? phoneticClip(String symbol) => _phonetics[symbol];
  bool get playing => _playback != null;
  double get seconds => _audio.position.inMicroseconds / 1000000;
  late final double Function() _mouthClock = () => playing ? seconds : -1;

  Future<void> unlock() => _audio.unlockFromGesture();
  void useDuplexSession() => _audio.useDuplexSession();
  void usePlaybackSession() => _audio.usePlaybackSession();

  bool addressReady(StepAddressPrefix prefix) =>
      !_closed && _audio.hasPreparedAddress(prefix.hash);

  Future<void> warmAddress(StepAddressPrefix prefix) async {
    if (_closed || addressReady(prefix)) return;
    try {
      await _audio.prepareMedia(prefix.bytes, prefix.hash);
    } catch (_) {
      // The optional name can be omitted while the public body plays.
    }
  }

  Future<Uint8List> prepareOptionalFeedback(Map<String, dynamic> clip) async {
    final audio = clip['audio'] as Map;
    final bytes = await feedbackBank!.read(audio);
    if (_closed) throw StateError('课程声音已释放');
    await _audio.prepareFeedbackMedia(
      audio['sha256'] as String,
      () async => bytes,
    );
    return bytes;
  }

  Future<void> warmFeedback() async {
    final bank = feedbackBank;
    if (bank == null || _closed) return;
    await bank.warmCore((audio) async {
      if (_closed) return;
      await _audio.prepareFeedbackMedia(
        audio['sha256'] as String,
        () => bank.read(audio),
      );
    });
  }

  Future<void> prepareLesson(
    Map<String, dynamic> lesson, {
    Future<Map<String, dynamic>?>? addressPreparation,
    void Function(Map<String, dynamic>)? onAddressesReady,
  }) => _preparation ??= () async {
    final epoch = ++_preparationEpoch;
    if (_closed) throw StateError('课程声音已释放');
    final audios = <String, Map>{};
    final phonemes = <String>{};
    void collect(dynamic value) {
      if (value is Map) {
        final audio = value['audio'];
        if (audio is Map) audios[audio['sha256'] as String] = audio;
        final ipa = value['ipa'];
        if (ipa is String) {
          phonemes.addAll(
            ipaUnits(ipa)
                .where(
                  (unit) => unit.isSound && ipaSounds.containsKey(unit.text),
                )
                .map((unit) => unit.text),
          );
        }
        for (final nested in value.values) {
          collect(nested);
        }
      } else if (value is List) {
        for (final nested in value) {
          collect(nested);
        }
      }
    }

    final required = Map<String, dynamic>.from(lesson)
      ..remove('addresses')
      ..remove('addressBytes');
    collect(required);
    final commonHashes = <String>{};
    _wantedHashes
      ..clear()
      ..addAll(audios.keys);
    bool acceptsAddresses() =>
        !_closed && !_prepared && epoch == _preparationEpoch;
    Future<void> decodeAddresses(Map addresses) async {
      if (!acceptsAddresses()) return;
      await Future.wait(
        addresses.entries.map((entry) async {
          final hash = entry.key, bytes = entry.value;
          if (hash is! String ||
              bytes is! Uint8List ||
              !_wantedHashes.add(hash)) {
            return;
          }
          try {
            if (sha256.convert(bytes).toString() != hash) return;
            await _audio.prepareMedia(bytes, hash);
            if (!acceptsAddresses()) {
              if (_closed ||
                  !_wantedHashes.contains(hash) ||
                  epoch == _preparationEpoch) {
                _audio.releasePreparedMedia(hash);
              }
              return;
            }
            _cache[hash] = Future.value(bytes);
            _ready.add(hash);
          } catch (_) {
            /* Ordinary feedback remains available. */
          }
        }),
      );
    }

    final cachedAddresses = lesson['addressBytes'];
    if (cachedAddresses is Map) unawaited(decodeAddresses(cachedAddresses));
    final pendingAddresses = addressPreparation == null
        ? null
        : () async {
            try {
              final pack = await addressPreparation;
              if (!acceptsAddresses() || pack == null) return;
              final bytes = pack['bytes'];
              final clips = pack['clips'];
              if (bytes is! Map || clips is! Map) return;
              await decodeAddresses(bytes);
              if (acceptsAddresses()) {
                onAddressesReady?.call(Map<String, dynamic>.from(clips));
              }
            } catch (_) {
              /* Unavailable name packs never fail preparation. */
            }
          }();
    final entries = audios.values.toList();
    var next = 0;
    Future<void> worker() async {
      while (next < entries.length && !_closed) {
        final audio = entries[next++];
        final hash = audio['sha256'] as String;
        final bytes = await _bytes(audio);
        if (_closed) throw StateError('课程声音已释放');
        await _audio.prepareMedia(bytes, hash);
        if (_closed) throw StateError('课程声音已释放');
        _ready.add(hash);
      }
    }

    try {
      await Future.wait(List.generate(6, (_) => worker()));
      await Future.wait(
        phonemes.map((symbol) async {
          final reference = await LocalPhoneticReferences.instance.asset(
            symbol,
          );
          if (_closed) throw StateError('课程声音已释放');
          final hash = reference['sha256'] as String;
          commonHashes.add(hash);
          final bytes = base64Decode(reference['inlineAudio'] as String);
          _cache.putIfAbsent(hash, () => Future.value(bytes));
          await _audio.prepareMedia(bytes, hash);
          if (_closed) throw StateError('课程声音已释放');
          _ready.add(hash);
          _phonetics[symbol] = {
            'audio': {'sha256': hash},
            'visemes': reference['cues'],
            'captionTimeline': [
              [0, '/$symbol/'],
            ],
            'focusTimeline': <List>[],
          };
        }),
      );
      if (_closed) throw StateError('课程声音已释放');
      // Allow a cold nickname pack to finish alongside the mandatory media.
      // The short grace remains in preparation; playback seals the pool.
      if (pendingAddresses != null) {
        await pendingAddresses.timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
      }
      if (_closed) throw StateError('课程声音已释放');
      _prepared = true;
      for (final hash in commonHashes) {
        if (_ready.contains(hash)) _audio.retainSharedMedia(hash);
      }
    } catch (_) {
      ++_preparationEpoch;
      for (final hash in _ready) {
        _audio.releasePreparedMedia(hash);
      }
      _ready.clear();
      _wantedHashes.clear();
      _cache.clear();
      _phonetics.clear();
      _prepared = false;
      _preparation = null;
      rethrow;
    }
  }();

  Future<Uint8List> _bytes(Map audio) {
    final hash = audio['sha256'] as String;
    return _cache.putIfAbsent(hash, () async {
      try {
        if (feedbackBank != null) {
          final bytes = await feedbackBank!.reader.verified(audio);
          if (_closed) throw StateError('课程声音已释放');
          return bytes;
        }
        final url = root.resolve(audio['url'] as String);
        final asset =
            url.origin == root.origin && url.path.startsWith(root.path);
        final address =
            url.origin == root.origin &&
            RegExp(
              r'^/api/auth/guided/address-audio/[a-f0-9]{64}/(?:opening|early|streak|recovery|closing)\.mp3$',
            ).hasMatch(url.path) &&
            !url.hasQuery &&
            !url.hasFragment;
        if (url.userInfo.isNotEmpty || (!asset && !address))
          throw StateError('声音地址无效');
        final response = await _mediaClient
            .get(url)
            .timeout(const Duration(seconds: 25));
        if (_closed) throw StateError('课程声音已释放');
        if (response.statusCode != 200 ||
            response.bodyBytes.length != audio['bytes'] ||
            sha256.convert(response.bodyBytes).toString() != hash) {
          throw StateError('声音校验未完成，请重试');
        }
        if (_closed) throw StateError('课程声音已释放');
        return response.bodyBytes;
      } catch (_) {
        _cache.remove(hash);
        rethrow;
      }
    });
  }

  Future<void> prefetch(List<Map<String, dynamic>> steps, int index) async {
    if (!_prepared) throw StateError('本课声音尚未准备完成');
  }

  Future<bool> play(Map<String, dynamic> step, {double from = 0}) async {
    _stop(preserveEffects: true);
    lastPlaybackNamed = false;
    final generation = _generation;
    final audio = step['audio'];
    var presented = step;
    board.show(presented);
    if (audio is! Map) return true;
    final hash = audio['sha256'] as String;
    final publicFeedback =
        feedbackBank != null && step['publicFeedback'] == true;
    final addressBytes = step['verifiedAddressBytes'] as Uint8List?;
    final feedbackBytes = step['verifiedFeedbackBytes'] as Uint8List?;
    final localWav = step['localPostcardWav'] as Uint8List?;
    if (!_prepared ||
        (!publicFeedback &&
            addressBytes == null &&
            localWav == null &&
            !_ready.contains(hash))) {
      throw StateError('本课声音尚未准备完成');
    }
    final run = _playback = StepAudioRun(
      step['id'] as String? ?? hash,
      generation,
    );
    Future<bool> current(Future<void> action) =>
        Future.any([action.then((_) => true), run.done.then((_) => false)]);
    try {
      bool stillCurrent() =>
          !_closed && generation == _generation && !run.settled;
      if (localWav != null) {
        if (!await current(_audio.setPostcardMedia(localWav, stillCurrent)))
          return false;
      } else if (publicFeedback) {
        final prefix = step['addressPrefix'] as StepAddressPrefix?;
        if (!await current(
          _audio
              .setFeedbackMedia(
                hash,
                feedbackBytes == null
                    ? () => feedbackBank!.read(audio)
                    : () async => feedbackBytes,
                stillCurrent,
                addressHash: prefix?.hash,
                predecoded: feedbackBytes != null,
              )
              .timeout(const Duration(seconds: 4))
              .then((mix) {
                if (mix != null && prefix != null && stillCurrent()) {
                  presented = prefix.applyTo(
                    step,
                    nameSeconds: mix.nameSeconds,
                    bodyStart: mix.bodyStart,
                  );
                }
              }),
        ))
          return false;
      } else if (addressBytes != null) {
        if (!await current(
          _audio
              .setAddressMedia(addressBytes, hash, stillCurrent)
              .timeout(const Duration(seconds: 2)),
        ))
          return false;
      } else {
        final bytes = await _cache[hash]!;
        if (!stillCurrent()) return false;
        if (!await current(
          _audio
              .setVerifiedMedia(bytes, hash)
              .timeout(const Duration(seconds: 2)),
        ))
          return false;
      }
      if (_closed || generation != _generation || run.settled) return false;
      if (step['slowReplay'] == true &&
          !await current(_audio.prepareSlowReplay(stillCurrent)))
        return false;
      if (!stillCurrent()) return false;
      if (!await current(
        _audio
            .seek(Duration(microseconds: (from * 1000000).round()))
            .timeout(const Duration(seconds: 2)),
      ))
        return false;
      if (_closed || generation != _generation || run.settled) return false;
      final playback = _audio.playBound(run.clipId, generation);
      final started = await Future.any([
        playback.started,
        run.done.then((_) => false),
      ]);
      if (_closed || generation != _generation || run.settled) return false;
      if (started) {
        run.markStarted();
        lastPlaybackNamed = !identical(presented, step);
        if (localWav == null) {
          avatar.guidedMouthCues = MouthCue.fromJson(presented['visemes']);
          avatar.guidedTrackClock = _mouthClock;
          avatar.setCurriculumPhase('demonstrate');
          board.updateAudio(presented, seconds);
          _clock = Ticker((_) => board.updateAudio(presented, seconds))
            ..start();
          onClipStarted?.call(step);
        }
      }
      final result = await Future.any([playback.done, run.done]);
      run.finish(result.outcome, result.error);
      lastPlaybackResult = result;
      if (result.error != null) throw result.error!;
      return !_closed &&
          generation == _generation &&
          result.outcome == StepPlaybackOutcome.completed;
    } catch (error) {
      run.finish(StepPlaybackOutcome.failed, error);
      lastPlaybackResult = await run.done;
      rethrow;
    } finally {
      if (generation == _generation) _stop(preserveEffects: true);
    }
  }

  void stop() => _stop();
  void _stop({bool preserveEffects = false}) {
    _generation++;
    _clock?.dispose();
    _clock = null;
    final playback = _playback;
    _playback = null;
    playback?.finish(StepPlaybackOutcome.cancelled);
    if (!preserveEffects) cancelEffects();
    unawaited(_audio.pause());
    if (identical(avatar.guidedTrackClock, _mouthClock)) {
      avatar.guidedTrackClock = null;
      avatar.setCurriculumPhase('listen');
    }
    board.clearAudio();
  }

  void dispose() => unawaited(release());

  /// Course handoff awaits the old pool's release before decoding the next one.
  Future<void> release() => _releasing ??= _release();
  Future<void> _release() async {
    _closed = true;
    ++_preparationEpoch;
    _prepared = false;
    _preparation = null;
    stop();
    await _audibility.cancel();
    _audio.restoreAudioSession();
    _cache.clear();
    _ready.clear();
    _wantedHashes.clear();
    _phonetics.clear();
    _mediaClient.close();
    await _audio.dispose();
  }
}
