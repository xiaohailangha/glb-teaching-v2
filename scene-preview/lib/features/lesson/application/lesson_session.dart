import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../auth/auth_api.dart';
import '../domain/course_catalog.dart';
import 'lesson_controller.dart';
import 'speaking_session.dart';
import 'step_board_state.dart';
import 'step_player.dart';

enum LessonPhase {
  preparing,
  playing,
  waiting,
  feedback,
  paused,
  complete,
  failed,
}

/// Trial-only step coordination. Never persists formal progress or review data.
class LessonSession extends LessonController {
  LessonSession({
    required this.avatar,
    required this.api,
    required this.root,
    required this.lesson,
    StepPlayer Function(StepBoardState)? playerFactory,
    SpeakingSession Function(
      void Function(SpeakingResult),
      void Function(String),
    )?
    speakingFactory,
  }) {
    courseId = lesson['id'] as String;
    ready = true;
    _player =
        playerFactory?.call(boardState) ??
        StepPlayer(avatar: avatar, api: api, root: root, board: boardState);
    void inputError(String message) {
      if (_closed) return;
      failure = message;
      if (phase == LessonPhase.waiting) {
        phase = LessonPhase.failed;
        notifyListeners();
      }
    }

    speaking =
        speakingFactory?.call(_answer, inputError) ??
        SpeakingSession(api: api, onResult: _answer, onInputError: inputError);
    speaking.wordFeedback.addListener(_marks);
  }
  final LessonController avatar;
  final AuthApi api;
  final Uri root;
  final Map<String, dynamic> lesson;
  final boardState = StepBoardState();
  late final StepPlayer _player;
  late final SpeakingSession speaking;
  LessonPhase phase = LessonPhase.preparing;
  int _stepIndex = 0, _generation = 0;
  bool _closed = false, _resumeWanted = false;
  double _held = 0;
  String failure = '';
  SpeakingResult? _earlyResult;
  String? _earlyStep;
  final deferred = <String>{}, skipped = <String>{}, passed = <String>{};
  final _supported = <String>{};
  List<Map> get _vocabulary =>
      (lesson['vocabulary'] as List? ?? []).cast<Map>();
  Map? _word(String raw) => _vocabulary
      .where((item) => _soundKey(item['word'] as String) == _soundKey(raw))
      .firstOrNull;
  @override
  List<String> get courseReviewWords =>
      _vocabulary.map((item) => item['word'] as String).toList();
  @override
  String reviewIpa(String word) => _word(word)?['ipa'] as String? ?? '';
  @override
  CourseInfo get activeCourse => CourseInfo(courseId, '', lessonTitle, '');
  @override
  double get courseProgress => progress;
  @override
  int get reviewPageCount =>
      1 + (courseReviewWords.length / reviewPageSize).ceil().clamp(1, 100);
  @override
  Map<String, dynamic>? get teachingCard => phase != LessonPhase.complete
      ? null
      : {
          'summary': true,
          'board': <Map>[],
          'learningSummary': {
            'counts': {
              'follow': steps
                  .where(
                    (item) =>
                        passed.contains(item['id']) &&
                        item['practice']?['mode'] == 'repeat',
                  )
                  .length,
              'supported': _supported.length,
              'transfer': steps
                  .where(
                    (item) =>
                        passed.contains(item['id']) &&
                        item['practice']?['mode'] == 'open' &&
                        !_supported.contains(item['id']),
                  )
                  .length,
            },
            'sentences': [
              for (final item in steps)
                if (passed.contains(item['id']) &&
                    item['practice']?['mode'] == 'repeat')
                  item['practice']['target'],
            ],
            'review': [
              for (final item in steps)
                if (deferred.contains(item['id']))
                  item['practice']['target'] ??
                      (item['practice']['modelAnswers'] as List).first,
            ],
            'skipped': skipped.length,
          },
        };
  List<Map<String, dynamic>> get steps =>
      (lesson['steps'] as List).cast<Map<String, dynamic>>();
  int get stepIndex => _stepIndex;
  Map<String, dynamic> get currentStep => steps[_stepIndex];
  String get lessonTitle => lesson['title'] as String;
  @override
  double get progress =>
      phase == LessonPhase.complete ? 1 : _stepIndex / steps.length;
  bool get running => phase == LessonPhase.playing;
  bool get waiting => phase == LessonPhase.waiting;
  @override
  void notifyListeners() {
    avatar.setRenderIdle(
      phase != LessonPhase.playing && phase != LessonPhase.feedback,
    );
    super.notifyListeners();
  }

  @override
  String? teachingWordClass(String word) =>
      _word(word)?['wordClass'] as String?;
  @override
  bool get canNavigateBackward =>
      phase == LessonPhase.complete ? reviewPage > 0 : _stepIndex > 0;
  @override
  bool get canNavigateForward =>
      phase != LessonPhase.complete || reviewPage < reviewPageCount - 1;
  @override
  String get forwardNavigationLabel =>
      phase == LessonPhase.complete ? '查看完整词表下一页' : '跳过当前小段';
  @override
  String get backwardNavigationLabel =>
      phase == LessonPhase.complete ? '查看总结或上一页词表' : '返回上一小段';

