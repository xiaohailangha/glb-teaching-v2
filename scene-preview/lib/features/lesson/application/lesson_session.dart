import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../auth/auth_api.dart';
import '../domain/course_catalog.dart';
import 'lesson_controller.dart';
import 'speaking_session.dart';
import 'step_board_state.dart';
import 'step_player.dart';
import 'leo_classroom_address.dart';
import 'trial_feedback_deck.dart';

import 'package:flutter/foundation.dart';

enum LessonPhase {
  preparing,
  playing,
  waiting,
  feedback,
  paused,
  complete,
  failed,
}

class _LessonClip {
  _LessonClip(
    this.clip,
    this.purpose,
    this.stepId,
    this.generation,
    this.from,
    this.onStarted,
  );
  final Map<String, dynamic> clip;
  final String purpose, stepId;
  final int generation;
  final void Function()? onStarted;
  double from;
  Completer<void>? interrupted;
  bool resumeClip = false;
  bool started = false;
}

/// Trial-only step coordination. Never persists formal progress or review data.
class LessonSession extends LessonController {
  LessonSession({
    required this.avatar,
    required this.api,
    required this.root,
    required this.lesson,
    this.nickname = '',
    LeoClassroomAddress? leoAddress,
    StepPlayer Function(StepBoardState)? playerFactory,
    SpeakingSession Function(
      void Function(SpeakingResult),
      void Function(String),
    )?
    speakingFactory,
  }) : _leoAddress = leoAddress ?? LeoClassroomAddress(trialMode: true) {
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
        SpeakingSession(
          api: api,
          onResult: _answer,
          onInputError: inputError,
          lessonVersion: lesson['packageVersion'] as String? ?? '',
        );
    speaking.wordFeedback.addListener(_marks);
    speaking.voiceDetected.addListener(_voice);
    _player.onPlaybackChanged = speaking.setTeacherPlaying;
    _player.onClipStarted = _clipStarted;
  }
  final LessonController avatar;
  final AuthApi api;
  final Uri root;
  final Map<String, dynamic> lesson;
  final String nickname;
  final LeoClassroomAddress _leoAddress;
  late final TrialFeedbackDeck _feedback = TrialFeedbackDeck(
    Map<String, dynamic>.from(lesson['feedback'] as Map? ?? {}),
  );
  late final TrialFeedbackDeck _addresses = TrialFeedbackDeck(
    Map<String, dynamic>.from(lesson['addresses'] as Map? ?? {}),
  );
  final _voiceChoices =
      Map<Map<String, dynamic>, TrialFeedbackChoice>.identity();
  final _namedMoments = Map<Map<String, dynamic>, LeoMoment>.identity();
  ({String step, int generation, String kind})? _pendingReaction;
  final lessonReview = ValueNotifier<String>('');
  final _retryPending = <String>{};
  int _consecutive = 0;
  bool _opened = false, _reviewRequested = false;
  bool _classroomPrepared = false;
  Future<void>? _capturePreparation;
  final boardState = StepBoardState();
  late final StepPlayer _player;
  late final SpeakingSession speaking;
  LessonPhase phase = LessonPhase.preparing;
  int _stepIndex = 0, _generation = 0;
  int _previewSerial = 0;
  bool _closed = false;
  final _pauseReasons = <String>{};
  final _settledAttempts = <String>{};
  Completer<void>? _pauseRelease;
  LessonPhase? _pausedPhase;
  _LessonClip? _activeClip;
  Future<void>? _backgroundRelease, _release;
  String failure = '';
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
    final packageVersion = sha256.convert(response.bodyBytes).toString();
    if (response.statusCode != 200 || hash != null && packageVersion != hash) {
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
    // This metadata is derived from the verified original bytes. It is never
    // trusted from a self-declared version field inside the lesson JSON.
    return {...result, 'packageVersion': packageVersion};
  }

  Future<void> start({Future<void>? afterRelease}) async {
    await _player.unlock();
    await afterRelease;
    if (!_closed) await _go(0);
  }

