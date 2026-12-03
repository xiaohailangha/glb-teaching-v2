import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:snow_speaks/core/avatar/scene/step_audio.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/application/step_board_state.dart';
import 'package:snow_speaks/features/lesson/application/step_player.dart';

class _Audio extends Fake implements StepAudioPlayer {
  final states = StreamController<ProcessingState>.broadcast(sync: true);
  final audibility = StreamController<bool>.broadcast(sync: true);
  @override
  Stream<bool> get playbackStateStream => audibility.stream;
  @override
  void releasePreparedMedia(String hash) => decoded.remove(hash);
  final decodeCalls = <String>[];
  final decoded = <String>{};
  final selected = <String>[];
  final seeks = <Duration>[];
  final decodeBarriers = <String, Completer<void>>{};
  final failDecodeOnce = <String>{};
  int plays = 0, disposals = 0, effectCancellations = 0;
  bool closed = false;
  StepAudioRun? run;
  Completer<void>? startBarrier;
  Object? startError;
  @override
  Duration position = Duration.zero;
  @override
  Stream<ProcessingState> get processingStateStream => states.stream;
  @override
  Future<void> prepareMedia(Uint8List bytes, String hash) async {
    decodeCalls.add(hash);
    expect(sha256.convert(bytes).toString(), hash);
    await decodeBarriers[hash]?.future;
    if (failDecodeOnce.remove(hash))
      throw StateError('Decoder rejected this clip');
    if (!closed) decoded.add(hash);
  }

  @override
  Future<void> setVerifiedMedia(Uint8List bytes, String hash) async {
    if (!decoded.contains(hash))
      throw StateError('Clip was not decoded before playback');
    selected.add(hash);
  }

  @override
  Future<void> seek(Duration value) async {
    position = value;
    seeks.add(value);
  }

  @override
  Future<void> play() async {
    plays++;
    audibility.add(true);
  }

  @override
  StepAudioRun playBound(String clipId, int generation) {
    plays++;
    final next = run = StepAudioRun(clipId, generation);
    unawaited(() async {
      await startBarrier?.future;
      if (next.settled) return;
      if (startError != null) {
        next.finish(StepPlaybackOutcome.failed, startError);
      } else {
        next.markStarted();
        audibility.add(true);
      }
    }());
    return next;
  }

  void finish() {
    run?.finish(StepPlaybackOutcome.completed);
    states.add(ProcessingState.completed);
  }

  @override
  Future<void> pause() async {
    run?.finish(StepPlaybackOutcome.cancelled);
  }

  @override
  Future<void> unlockFromGesture() async {}
  @override
  void useDuplexSession() {}
  @override
  void restoreAudioSession() {}
  @override
  void cancelEffects() => effectCancellations++;
  @override
  Future<void> dispose() async {
    disposals++;
    closed = true;
    decoded.clear();
    await states.close();
    await audibility.close();
  }
}

class _MediaClient extends MockClient {
  _MediaClient(Future<http.Response> Function(http.Request) handler)
    : super(handler);
  int closes = 0;
  @override
  void close() {
    closes++;
    super.close();
  }
}

