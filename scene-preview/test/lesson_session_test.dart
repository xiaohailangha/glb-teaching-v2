import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/application/lesson_session.dart';
import 'package:snow_speaks/features/lesson/application/speaking_session.dart';
import 'package:snow_speaks/features/lesson/application/step_player.dart';

class _Play {
  _Play(this.id, this.from, this.step);
  final String id;
  final double from;
  final Map<String, dynamic> step;
  final completed = Completer<bool>();
  void finish([bool value = true]) {
    if (!completed.isCompleted) completed.complete(value);
  }
}

class _Player extends Fake implements StepPlayer {
  final plays = <_Play>[];
  final cached = <Map<String, dynamic>>[];
  int stopped = 0, preparations = 0;
  bool disposed = false;
  Completer<void>? preparationBarrier;
  @override
  bool prepared = false;
  @override
  double seconds = 0;
  @override
  Future<void> unlock() async {}
  @override
  void useDuplexSession() {}
  @override
  Future<void> prefetch(List<Map<String, dynamic>> steps, int index) async {}
  @override
  Future<void> prepareLesson(Map<String, dynamic> lesson) async {
    preparations++;
    await preparationBarrier?.future;
    if (disposed) return;
    cached.addAll(
      (lesson['replays'] as Map).values.cast<Map<String, dynamic>>(),
    );
    prepared = true;
  }

  @override
  Future<bool> play(Map<String, dynamic> step, {double from = 0}) {
    final value = _Play(step['id'] as String, from, step);
    plays.add(value);
    return value.completed.future;
  }

  // Intentionally permit late completion after stop to exercise the actual
  // LessonSession generation guard rather than relying on the player double.
  @override
  void stop() {
    stopped++;
  }

  @override
  void dispose() {
    disposed = true;
    for (final play in plays) {
      play.finish(false);
    }
  }
}

class _Speaking extends Fake implements SpeakingSession {
  _Speaking(this.answer, this.inputError);
  final void Function(SpeakingResult) answer;
  final void Function(String) inputError;
  final began = <({String step, bool early})>[];
  int waits = 0, pauses = 0, cancellations = 0;
  int _generation = 0;
  final suspended = <int>[], resumed = <int>[], resumeAttempts = <int>[];
  bool disposed = false;
  @override
  final wordFeedback = ValueNotifier<List<Map<String, dynamic>>>(const []);
  @override
  final transcript = ValueNotifier<String>('');
  @override
  final modelAnswer = ValueNotifier<String>('');
  @override
  final feedback = ValueNotifier<String>('');
  @override
  final active = ValueNotifier<bool>(false);
  @override
  Future<void> begin(
    String lesson,
    String step,
    Map<String, dynamic> practice, {
    bool early = false,
  }) async {
    _generation++;
    active.value = true;
    began.add((step: step, early: early));
  }

  @override
  void waitForAnswer() {
    waits++;
  }

  @override
  void cancel() {
    cancellations++;
    _generation++;
    active.value = false;
  }

  @override
  int suspendForModel() {
    final token = ++_generation;
    suspended.add(token);
    active.value = false;
    return token;
  }

  @override
  void resumeAfterModel(int token) {
    resumeAttempts.add(token);
    if (disposed || token != _generation) return;
    resumed.add(token);
    active.value = true;
  }

  @override
  Future<void> pause() async {
    pauses++;
    _generation++;
    active.value = false;
  }

  @override
  void dispose() {
    disposed = true;
    _generation++;
    wordFeedback.dispose();
    transcript.dispose();
    modelAnswer.dispose();
    feedback.dispose();
    active.dispose();
  }
}

Map<String, dynamic> _audio(String id) => {
  'id': id,
  'board': {'en': 'A pen, please.', 'zh': '请给我笔。'},
};
Map<String, dynamic> _practice(String id, [String mode = 'repeat']) => {
  'id': id,
  'board': {'en': 'A pen, please.', 'zh': '请给我笔。'},
  'practice': <String, dynamic>{
    'mode': mode,
    if (mode == 'repeat') 'target': 'A pen, please.',
    if (mode == 'open') 'modelAnswers': ['A pen, please.'],
  },
};

class _Rig {
  _Rig(List<Map<String, dynamic>> steps) {
    api = AuthApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient(
        (_) async => throw StateError('No network in this test'),
      ),
    );
    session = LessonSession(
      avatar: avatar,
      api: api,
      root: Uri.parse('https://example.test/assets/'),
      lesson: {
        'id': 'trial-pen',
        'title': '向身边的人借一支笔',
        'steps': steps,
        'replyClips': {'ok': _audio('reply-ok')},
        'replays': {
          'pen': {
            ..._audio('replay-pen'),
            'board': {'en': 'pen', 'zh': '笔'},
            'audio': {
              'url': 'existing-pen.mp3',
              'sha256': 'cached-pen',
              'bytes': 200,
            },
            'focusTimeline': [
              [0.1, 'pen', 0],
              [0.4, '', null],
            ],
          },
        },
        'vocabulary': [
          {
            'word': 'pen',
            'ipa': '/pen/',
            'wordClass': '名词',
            'replayKey': 'pen',
          },
        ],
      },
      playerFactory: (_) => player,
      speakingFactory: (answer, inputError) =>
          speaking = _Speaking(answer, inputError),
    );
  }
  final avatar = LessonController();
  final player = _Player();
  late final AuthApi api;
  late final _Speaking speaking;
  late final LessonSession session;
  bool _closed = false;
  void dispose() {
    if (!_closed) {
      _closed = true;
      session.dispose();
    }
    avatar.dispose();
    api.dispose();
  }

  void closeSession() {
    if (!_closed) {
      _closed = true;
      session.dispose();
    }
  }
}