  Future<bool> _playClip(
    Map<String, dynamic> clip, {
    double from = 0,
    String purpose = 'lesson',
    void Function()? onStarted,
  }) async {
    final run = _LessonClip(
      clip,
      purpose,
      currentStep['id'] as String,
      _generation,
      from,
      onStarted,
    );
    _activeClip = run;
    try {
      while (!_closed && run.generation == _generation) {
        if (_pauseReasons.isNotEmpty) await _pauseRelease?.future;
        if (_closed || run.generation != _generation) return false;
        final interrupted = run.interrupted = Completer<void>();
        final completed = await Future.any<bool>([
          _player.play(run.clip, from: run.from),
          interrupted.future.then((_) => false),
        ]);
        if (_closed || run.generation != _generation) return false;
        if (completed) {
          // A dialog can arrive in the same event turn as ended. Keep the
          // completed clip's continuation suspended, rather than replaying it.
          if (_pauseReasons.isNotEmpty) await _pauseRelease?.future;
          return !_closed && run.generation == _generation;
        }
        if (run.resumeClip) {
          // A dialog may close before the interrupted play Future settles.
          // The snapshot, rather than today's pause-reason count, decides
          // whether this exact logical clip still needs to finish.
          run.resumeClip = false;
          continue;
        }
        if (_pauseReasons.isEmpty) return false;
      }
      return false;
    } finally {
      if (identical(_activeClip, run)) _activeClip = null;
    }
  }

  void _clipStarted(Map<String, dynamic> clip) {
    final run = _activeClip;
    if (_closed ||
        _pauseReasons.isNotEmpty ||
        run == null ||
        run.started ||
        run.generation != _generation ||
        run.stepId != currentStep['id'] ||
        !identical(run.clip, clip))
      return;
    run.started = true;
    if (run.onStarted == null) {
      _leoAddress.markPlain();
    } else {
      run.onStarted!();
    }
    final reaction = _pendingReaction;
    if (reaction != null &&
        reaction.generation == _generation &&
        reaction.step == currentStep['id']) {
      _pendingReaction = null;
      avatar.trialReact(reaction.kind);
    }
  }

  Map<String, dynamic>? _nextFeedback(String category) {
    final choice = _feedback.reserve(category);
    if (choice == null) return null;
    _voiceChoices[choice.clip] = choice;
    return choice.clip;
  }

  void _marks() {
    wordFeedback = speaking.wordFeedback.value;
  }

  void _voice() {
    if (!_closed &&
        speaking.voiceDetected.value &&
        (phase == LessonPhase.waiting || _earlyStep != null)) {
      avatar.trialReact('listening');
    }
  }