class _Rig {
  _Rig({bool corrupt = false}) {
    for (final name in ['demo', 'sentence', 'reply', 'word']) {
      final bytes = Uint8List.fromList(name.codeUnits);
      files['/assets/$name.mp3'] = bytes;
      clips[name] = {
        'id': name,
        'board': {'en': name},
        'audio': {
          'url': '$name.mp3',
          'sha256': sha256.convert(bytes).toString(),
          'bytes': bytes.length,
        },
        'visemes': <Map<String, dynamic>>[],
        'captionTimeline': [
          [0, name],
        ],
        'focusTimeline': <List>[],
      };
    }
    lesson = {
      'steps': [clips['demo'], clips['sentence']],
      'replays': {'same-as-demo': clips['demo'], 'word-only': clips['word']},
      'replyClips': {'ok': clips['reply'], 'duplicate-reply': clips['reply']},
    };
    media = _MediaClient((request) async {
      requests.add(request.url.path);
      final bytes = files[request.url.path];
      if (bytes == null) return http.Response('', 404);
      final body = corrupt && request.url.path.endsWith('/demo.mp3')
          ? Uint8List.fromList(List.filled(bytes.length, 0))
          : bytes;
      return http.Response.bytes(body, 200);
    });
    api = AuthApi(
      client: MockClient(
        (_) async => throw StateError('Media must not use the auth client'),
      ),
      origin: Uri.parse('https://example.test'),
    );
    player = StepPlayer(
      avatar: avatar,
      api: api,
      root: Uri.parse('https://example.test/assets/'),
      board: board,
      audio: audio,
      mediaClient: media,
    );
  }
  final audio = _Audio();
  final board = StepBoardState();
  final avatar = LessonController();
  final files = <String, Uint8List>{};
  final clips = <String, Map<String, dynamic>>{};
  final requests = <String>[];
  late final Map<String, dynamic> lesson;
  late final _MediaClient media;
  late final AuthApi api;
  late final StepPlayer player;
  bool _closed = false;
  String hash(String name) => clips[name]!['audio']['sha256'] as String;
  void closePlayer() {
    if (!_closed) {
      _closed = true;
      player.dispose();
    }
  }

  void dispose() {
    closePlayer();
    board.dispose();
    avatar.dispose();
    api.dispose();
  }
}