  static Future<Map<String, dynamic>> load(
    AuthApi api,
    Uri url, {
    String? hash,
  }) async {
    final response = await api.client
        .get(url)
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200 ||
        hash != null && sha256.convert(response.bodyBytes).toString() != hash) {
      throw StateError('课程校验未完成，请重试');
    }
    final result =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (result['schema'] != 'snow-speaks.step-lesson/1' ||
        result['steps'] is! List ||
        (result['steps'] as List).isEmpty) {
      throw StateError('课程格式不完整');
    }
    final ids = <String>{};
    for (final item in (result['steps'] as List).cast<Map>()) {
      if (item['id'] is! String ||
          !ids.add(item['id'] as String) ||
          item['board'] is! Map ||
          item['speech'] != null && item['audio'] is! Map) {
        throw StateError('课程步骤不完整');
      }
    }
    return result;
  }

  Future<void> start() async {
    await _player.unlock();
    if (!_closed) await _go(0);
  }

  void _marks() {
    wordFeedback = speaking.wordFeedback.value;
  }

  Future<void> _go(int nextIndex, {double from = 0}) async {
    final generation = ++_generation;
    _player.stop();
    speaking.cancel();
    _earlyResult = null;
    _earlyStep = null;
    failure = '';
    if (nextIndex >= steps.length) {
      phase = LessonPhase.complete;
      reviewPage = 0;
      boardState.board.value = {'en': 'Thank you.', 'zh': '本次练习结束'};
      notifyListeners();
      return;
    }
    _stepIndex = nextIndex.clamp(0, steps.length - 1);
    final current = currentStep;
    boardState.show(current);
    try {
      if (!_player.prepared) {
        phase = LessonPhase.preparing;
        notifyListeners();
        await _player.prepareLesson(lesson);
        if (_closed || generation != _generation) return;
      }
      final practice = current['practice'];
      if (practice is Map<String, dynamic>) {
        phase = LessonPhase.waiting;
        notifyListeners();
        _player.useDuplexSession();
        await speaking.begin(courseId, current['id'] as String, practice);
        return;
      }
      phase = LessonPhase.playing;
      notifyListeners();
      final next = _stepIndex + 1 < steps.length ? steps[_stepIndex + 1] : null;
      Future<void>? earlyReady;
      if (next?['practice'] is Map<String, dynamic>) {
        _earlyStep = next!['id'] as String;
        _player.useDuplexSession();
        earlyReady = speaking
            .begin(
              courseId,
              _earlyStep!,
              next['practice'] as Map<String, dynamic>,
              early: true,
            )
            .catchError((Object _) {
              if (!_closed && generation == _generation)
                failure = '请允许麦克风，再重试本段';
            });
      }
      final completed = await _player.play(current, from: from);
      if (_closed || generation != _generation || !completed) return;
      if (_earlyStep != null && next != null) {
        _stepIndex++;
        boardState.show(next);
        if (earlyReady != null) await earlyReady;
        if (_closed || generation != _generation) return;
        if (failure.isNotEmpty) {
          phase = LessonPhase.failed;
          notifyListeners();
          return;
        }
        phase = LessonPhase.waiting;
        notifyListeners();
        final answer = _earlyResult;
        if (answer != null) {
          _answer(answer);
        } else {
          speaking.waitForAnswer();
        }
      } else {
        await _go(_stepIndex + 1);
      }
    } catch (_) {
      if (!_closed && generation == _generation) {
        failure = current['practice'] != null
            ? '请允许麦克风，再重试本段'
            : '声音暂时未能加载，请重试本段';
        phase = LessonPhase.failed;
        notifyListeners();
      }
    }
  }

  void _answer(SpeakingResult result) {
    if (_closed) return;
    if (phase == LessonPhase.playing && _earlyStep != null) {
      if (result.passed) _earlyResult = result;
      return;
    }
    if (phase != LessonPhase.waiting) return;
    if (!result.passed && !result.deferred) {
      if (result.confirmed && result.words.isNotEmpty)
        _correctWord(result.words.first);
      return;
    }
    final id = currentStep['id'] as String;
    if (result.passed) {
      passed.add(id);
      if (result.supported)
        _supported.add(id);
      else
        _supported.remove(id);
      deferred.remove(id);
      skipped.remove(id);
      avatar.guidedCelebration.value = DateTime.now().microsecondsSinceEpoch;
    } else {
      deferred.add(id);
    }
    speaking.cancel();
    final reply = (lesson['replyClips'] as Map?)?[result.replyKey];
    final generation = ++_generation;
    phase = LessonPhase.feedback;
    notifyListeners();
    unawaited(() async {
      if (reply is Map<String, dynamic>) {
        try {
          await _player.play(reply);
        } catch (_) {
          if (!_closed && generation == _generation) {
            failure = '回应声音未能加载，请重试本段';
            phase = LessonPhase.failed;
            notifyListeners();
          }
          return;
        }
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (!_closed && generation == _generation) await _go(_stepIndex + 1);
    }());
  }

  void _correctWord(Map<String, dynamic> mark) {
    final word = mark['word'] as String? ?? '';
    final clip = _replay(word);
    if (clip == null) return;
    final board = Map<String, dynamic>.from(boardState.board.value);
    final position = mark['position'] as int? ?? 0;
    final target = currentStep['practice']?['target'] as String? ?? '';
    final tokens = RegExp(r"[a-z]+(?:'[a-z]+)?")
        .allMatches(target.toLowerCase())
        .map((match) => match[0]!)
        .toList();
    final occurrence =
        (tokens
                    .take(position + 1)
                    .where((token) => token == word.toLowerCase())
                    .length -
                1)
            .clamp(0, 100);
    final captureToken = speaking.suspendForModel();
    final generation = ++_generation;
    phase = LessonPhase.feedback;
    notifyListeners();
    unawaited(() async {
      try {
        await _player.play({
          ...clip,
          'board': board,
          'focusTimeline': [
            for (final row in clip['focusTimeline'] as List? ?? [])
              [row[0], row[1], row[1] == '' ? null : occurrence],
          ],
        });
      } catch (_) {
        // The existing word remains tappable; a failed cache read cannot mark
        // an attempt complete or prevent another recording.
      }
      if (_closed || generation != _generation) return;
      phase = LessonPhase.waiting;
      speaking.resumeAfterModel(captureToken);
      notifyListeners();
    }());
  }

  void pauseForOverlay() {
    if (_closed) return;
    if (phase == LessonPhase.paused) {
      _generation++;
      _player.stop();
      return;
    }
    _resumeWanted = phase != LessonPhase.complete;
    _held = running ? _player.seconds : 0;
    _generation++;
    _player.stop();
    unawaited(speaking.pause());
    if (_resumeWanted) phase = LessonPhase.paused;
    notifyListeners();
  }

  void resumeFromOverlay() {
    if (_resumeWanted && phase == LessonPhase.paused) {
      _resumeWanted = false;
      unawaited(_go(_stepIndex, from: _held));
    }
  }

  @override
  void navigateCourse(int direction) {
    if (_closed) return;
    if (phase == LessonPhase.complete) {
      reviewPage = (reviewPage + direction.sign).clamp(0, reviewPageCount - 1);
      notifyListeners();
      return;
    }
    if (phase == LessonPhase.failed) {
      unawaited(_go(_stepIndex));
      return;
    }
    if (direction > 0 &&
        currentStep['practice'] != null &&
        !passed.contains(currentStep['id'])) {
      skipped.add(currentStep['id'] as String);
    }
    unawaited(_go(_stepIndex + direction.sign));
  }

  String _soundKey(String text) =>
      RegExp(r"[a-z]+(?:'[a-z]+)?")
          .allMatches(text.toLowerCase().replaceAll('’', "'"))
          .map((match) => match[0]!)
          .join(' ');
  Map<String, dynamic>? _replay(String text) {
    final replays = lesson['replays'] as Map? ?? {};
    final key = _soundKey(text);
    for (final entry in replays.entries) {
      if (_soundKey(entry.key as String) == key) {
        return entry.value as Map<String, dynamic>;
      }
    }
    return null;
  }

  @override
  bool canPreviewSentence(String text) => _replay(text) != null;
  @override
  void previewSentence(String text) => _preview(text);
  @override
  void previewWord(String raw) => _preview(raw);
  @override
  void previewBoardWord(String text, String word, int occurrence) =>
      _preview(word, occurrence: occurrence);

  @override
  void previewIpa(String symbol) {
    if (_closed) return;
    final clip = _player.phoneticClip(symbol);
    if (clip == null) return;
    final board = Map<String, dynamic>.from(boardState.board.value);
    pauseForOverlay();
    final generation = ++_generation;
    unawaited(() async {
      avatar.setRenderIdle(false);
      try {
        await _player.play({...clip, 'board': board});
      } catch (_) {}
      if (!_closed && generation == _generation) {
        resumeFromOverlay();
        avatar.setRenderIdle(
          phase != LessonPhase.playing && phase != LessonPhase.feedback,
        );
      }
    }());
  }

  void _preview(String text, {int? occurrence}) {
    final replay = _replay(text);
    if (_closed || replay == null) return;
    final original = Map<String, dynamic>.from(boardState.board.value);
    pauseForOverlay();
    final generation = ++_generation;
    unawaited(() async {
      avatar.setRenderIdle(false);
      try {
        await _player.play({
          ...replay,
          'board': original,
          if (occurrence != null)
            'focusTimeline': [
              for (final mark in replay['focusTimeline'] as List? ?? [])
                [mark[0], mark[1], mark[1] == '' ? null : occurrence],
            ],
        });
      } catch (_) {}
      if (!_closed && generation == _generation) {
        resumeFromOverlay();
        avatar.setRenderIdle(
          phase != LessonPhase.playing && phase != LessonPhase.feedback,
        );
      }
    }());
  }

  @override
  void dispose() {
    _closed = true;
    avatar.setRenderIdle(true);
    _generation++;
    speaking.wordFeedback.removeListener(_marks);
    speaking.dispose();
    _player.dispose();
    boardState.dispose();
    super.dispose();
  }
}