  Future<void> _go(int nextIndex, {double from = 0}) async {
    final generation = ++_generation;
    _pendingReaction = null;
    _voiceChoices.clear();
    _namedMoments.clear();
    avatar.trialReact('neutral');
    final interrupted = _activeClip?.interrupted;
    if (interrupted != null && !interrupted.isCompleted) interrupted.complete();
    final paused = _pauseRelease;
    _pauseRelease = null;
    _pauseReasons.clear();
    _pausedPhase = null;
    if (paused != null && !paused.isCompleted) paused.complete();
    _player.stop();
    speaking.cancel();
    _earlyStep = null;
    failure = '';
    if (nextIndex >= steps.length) {
      phase = LessonPhase.complete;
      unawaited(speaking.releaseCapture());
      reviewPage = 0;
      boardState.board.value = {'en': 'Thank you.', 'zh': '本次练习结束'};
      notifyListeners();
      unawaited(_requestReview());
      unawaited(_closing(generation));
      return;
    }
    _stepIndex = nextIndex.clamp(0, steps.length - 1);
    final current = currentStep;
    boardState.show(current);
    try {
      if (!_classroomPrepared) {
        phase = LessonPhase.preparing;
        notifyListeners();
        _capturePreparation ??= speaking.prepareCapture().catchError((
          Object _,
        ) {
          // Permission errors are handled again by the actual answer window;
          // teacher audio remains usable and never switches to an RMS fallback.
        });
        await Future.wait([
          _player.prepareLesson(lesson),
          _capturePreparation!,
        ]);
        if (_closed || generation != _generation) return;
        _classroomPrepared = true;
      }
      if (_pauseReasons.isNotEmpty) await _pauseRelease?.future;
      if (_closed || generation != _generation) return;
      if (!_opened) {
        _opened = true;
        final opening = _personal(LeoMoment.opening, 'opening');
        if (opening != null) {
          phase = LessonPhase.playing;
          notifyListeners();
          await _playVoice(opening, personalized: true);
          if (_closed || generation != _generation) return;
        }
      }
      final practice = current['practice'];
      if (practice is Map<String, dynamic>) {
        if (practice['mode'] == 'open') {
          phase = LessonPhase.playing;
          notifyListeners();
          // An open turn performs the other person's line, then the Chinese
          // hand-off, even when reached directly through an arrow.
          for (final key in [
            practice['contextClipId'],
            practice['promptClipId'],
          ]) {
            if (key == null) continue;
            final clip = (lesson['replyClips'] as Map?)?[key];
            if (clip is! Map<String, dynamic>) {
              throw StateError('对话引导声音未能准备好');
            }
            if (!await _playVoice(clip, purpose: 'dialogue-context')) return;
            if (_closed || generation != _generation) return;
          }
        }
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
      if (next?['practice'] is Map<String, dynamic> &&
          next?['practice']['mode'] != 'open') {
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
                failure = _captureFailureMessage();
            });
      }
      final completed = await _playClip(current, from: from);
      if (_closed || generation != _generation || !completed) return;
      if (_earlyStep != null && next != null) {
        // Commit this boundary synchronously. No judgement may see the new
        // index paired with the previous demonstration's playing phase.
        _stepIndex++;
        _earlyStep = null;
        phase = LessonPhase.waiting;
        boardState.show(next);
        if (_closed || generation != _generation) return;
        speaking.waitForAnswer();
        notifyListeners();
        if (earlyReady != null) await earlyReady;
        if (_closed || generation != _generation) return;
        if (failure.isNotEmpty) {
          phase = LessonPhase.failed;
          notifyListeners();
          return;
        }
      } else {
        await _go(_stepIndex + 1);
      }
    } catch (_) {
      if (!_closed && generation == _generation) {
        failure = current['practice'] != null
            ? _captureFailureMessage()
            : '声音暂时未能加载，请重试本段';
        phase = LessonPhase.failed;
        notifyListeners();
      }
    }
  }

  void _answer(SpeakingResult result) {
    if (_closed) return;
    if (result.lessonId != null && result.lessonId != courseId) return;
    final expectedStep = _earlyStep ?? currentStep['id'];
    if (result.stepId != null && result.stepId != expectedStep) return;
    if (result.attemptId != null && !_settledAttempts.add(result.attemptId!))
      return;
    var early = result.early;
    if (phase == LessonPhase.playing && _earlyStep != null) {
      if (!result.passed) return;
      // A verified interruption retires the old demonstration immediately.
      final interrupted = _activeClip?.interrupted;
      if (interrupted != null && !interrupted.isCompleted)
        interrupted.complete();
      _player.stop();
      _stepIndex++;
      _earlyStep = null;
      boardState.show(currentStep);
      phase = LessonPhase.waiting;
      early = true;
    }
    if (phase != LessonPhase.waiting) return;
    final id = currentStep['id'] as String;
    if (!result.passed && result.confirmed) {
      _retryPending.add(id);
    }
    if (!result.passed && !result.deferred) {
      if (result.confirmed) _consecutive = 0;
      _retry(result);
      return;
    }
    final recovered = result.passed && _retryPending.remove(id);
    if (result.passed) {
      _consecutive++;
      passed.add(id);
      if (result.supported)
        _supported.add(id);
      else
        _supported.remove(id);
      deferred.remove(id);
      skipped.remove(id);
      avatar.guidedCelebration.value = DateTime.now().microsecondsSinceEpoch;
    } else {
      _consecutive = 0;
      deferred.add(id);
    }
    speaking.cancel();
    final reply = (lesson['replyClips'] as Map?)?[result.replyKey];
    final generation = ++_generation;
    if (result.passed)
      _pendingReaction = (
        step: id,
        generation: generation,
        kind: recovered
            ? 'recovered'
            : early
            ? 'early'
            : 'correct',
      );
    phase = LessonPhase.feedback;
    notifyListeners();
    unawaited(() async {
      if (result.passed) _player.feedbackTone(early: early);
      if (reply is Map<String, dynamic>) {
        try {
          await _playVoice(reply);
        } catch (_) {
          if (!_closed && generation == _generation) {
            failure = '回应声音未能加载，请重试本段';
            phase = LessonPhase.failed;
            notifyListeners();
          }
          return;
        }
      }
      if (_closed || generation != _generation) return;
      final personal = !result.passed
          ? null
          : recovered
          ? _personal(LeoMoment.recovered, 'recovery')
          : early
          ? _personal(LeoMoment.early, 'early')
          : _consecutive == 2
          ? _personal(LeoMoment.streak, 'streak')
          : null;
      final encouragement =
          personal ??
          _nextFeedback(
            !result.passed
                ? 'deferred'
                : early
                ? 'early'
                : 'correct',
          );
      if (encouragement != null) {
        try {
          await _playVoice(encouragement, personalized: personal != null);
        } catch (_) {}
      } else if (reply is! Map) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (!_closed && generation == _generation) await _go(_stepIndex + 1);
    }());
  }

  void _retry(SpeakingResult result) {
    final mark = result.words.firstOrNull;
    final word = mark?['word'] as String? ?? '';
    final clip = word.isEmpty ? null : _replay(word);
    final practice = currentStep['practice'] as Map? ?? {};
    final heard = _soundKey(result.transcript)
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toList();
    final answers = [
      if (practice['target'] is String) practice['target'] as String,
      ...(practice['modelAnswers'] as List? ?? []).whereType<String>(),
    ];
    final fullTargetHeard = answers.any((answer) {
      final target = _soundKey(answer)
          .split(' ')
          .where((word) => word.isNotEmpty)
          .toList();
      var cursor = 0;
      for (final word in heard) {
        if (cursor < target.length && word == target[cursor]) cursor++;
      }
      return target.isNotEmpty && cursor == target.length;
    });
    final guide = result.words.isEmpty && !result.confirmed && fullTargetHeard
        ? _nextFeedback('uncertain') ?? _nextFeedback('unclear')
        : clip != null
        ? _nextFeedback('wordFocus') ?? _nextFeedback('wordCorrection')
        : practice['mode'] == 'open' &&
              result.confirmed &&
              result.transcript.trim().isNotEmpty
        ? _feedback.openHint(practice['feedbackKey'] as String?) ??
              _nextFeedback('unclear')
        : _nextFeedback('unclear');
    if (clip == null && guide == null && word.isEmpty) return;
    final board = Map<String, dynamic>.from(boardState.board.value);
    final position = mark?['position'] as int? ?? 0;
    final target = currentStep['practice']?['target'] as String? ?? '';
    final tokens = RegExp(r"[a-z]+(?:'[a-z]+)?")
        .allMatches(target.toLowerCase())
        .map((match) => match[0]!)
        .toList();
    // A red word is a focused example, followed by the complete expression.
    // Both clips already belong to the course's preloaded replay pool.
    final authoredDemoId = practice['demoClipId'] as String?;
    final needsDemo = practice['mode'] == 'repeat' && word.isNotEmpty;
    final fullExpression = needsDemo
        ? (authoredDemoId == null
                  ? null
                  : steps
                        .where(
                          (step) =>
                              step['id'] == authoredDemoId &&
                              step['audio'] is Map,
                        )
                        .firstOrNull) ??
              _replay(target)
        : null;
    final occurrence =
        (tokens
                    .take(position + 1)
                    .where((token) => token == word.toLowerCase())
                    .length -
                1)
            .clamp(0, 100);
    final captureToken = speaking.suspendForModel();
    final generation = ++_generation;
    _pendingReaction = (
      step: currentStep['id'] as String,
      generation: generation,
      kind: 'retry',
    );
    phase = LessonPhase.feedback;
    notifyListeners();
    unawaited(() async {
      try {
        if (needsDemo && fullExpression == null) {
          throw StateError('完整示范声音未能准备好，请重试本段');
        }
        if (guide != null && !await _playVoice(guide, purpose: 'retry-guide'))
          return;
        if (_closed || generation != _generation) return;
        var wordPlayed = false;
        if (clip != null) {
          try {
            final completed = await _playClip({
              ...clip,
              'board': board,
              'focusTimeline': [
                for (final row in clip['focusTimeline'] as List? ?? [])
                  [row[0], row[1], row[1] == '' ? null : occurrence],
              ],
            }, purpose: 'retry-word');
            if (!completed) return;
            wordPlayed = true;
          } catch (_) {
            // A focused word is optional. The complete authored example is not.
          }
        }
        if (_closed || generation != _generation) return;
        if (fullExpression != null && (!wordPlayed || tokens.length > 1)) {
          final completed = await _playClip({
            ...fullExpression,
            'board': board,
          }, purpose: 'retry-demo');
          if (!completed) return;
        }
      } catch (_) {
        if (_closed || generation != _generation) return;
        failure = '完整示范声音未能准备好，请重试本段';
        phase = LessonPhase.failed;
        notifyListeners();
        return;
      }
      if (_closed || generation != _generation) return;
      try {
        await speaking.resumeAfterModel(captureToken);
        if (_closed || generation != _generation) return;
        failure = '';
        phase = LessonPhase.waiting;
      } catch (_) {
        if (_closed || generation != _generation) return;
        failure = _captureFailureMessage();
        phase = LessonPhase.failed;
      }
      notifyListeners();
    }());
  }

  String _captureFailureMessage() {
    final message = speaking.feedback.value.trim();
    if (message.isNotEmpty) return message;
    return failure.isNotEmpty ? failure : '收音暂时未能恢复，请重试本段';
  }

  Map<String, dynamic>? _personal(LeoMoment moment, String category) {
    if (!_leoAddress.canAddress(nickname, courseId, moment)) return null;
    final choice = _addresses.reserve(category);
    if (choice == null || !_player.hasClip(choice.clip)) return null;
    _voiceChoices[choice.clip] = choice;
    _namedMoments[choice.clip] = moment;
    return choice.clip;
  }

  Future<bool> _playVoice(
    Map<String, dynamic> clip, {
    bool personalized = false,
    String purpose = 'feedback',
  }) {
    final choice = _voiceChoices.remove(clip);
    final moment = _namedMoments.remove(clip);
    return _playClip(
      {...clip, 'board': Map<String, dynamic>.from(boardState.board.value)},
      purpose: purpose,
      onStarted: () {
        choice?.commit();
        if (personalized && moment != null) {
          _leoAddress.markAddressed(nickname, courseId, moment);
        } else {
          _leoAddress.markPlain();
        }
      },
    );
  }

  Future<void> _closing(int generation) async {
    final personalized = _personal(LeoMoment.closing, 'closing');
    final clip = personalized ?? _nextFeedback('closing');
    if (clip == null || _closed || generation != _generation) return;
    try {
      await _playVoice(clip, personalized: personalized != null);
    } catch (_) {}
  }

  Future<void> _requestReview() async {
    if (_reviewRequested || _closed) return;
    _reviewRequested = true;
    try {
      final sessionId = speaking.trialSessionId;
      final version = lesson['packageVersion'];
      if (sessionId == null ||
          version is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(version))
        return;
      final response = await api.client
          .post(
            api.origin.resolve('/api/auth/guided/lesson-review'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'protocol': 2,
              'lessonId': courseId,
              'lessonVersion': version,
              'sessionId': sessionId,
            }),
          )
          .timeout(const Duration(seconds: 7));
      if (_closed || response.statusCode != 200) return;
      final payload = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final review = payload['review'];
      if (review is String &&
          review.runes.length >=
              (payload['source'] == 'deterministic' ? 1 : 45) &&
          review.runes.length <= 80 &&
          !RegExp(
            r'分数|得分|评分|音素|音标|语法|置信|模型|百分之|[%％]|\d+(?:\.\d+)?\s*分(?!钟)|[零〇一二两三四五六七八九十百千万点]+分(?!钟)',
          ).hasMatch(review)) {
        lessonReview.value = review;
      }
    } catch (_) {
      /* An optional review never delays or replaces the summary. */
    }
  }

  void pauseForOverlay({
    String reason = 'overlay',
    bool releaseCapture = false,
  }) {
    if (_closed || !_pauseReasons.add(reason)) return;
    if (_pauseRelease == null) {
      _pausedPhase = phase;
      _pauseRelease = Completer<void>();
      final run = _activeClip;
      if (run != null) {
        run.from = _player.seconds;
        run.resumeClip = true;
      }
      final interrupted = run?.interrupted;
      if (interrupted != null && !interrupted.isCompleted)
        interrupted.complete();
      _player.stop();
      unawaited(speaking.pause());
      if (phase != LessonPhase.complete) phase = LessonPhase.paused;
      notifyListeners();
    }
    if (releaseCapture) {
      _backgroundRelease ??= speaking.releaseCapture();
    }
  }

  void resumeFromOverlay({String reason = 'overlay'}) {
    if (_closed || !_pauseReasons.remove(reason) || _pauseReasons.isNotEmpty)
      return;
    final generation = _generation;
    unawaited(() async {
      try {
        final release = _backgroundRelease;
        if (release != null) {
          await release;
          if (_pausedPhase != LessonPhase.complete)
            await speaking.resumeCaptureAfterBackground();
          _backgroundRelease = null;
        }
        if (_closed || generation != _generation || _pauseReasons.isNotEmpty)
          return;
        // Restore phase before releasing a retained judgement: its callback
        // must see this same question, not a synthetic new answer window.
        phase = _pausedPhase ?? phase;
        _pausedPhase = null;
        final paused = _pauseRelease;
        _pauseRelease = null;
        if (paused != null && !paused.isCompleted) paused.complete();
        await speaking.resume();
        if (_closed || generation != _generation || _pauseReasons.isNotEmpty)
          return;
        notifyListeners();
      } catch (_) {
        if (_closed || generation != _generation) return;
        failure = _captureFailureMessage();
        phase = LessonPhase.failed;
        final paused = _pauseRelease;
        _pauseRelease = null;
        if (paused != null && !paused.isCompleted) paused.complete();
        _generation++;
        notifyListeners();
      }
    }());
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
      _consecutive = 0;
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
    final reason = 'preview:${++_previewSerial}';
    pauseForOverlay(reason: reason);
    final generation = _generation;
    unawaited(() async {
      avatar.setRenderIdle(false);
      try {
        await _player.play({...clip, 'board': board});
      } catch (_) {}
      if (!_closed && generation == _generation) {
        resumeFromOverlay(reason: reason);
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
    final reason = 'preview:${++_previewSerial}';
    pauseForOverlay(reason: reason);
    final generation = _generation;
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
        resumeFromOverlay(reason: reason);
        avatar.setRenderIdle(
          phase != LessonPhase.playing && phase != LessonPhase.feedback,
        );
      }
    }());
  }

  Future<void> get released => _release ?? Future<void>.value();

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _pendingReaction = null;
    _voiceChoices.clear();
    _namedMoments.clear();
    avatar.setRenderIdle(true);
    _generation++;
    final interrupted = _activeClip?.interrupted;
    if (interrupted != null && !interrupted.isCompleted) interrupted.complete();
    final paused = _pauseRelease;
    _pauseRelease = null;
    _pauseReasons.clear();
    if (paused != null && !paused.isCompleted) paused.complete();
    speaking.wordFeedback.removeListener(_marks);
    speaking.voiceDetected.removeListener(_voice);
    _release = Future.wait<void>([speaking.release(), _player.release()])
        .then((_) {});
    boardState.dispose();
    lessonReview.dispose();
    super.dispose();
  }
}