Future<void> _flush() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'late audio completion cannot advance past a newer navigation',
    () async {
      final rig = _Rig([_audio('demo1'), _audio('demo2'), _practice('turn')]);
      addTearDown(rig.dispose);
      unawaited(rig.session.start());
      await _flush();
      final old = rig.player.plays.single;
      rig.session.navigateCourse(1);
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.player.plays.last.id, 'demo2');
      old.finish();
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.playing);
      expect(rig.player.plays.length, 2);
      rig.player.plays.last.finish();
      await _flush();
      expect(rig.session.stepIndex, 2);
      expect(rig.session.phase, LessonPhase.waiting);
    },
  );

  test('classroom cannot start playback or capture before whole lesson preparation completes', () async {
    final rig = _Rig([_audio('demo'), _practice('turn')]);
    addTearDown(rig.dispose);
    final ready = rig.player.preparationBarrier = Completer<void>();
    unawaited(rig.session.start());
    await _flush();
    expect(rig.session.phase, LessonPhase.preparing);
    expect(rig.player.preparations, 1);
    expect(rig.player.plays, isEmpty);
    expect(rig.speaking.began, isEmpty);
    ready.complete();
    await _flush();
    expect(rig.player.prepared, isTrue);
    expect(rig.player.plays.single.id, 'demo');
    expect(rig.speaking.began.single, (step: 'turn', early: true));
    expect(rig.session.phase, LessonPhase.playing);
  });

  test('early successful answer waits for the complete demonstration before reply and advance', () async {
    final rig = _Rig([_audio('demo'), _practice('turn'), _audio('next-demo')]);
    addTearDown(rig.dispose);
    unawaited(rig.session.start());
    await _flush();
    expect(rig.speaking.began.single, (step: 'turn', early: true));
    rig.speaking.answer(
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
    );
    expect(rig.session.passed, isEmpty);
    expect(rig.session.stepIndex, 0);
    expect(rig.player.plays.length, 1);
    rig.player.plays.first.finish();
    await _flush();
    expect(rig.session.passed, {'turn'});
    expect(rig.session.phase, LessonPhase.feedback);
    expect(rig.player.plays.last.id, 'reply-ok');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.stepIndex, 2);
    expect(rig.player.plays.last.id, 'next-demo');
  });

  test(
    'early incorrect answer does not pass, defer or skip the answer turn',
    () async {
      final rig = _Rig([_audio('demo'), _practice('turn')]);
      addTearDown(rig.dispose);
      unawaited(rig.session.start());
      await _flush();
      rig.speaking.answer(const SpeakingResult(passed: false, confirmed: true));
      rig.player.plays.single.finish();
      await _flush();
      expect(rig.session.phase, LessonPhase.waiting);
      expect(rig.session.stepIndex, 1);
      expect(rig.session.passed, isEmpty);
      expect(rig.session.deferred, isEmpty);
      expect(rig.session.skipped, isEmpty);
      expect(rig.speaking.waits, 1);
    },
  );

  test(
    'overlay pause resumes the same step at its held audio position',
    () async {
      final rig = _Rig([_audio('demo1'), _audio('demo2')]);
      addTearDown(rig.dispose);
      unawaited(rig.session.start());
      await _flush();
      rig.player.seconds = 1.75;
      rig.session.pauseForOverlay();
      expect(rig.session.phase, LessonPhase.paused);
      expect(rig.speaking.pauses, 1);
      rig.session.resumeFromOverlay();
      await _flush();
      expect(rig.session.stepIndex, 0);
      expect(rig.player.plays.last.id, 'demo1');
      expect(rig.player.plays.last.from, 1.75);
      rig.player.plays.first.finish();
      await _flush();
      expect(rig.session.stepIndex, 0);
      expect(rig.session.phase, LessonPhase.playing);
    },
  );

  test('disposed lesson ignores a late judgement while the new lesson remains untouched', () async {
    final old = _Rig([_practice('old-turn')]),
        next = _Rig([_practice('new-turn')]);
    addTearDown(old.dispose);
    addTearDown(next.dispose);
    await old.session.start();
    await next.session.start();
    final lateAnswer = old.speaking.answer;
    old.closeSession();
    lateAnswer(
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
    );
    await _flush();
    expect(old.session.passed, isEmpty);
    expect(old.player.plays, isEmpty);
    expect(next.session.passed, isEmpty);
    expect(next.session.stepIndex, 0);
    expect(next.session.phase, LessonPhase.waiting);
  });

  test('complete summary counts real follow, supported, transfer, deferred and skipped evidence', () async {
    final rig = _Rig([
      _practice('follow'),
      _practice('supported', 'open'),
      _practice('transfer', 'open'),
      _practice('deferred'),
      _practice('skipped'),
      _audio('end'),
    ]);
    addTearDown(rig.dispose);
    await rig.session.start();
    for (final answer in [
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
      const SpeakingResult(
        passed: true,
        confirmed: true,
        supported: true,
        replyKey: 'ok',
      ),
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
      const SpeakingResult(passed: false, deferred: true, replyKey: 'ok'),
    ]) {
      rig.speaking.answer(answer);
      await _flush();
      expect(rig.player.plays.last.id, 'reply-ok');
      rig.player.plays.last.finish();
      await _flush();
    }
    expect(rig.session.currentStep['id'], 'skipped');
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.player.plays.last.id, 'end');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.complete);
    final summary = rig.session.teachingCard!['learningSummary'] as Map;
    expect(summary['counts'], {'follow': 1, 'supported': 1, 'transfer': 1});
    expect(summary['sentences'], ['A pen, please.']);
    expect(summary['review'], ['A pen, please.']);
    expect(summary['skipped'], 1);
    expect(rig.session.passed, {'follow', 'supported', 'transfer'});
    expect(rig.session.deferred, {'deferred'});
    expect(rig.session.skipped, {'skipped'});
    expect(rig.session.courseReviewWords, ['pen']);
    expect(rig.session.reviewIpa('pen'), '/pen/');
    rig.session.navigateCourse(1);
    expect(rig.session.reviewPage, 1);
    rig.session.navigateCourse(-1);
    expect(rig.session.reviewPage, 0);
  });

  test('confirmed word error replays only the cached word and resumes the same practice', () async {
    final rig = _Rig([_practice('turn'), _audio('next')]);
    addTearDown(rig.dispose);
    await rig.session.start();
    final begins = rig.speaking.began.length;
    final cancellations = rig.speaking.cancellations;
    final board = Map<String, dynamic>.from(rig.session.boardState.board.value);
    expect(rig.player.cached.single['id'], 'replay-pen');
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        hint: '先听一遍，再试一次。',
        words: [
          {'word': 'pen', 'status': 'wrong', 'position': 1},
        ],
      ),
    );
    await _flush();
    expect(rig.session.phase, LessonPhase.feedback);
    expect(rig.speaking.active.value, isFalse);
    expect(rig.speaking.suspended.length, 1);
    final replay = rig.player.plays.single;
    expect(replay.id, 'replay-pen');
    expect(replay.step['audio'], rig.player.cached.single['audio']);
    expect(replay.step['board'], board);
    expect(rig.speaking.began.length, begins);
    expect(rig.speaking.cancellations, cancellations);
    replay.finish();
    await _flush();
    expect(rig.session.stepIndex, 0);
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.resumed, rig.speaking.suspended);
    expect(rig.speaking.active.value, isTrue);
    expect(rig.speaking.began.length, begins);
    expect(rig.session.passed, isEmpty);
    expect(rig.session.deferred, isEmpty);
    expect(rig.session.skipped, isEmpty);
    expect(rig.player.plays.length, 1);
  });

  test(
    'navigation during cached correction makes its late completion inert',
    () async {
      final rig = _Rig([_practice('turn'), _audio('next')]);
      addTearDown(rig.dispose);
      await rig.session.start();
      rig.speaking.answer(
        const SpeakingResult(
          passed: false,
          confirmed: true,
          words: [
            {'word': 'pen', 'status': 'wrong', 'position': 1},
          ],
        ),
      );
      await _flush();
      final replay = rig.player.plays.single;
      rig.session.navigateCourse(1);
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.playing);
      expect(rig.player.plays.last.id, 'next');
      replay.finish();
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.playing);
      expect(rig.speaking.resumeAttempts, isEmpty);
      expect(rig.session.passed, isEmpty);
      expect(rig.session.deferred, isEmpty);
    },
  );

  test(
    'closing the lesson during cached correction cannot restore old capture',
    () async {
      final rig = _Rig([_practice('turn')]);
      addTearDown(rig.dispose);
      await rig.session.start();
      rig.speaking.answer(
        const SpeakingResult(
          passed: false,
          confirmed: true,
          words: [
            {'word': 'pen', 'status': 'wrong', 'position': 1},
          ],
        ),
      );
      await _flush();
      final replay = rig.player.plays.single;
      rig.closeSession();
      replay.finish();
      await _flush();
      expect(rig.speaking.disposed, isTrue);
      expect(rig.speaking.resumeAttempts, isEmpty);
      expect(rig.session.passed, isEmpty);
      expect(rig.session.deferred, isEmpty);
      expect(rig.session.skipped, isEmpty);
    },
  );
}
