import 'dart:async';
import 'dart:convert';
import '../../../core/classroom_perf.dart';

import 'package:flutter/foundation.dart';

import '../../../core/avatar/scene/automatic_reader.dart';
import '../../auth/auth_api.dart';
import '../domain/course_catalog.dart';
import '../domain/teaching_engine.dart';
import 'lesson_controller.dart';

/// A board belongs to a teaching stage; audio changes only its speaking state.
class TeachingEngineController extends LessonController {
  TeachingEngineController({
    required this.api,
    required this.avatar,
    required String id,
    required this.onSelect,
    AutomaticReader Function(TeachingEngineController)? readerFactory,
    this.feedbackDelay = const Duration(milliseconds: 650),
    this.narrationGap = const Duration(milliseconds: 900),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    courseId = id;
    reader =
        readerFactory?.call(this) ??
        AutomaticReader.classroom(
          (p) => api.origin.resolve(p),
          (s, m) {
            if (closed) return;
            automaticReading = reader.enabled;
            automaticStarting = s == 'starting';
            if (s == 'error') {
              automaticState = 'error';
              automaticFeedback = m;
            }
            notifyListeners();
          },
          onSignal: (v) {
            if (!closed && micLevel != v) {
              micLevel = v;
              notifyListeners();
            }
          },
          onUtterance: acceptUtterance,
          onTranscript: (text) {
            if (closed || coursePaused || playing || answering ||
                automaticState != 'waiting' || text == liveTranscript)
              return;
            liveTranscript = text;
            notifyListeners();
          },
        );
  }
  final AuthApi api;
  final LessonController avatar;
  final Future<void> Function(String) onSelect;
  final Duration feedbackDelay, narrationGap;
  final DateTime Function() _now;
  late final AutomaticReader reader;
  Map<String, dynamic> document = {}, learningSummary = {};
  final steps = <Map<String, dynamic>>[],
      audio = <String, Map<String, dynamic>>{};
  final visits = <String, String>{},
      review = <String, String>{},
      reviewTypes = <String, String>{},
      achievements = <String, String>{},
      spokenExamples = <String, String>{};
  final wordEvidence = <String>{}, firstPass = <String>{};
  final attemptsByStep = <String, int>{};
  Future<void> saves = Future.value();
  Future<void>? _summaryLoad;
  bool _retryingInput = false;
  Map<String, dynamic>? repair, lastTiming;
  List<dynamic> board = [], _queue = [];
  bool closed = false, answering = false, _previewing = false;
  bool _practiceNeeded = true;
  bool _manualNavigation = false;
  bool _pausedPlaying = false;
  double _pausedSeconds = 0;
  List<dynamic> _pausedQueue = [];
  String _pausedAfter = 'rest';
  // A completed teaching turn can still be waiting to advance. Preserve that
  // intent separately from audio playback and speech capture when interrupted.
  Duration? _advanceRemaining;
  DateTime? _advanceStarted;
  List<dynamic>? _interruptedQueue;
  String _interruptedAfter = '';
  double _interruptedSeconds = 0;
  double _currentAudioStartSeconds = 0;
  int epoch = 0, answerSerial = 0, _queueIndex = 0;
  int _queueSerial = 0;
  String chosenPrompt = '',
      activeAudioId = '',
      activeAudioText = '',
      activeAudioLanguage = '',
      _afterQueue = 'idle';
  String? assistedAttempt, selectedReviewSource;
  Map<String, dynamic> get currentCard => steps[coursePosition];
  bool get hasSpeechTarget =>
      chosenPrompt.isNotEmpty && (currentCard['answers'] as List).isNotEmpty &&
      currentCard['summary'] != true && _practiceNeeded;
  String get fullPrompt => chosenPrompt;
  bool valid(int token) => !closed && !coursePaused && token == epoch;
  @override
  CourseInfo get activeCourse =>
      CourseInfo(courseId, '', document['title'] ?? '', document['goal'] ?? '');
  @override
  CourseInfo? get nextCourse => null;
  @override
  Future<void> selectCourse(String id) => onSelect(id);
  @override
  double get courseProgress {
    if (steps.isEmpty) return 0;
    final position = coursePosition +
        (currentCard['summary'] == true ? reviewPage : 0);
    final last = steps.length + reviewPageCount - 2;
    return last <= 0 ? 1 : (position / last).clamp(0.0, 1.0);
  }
  @override
  int get reviewPageCount => super.reviewPageCount + 1;
  @override
  bool get canNavigateForward =>
      currentCard['summary'] != true || reviewPage < reviewPageCount - 1;
  @override
  bool get canNavigateBackward =>
      coursePosition > 0 ||
      currentCard['summary'] == true && reviewPage > 0;
  @override
  String get forwardNavigationLabel => currentCard['summary'] == true
      ? '下一页单词'
      : '跳过当前小段';
  @override
  String get backwardNavigationLabel =>
      currentCard['summary'] == true && reviewPage > 0 ? '上一页单词' : '返回上一小段';
  @override
  Map<String, dynamic>? get teachingCard => !ready
      ? null
      : {
          ...currentCard,
          'board': board,
          if (!_previewing && playing && currentCard['audioFocus'] is Map)
            'focus': currentCard['audioFocus'][activeAudioId] ?? currentCard['focus'],
          'capturingSpeech': !coursePaused && !playing && !answering &&
              automaticState == 'waiting' && reader.enabled &&
              !reader.playing && !reader.busy && hasSpeechTarget,
          'speechInputUnavailable': hasSpeechTarget && !reader.enabled &&
              !coursePaused && !playing && automaticState == 'error' &&
              _afterQueue == 'listen',
          'display': courseDisplay,
          'targetDisplay': fullPrompt,
          'speechInstruction': ((selectedReviewSource == null ? currentCard : steps.firstWhere((s) => s['id'] == selectedReviewSource))['speechInstruction'] as String?) ?? '',
          'repair': repair,
          'summary': currentCard['summary'] == true,
          'paused': coursePaused,
          'manualNavigation': _manualNavigation,
          'state': automaticState,
          'feedback': automaticFeedback,
          'learningSummary': learningSummary,
          'review': review.values.toList(),
          'achievements': {...achievements},
          'timings': lastTiming,
          'hasSpeechTarget': hasSpeechTarget,
          'reviewSource': selectedReviewSource,
        };
  Future<Map<String, dynamic>> request(
    String route, {
    Map<String, dynamic>? data,
  }) => api.request(
    'learning/pilot/$route',
    method: data == null ? 'GET' : 'POST',
    data: data == null
        ? null
        : {'revision': document['revision'], 'course': courseId, ...data},
  );
  Future<void> initialize() async {
    document = await request('course?course=$courseId');
    TeachingEngineDocument.validate(document);
    steps.addAll(
      (document['steps'] as List).map((s) => Map<String, dynamic>.from(s)),
    );
    for (final v in document['visits'] as List) {
      visits[v['step']] = v['outcome'];
    }
    for (final e in document['flowEvidence'] as List? ?? []) {
      recordEvidence(Map<String, dynamic>.from(e), step: e['step']);
    }
    final first = steps.indexWhere((s) => !visits.containsKey(s['id']));
    coursePosition = first < 0 ? 0 : first;
    courseTotal = steps.length;
    courseChapter = '试教 · ${document['title']}';
    prepareStage();
    if (currentCard['summary'] == true) {
      learningSummary = {};
      unawaited(loadSummary().catchError((Object _) {}));
    }
    ready = true;
    notifyListeners();
  }

  void recordEvidence(Map<String, dynamic> r, {required String step}) {
    attemptsByStep[step] = (attemptsByStep[step] ?? 0) + 1;
    if (r['status'] != 'passed') firstPass.remove(step);
    if (['repair', 'assisted', 'guided-complete'].contains(r['status'])) {
      review[step] =
          '${r['word'] ?? '当前表达'}${r['type'] == 'structure' ? '（结构）' : ''}';
      reviewTypes[step] = r['type'] ?? 'pronunciation';
    }
    if (r['status'] != 'passed' || r['returnToSentence'] == true) return;
    achievements[step] = r['evidenceLevel'] ?? 'supported-expression';
    if (r['heard'] is String) spokenExamples[step] = r['heard'];
    if (attemptsByStep[step] == 1) firstPass.add(step);
    if (r['evidenceLevel'] != 'assisted') {
      review.remove(step);
      review.remove(r['reviewSource']);
      reviewTypes.remove(step);
      reviewTypes.remove(r['reviewSource']);
      for (final w in r['wordFeedback'] as List? ?? []) {
        if (w['status'] == 'good') wordEvidence.add(w['word']);
      }
    }
  }

  bool conditionNeeded(Map condition) {
    if (condition['unknown'] is String)
      return !wordEvidence.contains(condition['unknown']);
    if (condition['smooth'] is List)
      return (condition['smooth'] as List).every(firstPass.contains) &&
          (!(condition['anySmooth'] is List) ||
              (condition['anySmooth'] as List).any(firstPass.contains)) &&
          (condition['words'] as List).every(wordEvidence.contains);
    return true;
  }

  String normalized(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z ]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  void prepareStage() => classroomMeasure('prepare-stage', _prepareStage);
  void _prepareStage() {
    final card = currentCard;
    _practiceNeeded = card['practiceCondition'] is! Map ||
        conditionNeeded(card['practiceCondition']);
    courseStep = card['summary'] == true ? 'summary' : card['id'];
    chosenPrompt = card['display'] ?? '';
    board = List<dynamic>.from(card['board']);
    selectedReviewSource = null;
    if (card['preferSuccessful'] is List) {
      for (final id in card['preferSuccessful']) {
        if (!achievements.containsKey(id) || achievements[id] == 'assisted')
          continue;
        final spoken = spokenExamples[id];
        if (spoken == null) continue;
        final candidate = (card['answers'] as List)
            .where((a) => normalized(a) == normalized(spoken))
            .firstOrNull;
        if (candidate != null) {
          chosenPrompt = candidate;
          break;
        }
      }
      board = List<dynamic>.from(
        card['expressionBoards'][chosenPrompt] ?? board,
      );
    }
    if (card['expressionFrom'] is String) {
      final expression = spokenExamples[card['expressionFrom']];
      if (expression != null) {
        final boards = card['expressionBoards'] as Map;
        final match = boards.keys
            .where((k) => normalized(k) == normalized(expression))
            .firstOrNull;
        if (match != null) board = List<dynamic>.from(boards[match]);
      }
      if (board.isEmpty)
        board = List<dynamic>.from(card['emptyExpressionBoard'] ?? []);
    }
    if (card['reviewTarget'] == true) {
      final candidates = (card['reviewCandidates'] as List)
          .where(review.containsKey).toList();
      final priority = card['reviewPriority'] as List? ?? [];
      selectedReviewSource = [
        for (final type in priority)
          ...candidates.where((id) => reviewTypes[id] == type),
        ...candidates,
      ].firstOrNull;
      chosenPrompt = selectedReviewSource == null
          ? ''
          : steps.firstWhere((s) => s['id'] == selectedReviewSource)['display'];
      if (selectedReviewSource != null && card['reviewUseSourceBoard'] == true) {
        board = List<dynamic>.from(steps.firstWhere(
          (s) => s['id'] == selectedReviewSource)['board']);
      }
    }
    courseDisplay = chosenPrompt;
    courseText = card['body'];
  }

  Future<void> save(String outcome, {String? attempt}) {
    final id = currentCard['id'] as String;
    return saves = saves.catchError((Object _) {}).then((_) async {
      await request(
        'progress',
        data: {
          'step': id,
          'outcome': outcome,
          if (attempt != null) 'attempt': attempt,
        },
      );
      visits[id] = outcome;
    });
  }

  void queueSave(String outcome, {String? attempt}) {
    unawaited(
      save(outcome, attempt: attempt).catchError((Object _) {
        if (!closed) {
          automaticFeedback = '当前进度暂未保存，请检查网络。';
          notifyListeners();
        }
      }),
    );
  }

  Future<void> flushProgress() => saves;
  @override
  void playCourse({
    String style = 'adult',
    bool restart = false,
    bool skip = false,
  }) {
    if (!ready || !avatar.ready || closed) return;
    avatar.unlockCurriculumAudio();
    courseMode = true;
    reader.playing = true;
    final captureReady = reader.enabled ? Future<void>.value() : reader.start();
    if (coursePaused && !restart) {
      coursePaused = false;
      final t = ++epoch;
      if (_advanceRemaining != null) {
        unawaited(_advanceAfterGap(t, _advanceRemaining!));
      } else if (_pausedPlaying) {
        playing = true;
        unawaited(runQueue(_pausedQueue, _pausedAfter, t, startSeconds: _pausedSeconds));
      } else if (hasSpeechTarget) {
        unawaited(captureReady.then((_) { if (valid(t)) waitForSpeech(t); }));
      } else {
        playing = false;
        automaticState = 'rest';
        notifyListeners();
      }
      return;
    }
    coursePaused = false;
    if (restart) coursePosition = 0;
    unawaited(enter());
  }

  Future<void> enter({
    bool manualNavigation = false,
    bool returnToListeningPage = false,
  }) async {
    _clearAdvance();
    _manualNavigation = manualNavigation;
    _interruptedQueue = null;
    _previewing = false;
    final t = ++epoch;
    avatar.stopCurriculumAudio();
    reader.playing = true;
    repair = null;
    assistedAttempt = null;
    answering = false;
    wordFeedback = [];
    liveTranscript = '';
    automaticFeedback = '';
    activeAudioId = activeAudioText = activeAudioLanguage = '';
    reviewPage = 0;
    prepareStage();
    if (!manualNavigation && currentCard['condition'] is Map &&
        !conditionNeeded(currentCard['condition'])) {
      queueSave('not-needed');
      if (coursePosition < steps.length - 1) {
        coursePosition++;
        await enter();
      }
      return;
    }
    if (currentCard['summary'] == true) {
      learningSummary = {};
      unawaited(loadSummary().catchError((Object _) {}));
    }
    playing = true;
    automaticState = 'listening';
    reader.target('', 'narration:$t');
    notifyListeners();
    final ids = [
      ...(_practiceNeeded ? currentCard['beforeAudio'] : currentCard['knownAudio']) as List,
      if (selectedReviewSource != null) ...currentCard['reviewAudio'] as List,
    ];
    await runQueue(
      ids,
      currentCard['summary'] == true
          ? 'finish'
          : hasSpeechTarget
          ? 'listen'
          : returnToListeningPage
          ? 'rest'
          : !_practiceNeeded
          ? 'known'
          : currentCard['holdAfter'] == true
          ? 'rest'
          : 'heard',
      t,
    );
  }

  void waitForSpeech(int t) {
    if (!valid(t) || !hasSpeechTarget) return;
    reader.target(repair?['target'] ?? chosenPrompt, 'trial:$t');
    answerSerial++;
    answering = false;
    reader.resumeCapture();
    playing = false;
    automaticState = 'waiting';
    automaticReading = reader.enabled;
    if (!reader.enabled && !automaticStarting) {
      automaticState = 'error';
      automaticFeedback = '请允许麦克风，再点人物继续。可以先看提示、听示范。';
    }
    avatar.setCurriculumPhase('listen');
    notifyListeners();
  }

  @override
  Future<void> retrySpeechInput() async {
    if (closed || _retryingInput || coursePaused || playing || answering ||
        automaticState != 'error' || !hasSpeechTarget || _afterQueue != 'listen') {
      return;
    }
    final t = epoch;
    _retryingInput = true;
    try {
      if (!reader.enabled) await reader.start();
      if (!valid(t)) return;
      automaticFeedback = '';
      waitForSpeech(t);
    } finally {
      _retryingInput = false;
    }
  }

  final _pendingAudio = <String, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> audioFor(String id) async {
    if (audio.containsKey(id)) return audio[id]!;
    return _pendingAudio.putIfAbsent(id, () async {
      try {
        final asset = Map<String, dynamic>.from(
          (await request(
            'audio?course=$courseId&id=${Uri.encodeComponent(id)}',
          ))['asset'],
        );
        // The course document owns the accepted revision; an audio response
        // cannot select its own expected version.
        asset['expectedRevision'] = document['revision'];
        if (!closed) audio[id] = asset;
        return asset;
      } finally {
        _pendingAudio.remove(id);
      }
    });
  }

  void _warmNeighborAudio() {
    for (final position in [coursePosition - 1, coursePosition + 1]) {
      if (position < 0 || position >= steps.length) continue;
      final clips = steps[position]['beforeAudio'] as List;
      if (clips.isNotEmpty) {
        unawaited(
          audioFor(clips.first as String)
              .then<void>((_) {}, onError: (Object _) {}),
        );
      }
    }
  }

  Future<void> runQueue(
    List<dynamic> ids,
    String after,
    int t, {
    double startSeconds = 0,
  }) async {
    final serial = ++_queueSerial;
    bool current() => valid(t) && serial == _queueSerial;
    _queue = List.of(ids);
    _queueIndex = 0;
    _afterQueue = after;
    reader.playing = true;
    playing = true;
    var opened = false;
    void open() {
      if (!opened && current()) {
        opened = true;
        waitForSpeech(t);
      }
    }

    if (after == 'listen') reader.target(repair?['target'] ?? chosenPrompt, 'trial:$t');
    try {
      for (var i = 0; i < ids.length; i++) {
        if (!current()) return;
        _queueIndex = i;
        _currentAudioStartSeconds = i == 0 ? startSeconds : 0;
        final item = await audioFor(ids[i]);
        if (!current()) return;
        if (after != 'preview' && i == 0) _warmNeighborAudio();
        activeAudioId = ids[i];
        activeAudioText = item['text'] ?? '';
        activeAudioLanguage = item['language'] ?? '';
        notifyListeners();
        await avatar.playCurriculumAudio({
          ...item,
          if (i == 0 && startSeconds > 0) 'startSeconds': startSeconds,
          'teachingPhase': repair == null ? 'demonstrate' : 'support',
          if (after == 'listen' && i == ids.length - 1)
            'onSpeechReady': open,
        });
        if (!current()) return;
        _queueIndex = i + 1;
      }
      if (!current()) return;
      activeAudioId = activeAudioText = activeAudioLanguage = '';
      if (after == 'listen') {
        open();
        return;
      }
      if (after == 'preview') return;
      playing = false;
      if (after == 'finish') {
        await finish(t);
        return;
      }
      if (after == 'known') {
        queueSave('heard');
        if (currentCard['afterBoard'] is List) board = List.of(currentCard['afterBoard']);
        notifyListeners();
        await runQueue(currentCard['afterAudio'] ?? [], 'advance', t);
        return;
      }
      if (after == 'heard' || after == 'rest') queueSave('heard');
      if (after == 'rest' || after == 'idle') {
        automaticState = 'rest';
        avatar.setCurriculumPhase('listen');
        notifyListeners();
        return;
      }
      await _advanceAfterGap(t, after == 'advance' ? feedbackDelay : narrationGap);
    } catch (_) {
      if (current()) {
        playing = false;
        automaticState = 'error';
        automaticFeedback = '这一段暂时未能播放，点人物重试，或用右箭头继续。';
        notifyListeners();
      }
    }
  }

  void _clearAdvance() {
    _advanceRemaining = null;
    _advanceStarted = null;
  }

  void _suspendAdvance() {
    final remaining = _advanceRemaining, started = _advanceStarted;
    if (remaining == null || started == null) return;
    final elapsed = _now().difference(started);
    _advanceRemaining = elapsed >= remaining ? Duration.zero : remaining - elapsed;
    _advanceStarted = null;
  }

  Future<void> _advanceAfterGap(int t, Duration remaining) async {
    if (!valid(t)) return;
    playing = false;
    reader.playing = true;
    _advanceRemaining = remaining;
    _advanceStarted = _now();
    await Future<void>.delayed(remaining);
    if (!valid(t)) return;
    _clearAdvance();
    coursePosition++;
    await enter();
  }

  Future<void> acceptUtterance(Uint8List wav) async {
    if (closed || coursePaused || playing || answering || !hasSpeechTarget) return;
    final t = epoch, serial = ++answerSerial;
    answering = true;
    reader.playing = true;
    automaticState = 'processing';
    notifyListeners();
    try {
      final r = await request(
        'oral',
        data: {
          'step': currentCard['id'],
          'attempt': 'trial-${DateTime.now().microsecondsSinceEpoch}-$t',
          'wav': base64Encode(wav),
          if (repair != null) 'repair': repair!['repair'],
          if (assistedAttempt != null) 'assistance': assistedAttempt,
          'reference': repair?['target'] ?? chosenPrompt,
          'hint': 'full',
        },
      );
      if (!valid(t) || answerSerial != serial) return;
      lastTiming = {...?r['timings'] as Map?, ...reader.lastCaptureTimings};
      if (r['heard'] is String && (r['heard'] as String).isNotEmpty) {
        liveTranscript = r['heard'];
      }
      final branches = currentCard['responseBranches'] as List?;
      final branch = branches?.whereType<Map>().where(
        (b) => b['id'] == r['responseBranch'],
      ).firstOrNull;
      if (branches != null && r['status'] == 'passed' &&
          r['returnToSentence'] != true && branch == null) {
        automaticFeedback = '这句我没听明白，可以再说一次吗？';
        waitForSpeech(t);
        return;
      }
      recordEvidence(r, step: currentCard['id']);
      wordFeedback = (r['wordFeedback'] as List? ?? [])
          .map((w) => Map<String, dynamic>.from(w))
          .toList();
      automaticFeedback = r['message'] ?? '';
      switch (r['status']) {
        case 'passed':
          repair = null;
          if (r['returnToSentence'] == true) {
            courseDisplay = chosenPrompt;
            automaticState = 'return';
            notifyListeners();
            await runQueue(r['audio'] ?? [], 'listen', t);
          } else {
            automaticState = 'success';
            avatar.setCurriculumPhase('success');
            queueSave(
              r['evidenceLevel'] == 'assisted' ? 'assisted' : 'passed',
              attempt: r['attempt'],
            );
            final afterBoard = branch?['afterBoard'] ?? currentCard['afterBoard'];
            if (afterBoard is List) board = List.of(afterBoard);
            notifyListeners();
            await runQueue(branch?['afterAudio'] ?? currentCard['afterAudio'] ?? [], 'advance', t);
          }
        case 'repair':
          repair = Map<String, dynamic>.from(r);
          courseDisplay = r['target'];
          automaticState = 'correction';
          notifyListeners();
          await runQueue(r['audio'] ?? [], 'listen', t);
        case 'assisted':
          assistedAttempt = r['attempt'];
          repair = null;
          courseDisplay = chosenPrompt;
          automaticState = 'assisted';
          notifyListeners();
          await runQueue(r['audio'] ?? [], 'listen', t);
        case 'guided-complete':
          queueSave('assisted', attempt: r['attempt']);
          repair = null;
          await runQueue(r['responseAudio'] ?? [], 'advance', t);
        case 'unclear' when branches != null && (r['audio'] as List?)?.isNotEmpty == true:
          automaticState = 'listening';
          await runQueue(r['audio'], 'listen', t);
        default:
          waitForSpeech(t);
      }
    } catch (e) {
      if (valid(t) && serial == answerSerial) {
        playing = false;
        automaticState = 'error';
        automaticFeedback = e is AuthFailure
            ? e.message
            : '这次请求未完成，不算读错。请检查网络后再试。';
        if (currentCard['answerLane'] == true) {
          waitForSpeech(t);
          return;
        }
        reader.playing = false;
        notifyListeners();
      }
    } finally {
      if (valid(t) && serial == answerSerial) answering = false;
    }
  }

  Future<void> loadSummary() => _summaryLoad ??= (() async {
    try {
      await saves;
      if (closed) return;
      final result = await request('summary?course=$courseId');
      if (closed) return;
      learningSummary = result;
      notifyListeners();
    } finally {
      _summaryLoad = null;
    }
  })();

  Future<void> finish(int t) async {
    try {
      await saves;
      if (!valid(t)) return;
      if (learningSummary.isEmpty) await loadSummary();
      if (!valid(t)) return;
      final ids = learningSummary['audio'] as List? ?? [];
      if (ids.isNotEmpty) await runQueue(ids, 'idle', t);
      if (!valid(t)) return;
      queueSave('heard');
      await reader.stop();
      if (!valid(t)) return;
      playing = false;
      automaticState = 'success';
      avatar.setCurriculumPhase('finish');
      notifyListeners();
    } catch (_) {
      if (valid(t)) {
        automaticFeedback = '本次小结暂未同步，可以先查看完整词表。';
        playing = false;
        notifyListeners();
      }
    }
  }

  @override
  void navigateCourse(int direction) {
    if (closed || direction == 0) return;
    if (currentCard['summary'] == true) {
      if (direction > 0 && reviewPage < reviewPageCount - 1 ||
          direction < 0 && reviewPage > 0) {
        _clearAdvance();
        epoch++;
        answerSerial++;
        _interruptedQueue = null;
        _previewing = false;
        answering = playing = false;
        reader.playing = true;
        reader.target('', 'navigate:$epoch');
        avatar.stopCurriculumAudio();
        automaticState = 'rest';
        activeAudioId = activeAudioText = activeAudioLanguage = '';
        reviewPage += direction > 0 ? 1 : -1;
        notifyListeners();
        return;
      }
      if (direction > 0) return;
    }
    if (direction < 0 && coursePosition == 0) return;
    _clearAdvance();
    epoch++;
    _interruptedQueue = null;
    _previewing = false;
    answerSerial++;
    reader.playing = true;
    reader.target('', 'navigate:$epoch');
    avatar.stopCurriculumAudio();
    if (direction > 0 && !visits.containsKey(currentCard['id']))
      queueSave('skipped');
    coursePosition += direction > 0 ? 1 : -1;
    coursePaused = false;
    answering = false;
    if (!reader.enabled) unawaited(reader.start());
    unawaited(enter(
      manualNavigation: true,
      returnToListeningPage: direction < 0,
    ));
  }

  @override
  void pauseCourse() {
    if (closed || coursePaused) return;
    _suspendAdvance();
    _pausedPlaying = playing;
    _pausedQueue = List.of(_interruptedQueue ?? _queue.skip(_queueIndex).toList());
    _pausedAfter = _interruptedQueue != null ? _interruptedAfter : _afterQueue;
    final position = _interruptedQueue != null ? _interruptedSeconds : avatar.curriculumAudioSeconds;
    _pausedSeconds = position < _currentAudioStartSeconds ? _currentAudioStartSeconds : position;
    if (_pausedAfter == 'preview' && _interruptedQueue == null) {
      _pausedPlaying = false;
      _pausedQueue = [];
    }
    _previewing = false;
    _interruptedQueue = null;
    epoch++;
    answerSerial++;
    coursePaused = true;
    playing = false;
    answering = false;
    reader.playing = true;
    avatar.stopCurriculumAudio();
    unawaited(reader.stop());
    notifyListeners();
  }

  @override
  void replayLesson() {
    if (answering) return;
    if (coursePaused || !courseMode) {
      playCourse();
      return;
    }
    avatar.unlockCurriculumAudio();
    if (!reader.enabled) unawaited(reader.start());
    if (_interruptedQueue != null) {
      final remaining = _interruptedQueue!;
      final after = _interruptedAfter;
      _interruptedQueue = null;
      final t = ++epoch;
      avatar.stopCurriculumAudio();
      unawaited(runQueue(remaining, after, t));
    } else if (playing || _previewing) {
      return;
    } else if (repair != null) {
      final t = ++epoch;
      avatar.stopCurriculumAudio();
      unawaited(runQueue(repair!['audio'] ?? [], 'listen', t));
    } else if (automaticState == 'error') {
      final t = ++epoch;
      unawaited(runQueue(_queue.skip(_queueIndex).toList(), _afterQueue, t));
    }
  }

  @override
  void previewWord(String text) {
    final map = document['englishIds'] as Map;
    final alias =
        (document['previewAliases'] as Map? ?? {})[text.toLowerCase()];
    final id = map[alias ?? text] ?? map[text.toLowerCase()];
    if (id != null) {
      unawaited(preview([id]));
    }
  }

  @override
  void previewIpa(String symbol) {
    unawaited(previewPhoneme(symbol));
  }

  Future<void> previewPhoneme(String symbol) async {
    if (closed || coursePaused || answering && _advanceRemaining == null) return;
    final original = epoch;
    try {
      final key = 'ipa:$symbol';
      audio[key] = {'kind': 'local-phonetic-reference', 'symbol': symbol};
      await preview([key]);
    } catch (_) {
      if (valid(original)) {
        automaticFeedback = '这个音标暂时没有独立声音。';
        notifyListeners();
      }
    }
  }

  Future<void> preview(List<dynamic> ids) async {
    if (closed || coursePaused || answering && _advanceRemaining == null) return;
    _suspendAdvance();
    if (!_previewing && playing) {
      _interruptedQueue = _queue.skip(_queueIndex).toList();
      _interruptedAfter = _afterQueue;
      _interruptedSeconds = avatar.curriculumAudioSeconds;
      // During metadata/seek loading the player still reports zero. Preserve
      // the pending resume position if another tap arrives in that interval.
      if (_interruptedSeconds < _currentAudioStartSeconds) {
        _interruptedSeconds = _currentAudioStartSeconds;
      }
    }
    final waiting = _interruptedQueue == null && hasSpeechTarget;
    final t = ++epoch;
    _previewing = true;
    reader.playing = true;
    avatar.unlockCurriculumAudio();
    avatar.stopCurriculumAudio();
    try {
      await runQueue(ids, 'preview', t);
      if (!valid(t)) return;
      _previewing = false;
      if (_advanceRemaining != null) {
        answering = false;
        await _advanceAfterGap(t, _advanceRemaining!);
      } else if (_interruptedQueue != null) {
        final remaining = _interruptedQueue!;
        final after = _interruptedAfter;
        _interruptedQueue = null;
        await runQueue(remaining, after, t, startSeconds: _interruptedSeconds);
      } else if (waiting) {
        _queue = [];
        _queueIndex = 0;
        _afterQueue = 'listen';
        waitForSpeech(t);
      } else {
        playing = false;
        _queue = _interruptedQueue ?? [];
        _queueIndex = 0;
        _afterQueue = _interruptedQueue == null ? 'rest' : _interruptedAfter;
        automaticState = 'rest';
        reader.playing = true;
        notifyListeners();
      }
    } finally {
      if (valid(t)) _previewing = false;
    }
  }

  @override
  String? teachingWordClass(String word) {
    final key = word.toLowerCase();
    for (final block in board) {
      if (block is Map &&
          (block['text'] as String?)?.toLowerCase() == key &&
          block['wordClass'] is String) {
        return block['wordClass'] as String;
      }
    }
    return ((currentCard['wordClasses'] as Map? ?? {})[key] ??
            (document['wordClasses'] as Map? ?? {})[key])
        as String?;
  }

  @override
  String reviewIpa(String word) =>
      (document['words'] as List)
          .where(
            (w) => (w['word'] as String).toLowerCase() == word.toLowerCase(),
          )
          .firstOrNull?['ipa'] ??
      '';
  @override
  List<String> get courseReviewWords =>
      (document['words'] as List).map((w) => w['word'] as String).toList();
  @override
  void dispose() {
    closed = true;
    _clearAdvance();
    epoch++;
    audio.clear();
    _pendingAudio.clear();
    _interruptedQueue = null;
    unawaited(reader.dispose());
    avatar.stopCurriculumAudio();
    super.dispose();
  }
}