Future<void> _flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('captions and mouth wait for actual audio start; cancelled startup settles immediately', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    await rig.player.prepareLesson(rig.lesson);
    final start = rig.audio.startBarrier = Completer<void>();
    final playing = rig.player.play(rig.clips['demo']!);
    await _flush();
    expect(rig.avatar.guidedTrackClock, isNull);
    expect(rig.board.caption.value, isEmpty);
    rig.player.stop();
    expect(await playing, isFalse);
    start.complete();
    await _flush();
    expect(rig.avatar.guidedTrackClock, isNull);
    expect(rig.audio.run!.hasStarted, isFalse);
  });

  test(
    'a late ended event belongs to its old clip and cannot finish the new clip',
    () async {
      final rig = _Rig();
      addTearDown(rig.dispose);
      await rig.player.prepareLesson(rig.lesson);
      final first = rig.player.play(rig.clips['demo']!);
      await _flush();
      final old = rig.audio.run!;
      final second = rig.player.play(rig.clips['sentence']!);
      await _flush();
      expect(await first, isFalse);
      var secondEnded = false;
      unawaited(second.then((_) => secondEnded = true));
      old.finish(StepPlaybackOutcome.completed);
      rig.audio.states.add(ProcessingState.completed);
      await _flush();
      expect(secondEnded, isFalse);
      expect(rig.audio.run!.clipId, 'sentence');
      rig.audio.finish();
      expect(await second, isTrue);
    },
  );

  test(
    'failed audio start surfaces retry error without animating a silent clip',
    () async {
      final rig = _Rig();
      addTearDown(rig.dispose);
      await rig.player.prepareLesson(rig.lesson);
      rig.audio.startError = StateError('needs user gesture');
      await expectLater(rig.player.play(rig.clips['demo']!), throwsStateError);
      expect(rig.avatar.guidedTrackClock, isNull);
      expect(rig.board.caption.value, isEmpty);
      expect(
        rig.player.lastPlaybackResult!.outcome,
        StepPlaybackOutcome.failed,
      );
    },
  );

  test(
    'navigation cancels feedback effects; a same-round voice can mix with them',
    () async {
      final rig = _Rig();
      addTearDown(rig.dispose);
      await rig.player.prepareLesson(rig.lesson);
      final voice = rig.player.play(rig.clips['reply']!);
      await _flush();
      expect(rig.audio.effectCancellations, 0);
      rig.player.stop();
      expect(rig.audio.effectCancellations, 1);
      expect(await voice, isFalse);
    },
  );

  test('failed preparation releases its partial decoded pool before an explicit retry', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    rig.audio.failDecodeOnce.add(rig.hash('word'));
    await expectLater(rig.player.prepareLesson(rig.lesson), throwsStateError);
    expect(rig.player.prepared, isFalse);
    expect(rig.audio.decoded, isEmpty);
    await rig.player.prepareLesson(rig.lesson);
    expect(rig.player.prepared, isTrue);
    expect(rig.audio.decoded.length, 4);
  });

  test('optional nickname bytes are local and cannot block mandatory course preparation', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final bytes = Uint8List.fromList('optional nickname'.codeUnits);
    final hash = sha256.convert(bytes).toString();
    final clip = <String, dynamic>{
      'id': 'nickname',
      'board': <String, dynamic>{},
      'audio': {'sha256': hash},
    };
    rig.lesson['addresses'] = {
      'opening': [clip],
    };
    rig.lesson['addressBytes'] = {hash: bytes};
    final blocked = rig.audio.decodeBarriers[hash] = Completer<void>();
    await rig.player.prepareLesson(rig.lesson);
    expect(rig.player.prepared, isTrue);
    expect(rig.player.hasClip(clip), isFalse);
    expect(rig.requests.length, 4);
    blocked.complete();
    await _flush();
    expect(rig.player.hasClip(clip), isFalse);
    expect(rig.audio.decoded, isNot(contains(hash)));
    expect(rig.requests.length, 4);
  });

  test('nickname ready before first speech uses its already verified bytes without a request', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final bytes = Uint8List.fromList('ready nickname'.codeUnits);
    final hash = sha256.convert(bytes).toString();
    final clip = <String, dynamic>{
      'id': 'nickname',
      'board': <String, dynamic>{},
      'audio': {'sha256': hash},
    };
    rig.lesson['addresses'] = {
      'opening': [clip],
    };
    rig.lesson['addressBytes'] = {hash: bytes};
    await rig.player.prepareLesson(rig.lesson);
    expect(rig.player.hasClip(clip), isTrue);
    final played = rig.player.play(clip);
    await _flush();
    rig.audio.finish();
    expect(await played, isTrue);
    expect(rig.requests.length, 4);
    expect(rig.audio.decodeCalls.where((value) => value == hash).length, 1);
  });

  test('a cold nickname pack can finish after ordinary media and decode before play', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final bytes = Uint8List.fromList('opening'.codeUnits);
    final hash = sha256.convert(bytes).toString();
    final clip = <String, dynamic>{
      'id': 'name-opening',
      'board': <String, dynamic>{},
      'audio': {'sha256': hash},
    };
    final ready = Completer<Map<String, dynamic>?>();
    Map<String, dynamic>? selectedClips;
    final preparation = rig.player.prepareLesson(
      rig.lesson,
      addressPreparation: ready.future,
      onAddressesReady: (clips) => selectedClips = clips,
    );
    await _flush();
    expect(rig.audio.decoded, containsAll(rig.clips.keys.map(rig.hash)));
    expect(rig.player.prepared, isFalse);
    ready.complete({
      'bytes': {hash: bytes},
      'clips': {
        'opening': [clip],
      },
    });
    await preparation;
    expect(selectedClips!['opening'], [clip]);
    expect(rig.player.hasClip(clip), isTrue);
    final played = rig.player.play(clip);
    await _flush();
    rig.audio.finish();
    expect(await played, isTrue);
    expect(rig.requests.length, 4);
    expect(rig.audio.decodeCalls.where((value) => value == hash).length, 1);
  });

  test('whole lesson downloads and decodes each unique step, reply and replay exactly once', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    await rig.player.prepareLesson(rig.lesson);
    expect(rig.player.prepared, isTrue);
    expect(rig.requests.toSet(), {
      '/assets/demo.mp3',
      '/assets/sentence.mp3',
      '/assets/reply.mp3',
      '/assets/word.mp3',
    });
    expect(rig.requests.length, 4);
    expect(rig.audio.decodeCalls.toSet(), rig.clips.keys.map(rig.hash).toSet());
    expect(rig.audio.decodeCalls.length, 4);
    await rig.player.prepareLesson(rig.lesson);
    expect(rig.requests.length, 4);
    expect(rig.audio.decodeCalls.length, 4);
  });

  test(
    'all decoding must finish before playback or prefetch can begin',
    () async {
      final rig = _Rig();
      addTearDown(rig.dispose);
      final gate = rig.audio.decodeBarriers[rig.hash('word')] =
          Completer<void>();
      final preparing = rig.player.prepareLesson(rig.lesson);
      await _flush();
      expect(rig.audio.decodeCalls.length, 4);
      expect(rig.audio.decoded.length, 3);
      expect(rig.player.prepared, isFalse);
      await expectLater(rig.player.play(rig.clips['demo']!), throwsStateError);
      await expectLater(
        rig.player.prefetch([rig.clips['demo']!], 0),
        throwsStateError,
      );
      expect(rig.audio.selected, isEmpty);
      expect(rig.audio.plays, 0);
      gate.complete();
      await preparing;
      expect(rig.player.prepared, isTrue);
    },
  );

  test('repeated playback, seeking and word replay remain in memory after preparation', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    await rig.player.prepareLesson(rig.lesson);
    final downloads = rig.requests.length,
        decodes = rig.audio.decodeCalls.length;
    for (var round = 0; round < 3; round++) {
      for (final name in ['demo', 'word', 'reply', 'sentence']) {
        await rig.player.prefetch([rig.clips[name]!], 0);
        final playing = rig.player.play(rig.clips[name]!, from: 0.25);
        await _flush();
        expect(rig.audio.selected.last, rig.hash(name));
        expect(rig.audio.seeks.last, const Duration(milliseconds: 250));
        rig.audio.finish();
        expect(await playing, isTrue);
      }
    }
    expect(rig.audio.plays, 12);
    expect(rig.requests.length, downloads);
    expect(rig.audio.decodeCalls.length, decodes);
    expect(rig.audio.decoded.length, 4);
  });

  test(
    'bad content hash blocks preparation and never reaches the decoder',
    () async {
      final rig = _Rig(corrupt: true);
      addTearDown(rig.dispose);
      await expectLater(rig.player.prepareLesson(rig.lesson), throwsStateError);
      expect(rig.player.prepared, isFalse);
      expect(rig.audio.decodeCalls, isNot(contains(rig.hash('demo'))));
      await expectLater(rig.player.play(rig.clips['word']!), throwsStateError);
      expect(rig.audio.plays, 0);
    },
  );

  test('late decode after leaving cannot refill prepared media or reopen the lesson', () async {
    final rig = _Rig();
    addTearDown(rig.dispose);
    final gate = rig.audio.decodeBarriers[rig.hash('word')] = Completer<void>();
    final preparing = rig.player.prepareLesson(rig.lesson);
    final rejected = expectLater(preparing, throwsStateError);
    await _flush();
    expect(rig.audio.decodeCalls.length, 4);
    rig.closePlayer();
    gate.complete();
    await rejected;
    await _flush();
    expect(rig.player.prepared, isFalse);
    expect(rig.audio.decoded, isEmpty);
    expect(rig.audio.disposals, 1);
    expect(rig.media.closes, 1);
    final decodes = rig.audio.decodeCalls.length,
        downloads = rig.requests.length;
    await expectLater(rig.player.prepareLesson(rig.lesson), throwsStateError);
    await expectLater(rig.player.play(rig.clips['word']!), throwsStateError);
    expect(rig.audio.decodeCalls.length, decodes);
    expect(rig.requests.length, downloads);
  });
}
