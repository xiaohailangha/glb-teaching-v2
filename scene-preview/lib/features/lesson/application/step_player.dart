import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:http/http.dart' as http;

import '../../auth/auth_api.dart';
import '../../../core/avatar/scene/step_audio.dart';
import '../../../core/avatar/scene/teaching_math.dart';
import '../../../core/avatar/scene/phonetic_references.dart';
import '../domain/ipa_units.dart';
import '../domain/ipa_sounds.dart';
import 'lesson_controller.dart';
import 'step_board_state.dart';

class StepPlayer {
  StepPlayer({
    required this.avatar,
    required this.api,
    required this.root,
    required this.board,
    StepAudioPlayer? audio,
    http.Client? mediaClient,
  }) : _audio = audio ?? StepAudioPlayer(),
       _mediaClient = mediaClient ?? http.Client() {
    _ended = _audio.processingStateStream.listen((state) {
      if (state == ProcessingState.completed &&
          _completion?.isCompleted == false) {
        _completion!.complete();
      }
    });
  }
  final LessonController avatar;
  final AuthApi api;
  final Uri root;
  final StepBoardState board;
  final StepAudioPlayer _audio;
  final http.Client _mediaClient;
  final _cache = <String, Future<Uint8List>>{};
  final _ready = <String>{};
  final _phonetics = <String, Map<String, dynamic>>{};
  Future<void>? _preparation;
  bool _prepared = false;
  late final StreamSubscription<ProcessingState> _ended;
  Completer<void>? _completion;
  Ticker? _clock;
  int _generation = 0;
  bool _closed = false;
  bool get prepared => _prepared;
  Map<String, dynamic>? phoneticClip(String symbol) => _phonetics[symbol];
  bool get playing => _completion != null;
  double get seconds => _audio.position.inMicroseconds / 1000000;
  late final double Function() _mouthClock = () => playing ? seconds : -1;

  Future<void> unlock() => _audio.unlockFromGesture();
  void useDuplexSession() => _audio.useDuplexSession();

  Future<void> prepareLesson(Map<String, dynamic> lesson) =>
      _preparation ??= () async {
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
                      (unit) =>
                          unit.isSound && ipaSounds.containsKey(unit.text),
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

        collect(lesson);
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
          _prepared = true;
        } catch (_) {
          _preparation = null;
          rethrow;
        }
      }();

  Future<Uint8List> _bytes(Map audio) {
    final hash = audio['sha256'] as String;
    return _cache.putIfAbsent(hash, () async {
      try {
        final url = root.resolve(audio['url'] as String);
        if (!url.toString().startsWith(root.toString()))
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
    stop();
    final generation = _generation;
    final audio = step['audio'];
    board.show(step);
    if (audio is! Map) return true;
    final hash = audio['sha256'] as String;
    if (!_prepared || !_ready.contains(hash)) throw StateError('本课声音尚未准备完成');
    final bytes = await _cache[hash]!;
    if (_closed || generation != _generation) return false;
    await _audio.setVerifiedMedia(bytes, audio['sha256'] as String);
    if (_closed || generation != _generation) return false;
    await _audio.seek(Duration(microseconds: (from * 1000000).round()));
    if (_closed || generation != _generation) return false;
    final completion = Completer<void>();
    _completion = completion;
    avatar.guidedMouthCues = MouthCue.fromJson(step['visemes']);
    avatar.guidedTrackClock = _mouthClock;
    avatar.setCurriculumPhase('demonstrate');
    _clock = Ticker((_) => board.updateAudio(step, seconds))..start();
    unawaited(
      _audio.play().catchError((Object error) {
        if (!completion.isCompleted) completion.completeError(error);
      }),
    );
    try {
      await completion.future;
      return !_closed && generation == _generation;
    } finally {
      if (generation == _generation) stop();
    }
  }

  void stop() {
    _generation++;
    _clock?.dispose();
    _clock = null;
    final completion = _completion;
    _completion = null;
    if (completion != null && !completion.isCompleted) completion.complete();
    unawaited(_audio.pause());
    if (identical(avatar.guidedTrackClock, _mouthClock)) {
      avatar.guidedTrackClock = null;
      avatar.setCurriculumPhase('listen');
    }
    board.clearAudio();
  }

  void dispose() {
    _closed = true;
    _prepared = false;
    _preparation = null;
    stop();
    unawaited(_ended.cancel());
    _audio.restoreAudioSession();
    unawaited(_audio.dispose());
    _cache.clear();
    _ready.clear();
    _phonetics.clear();
    _mediaClient.close();
  }
}
