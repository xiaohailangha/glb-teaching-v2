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
  final decodeCalls = <String>[];
  final decoded = <String>{};
  final selected = <String>[];
  final seeks = <Duration>[];
  final decodeBarriers = <String, Completer<void>>{};
  int plays = 0, disposals = 0;
  bool closed = false;
  @override
  Duration position = Duration.zero;
  @override
  Stream<ProcessingState> get processingStateStream => states.stream;
  @override
  Future<void> prepareMedia(Uint8List bytes, String hash) async {
    decodeCalls.add(hash);
    expect(sha256.convert(bytes).toString(), hash);
    await decodeBarriers[hash]?.future;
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
  }

  void finish() => states.add(ProcessingState.completed);
  @override
  Future<void> pause() async {}
  @override
  Future<void> unlockFromGesture() async {}
  @override
  void useDuplexSession() {}
  @override
  void restoreAudioSession() {}
  @override
  Future<void> dispose() async {
    disposals++;
    closed = true;
    decoded.clear();
    await states.close();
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
