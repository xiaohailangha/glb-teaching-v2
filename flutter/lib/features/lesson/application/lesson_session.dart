import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatar/scene/step_playback_contract.dart';
import '../../../core/avatar/scene/trial_motion.dart';

import '../../auth/auth_api.dart';
import '../domain/course_catalog.dart';
import '../presentation/weather_atmosphere.dart';
import 'lesson_controller.dart';
import 'lesson_review_stream.dart';
import 'review_replay_links.dart';
import 'speaking_session.dart';
import 'trial_wake_listener.dart';
import 'step_board_state.dart';
import 'step_haptics.dart';
import 'step_player.dart';
import 'step_address_prefix.dart';
import 'leo_classroom_address.dart';
import 'trial_feedback_deck.dart';
import 'trial_feedback_bank.dart';
import 'trial_atmosphere.dart';
import 'trial_classroom_effects.dart';
import 'trial_memory.dart';
import 'trial_voice_postcard.dart';
import 'trial_voice_capsule.dart';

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
    this.feedbackBank,
    this.readyAddresses,
    TrialFeedbackDeck? addressDeck,
    this.openRetryPools = const {},
    TrialFeedbackDeck? openRetryDeck,
    LeoClassroomAddress? leoAddress,
    StepHaptics? haptics,
    MotionDeck? motionDeck,
    this.classroomEffects,
    this.memory,
    this.previewReunion = false,
    this.previewGreeting,
    this.localNow = DateTime.now,
    this.voiceCapsule,
    this.previewCapsule = false,
    this.inSnow,
    this.snowChance,
    this.snowMomentDelay = const Duration(milliseconds: 1100),
    this.onSnowEasterEgg,
    this.onAtmosphereEasterEgg,
    bool? wakeEnabled,
    bool manualWake = false,
    this.idleNudgeDelay = const Duration(milliseconds: 7500),
    this.wordPlaybackGap = const Duration(milliseconds: 800),
    this.initialStepIndex = 0,
    this.onStepEntered,
    this.onStepSkipped,
    this.onCourseCompleted,
    this.onPracticeSettled,
    StepPlayer Function(StepBoardState)? playerFactory,
    SpeakingSession Function(
      void Function(SpeakingResult),
      void Function(String),
    )?
    speakingFactory,
  }) : _haptics = haptics ?? createStepHaptics(),
       _motions = motionDeck ?? MotionDeck(),
       _leoAddress = leoAddress ?? LeoClassroomAddress(trialMode: true),
       _openRetryDeck = openRetryDeck ?? TrialFeedbackDeck(openRetryPools) {
    if (addressDeck != null) _addresses = addressDeck;
    courseId = lesson['id'] as String;
    ready = true;
    _player =
        playerFactory?.call(boardState) ??
        StepPlayer(
          avatar: avatar,
          api: api,
          root: root,
          board: boardState,
          feedbackBank: feedbackBank,
        );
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
          enableSnowEasterEgg: onSnowEasterEgg != null,
          retryText: (category) =>
              _publicDeck?.reserve(category)?.clip['speech']?['text']
                  as String?,
        );
    speaking.wordFeedback.addListener(_marks);
    speaking.voiceDetected.addListener(_voice);
    speaking.active.addListener(_scheduleIdleNudge);
    speaking.micLevel.addListener(_micChanged);
    if (wakeEnabled != null) {
      _wake = TrialWakeListener(
        origin: api.origin,
        client: api.client,
        onEgg: applyWakeEgg,
        manualOnly: manualWake,
        enabled: wakeEnabled,
      );
      speaking.setWakeFrameListener(_receiveWakeFrame);
      speaking.active.addListener(_wakeAnswerChanged);
    }
    _player.onPlaybackChanged = (playing) {
      speaking.setTeacherPlaying(playing);
      _wake?.setTeacherPlaying(playing);
      if (playing) avatar.stopTrialIdle();
    };
    _player.onClipStarted = _clipStarted;
  }
  final LessonController avatar;
  final AuthApi api;
  final Uri root;
  final Map<String, dynamic> lesson;
  final String nickname;
  final TrialFeedbackBank? feedbackBank;
  final Map<String, dynamic>? Function()? readyAddresses;
  TrialFeedbackDeck? get _publicDeck => feedbackBank?.deck;
  final Map<String, dynamic> openRetryPools;
  final TrialFeedbackDeck _openRetryDeck;
  final LeoClassroomAddress _leoAddress;
  final StepHaptics _haptics;
  final MotionDeck _motions;
  TrialWakeListener? _wake;
  final VoidCallback? onSnowEasterEgg;
  final ValueChanged<WeatherAtmosphereMode>? onAtmosphereEasterEgg;
  final TrialClassroomEffects? classroomEffects;
  final Duration idleNudgeDelay, wordPlaybackGap;
  final int initialStepIndex;
  final void Function(String stepId, {required bool initial})? onStepEntered;
  final void Function(String stepId, String mode)? onStepSkipped;
  final VoidCallback? onCourseCompleted;
  final VoidCallback? onPracticeSettled;
  bool _enteredOnce = false, _completedOnce = false;
  final _nudgesByStep = <String, int>{};
  Timer? _idleNudge, _idleBeatTimer, _pokeThrottle;
  final _idleRandom = math.Random();
  bool _micRaised = false, _scrubbingLeo = false;
  double _leoFocusProgress = 0;
  bool _heardInWindow = false;
  bool _soundEffectsEnabled = true, _hapticsEnabled = true;
  late final TrialFeedbackDeck _feedback = TrialFeedbackDeck(
    Map<String, dynamic>.from(lesson['feedback'] as Map? ?? {}),
  );
  late TrialFeedbackDeck _addresses = TrialFeedbackDeck(
    Map<String, dynamic>.from(lesson['addresses'] as Map? ?? {}),
  );
  final _voiceChoices =
      Map<Map<String, dynamic>, TrialFeedbackChoice>.identity();
  final _addressBytes = Map<Map<String, dynamic>, Uint8List>.identity();
  final _publicChoices = Map<Map<String, dynamic>, String>.identity();
  final _namedMoments = Map<Map<String, dynamic>, LeoMoment>.identity();
  ({String step, int generation, String kind})? _pendingReaction;
  final lessonReview = LessonReviewStream();
  final _retryPending = <String>{};
  final TrialMemory? memory;
  final bool previewReunion;
  final String? previewGreeting;
  final DateTime Function() localNow;
  Future<bool>? _reunion;
  final _retriedThisRun = <String>{};
  TrialVoicePostcard? bestPostcard;
  bool postcardPlaying = false, capsulePlaying = false;
  final TrialVoiceCapsule? voiceCapsule;
  final bool previewCapsule;
  TrialVoiceComparison? voiceComparison;
  int _capsuleEpoch = 0, _capsuleSequence = 0, _displayedComparison = 0;
  Timer? _capsuleGapTimer;
  Completer<void>? _capsuleGap;
  final bool Function()? inSnow;
  final double Function()? snowChance;
  final Duration snowMomentDelay;
  final _snowChecked = <String>{};
  Timer? _snowMomentTimer;
  int _snowMoments = 0, _confidentPraises = 0;
  int _openFailures = 0;
  int _consecutive = 0, _onceStreak = 0, _retryCount = 0;
  bool _opened = false, _reviewRequested = false;
  bool _classroomPrepared = false;
  Future<void>? _audioHandoff, _capturePreparation, _lessonPreparation;
  Future<Map<String, dynamic>?>? _addressPreparation;
  final boardState = StepBoardState();
  late final StepPlayer _player;
  late final SpeakingSession speaking;
  LessonPhase phase = LessonPhase.preparing;
  int _stepIndex = 0, _generation = 0;
  int _previewSerial = 0;
  int _pauseEpoch = 0;
  bool _closed = false;
  final _pauseReasons = <String>{};
  final _settledAttempts = <String>{};
  Completer<void>? _pauseRelease;
  LessonPhase? _pausedPhase;
  _LessonClip? _activeClip;
  Future<void>? _backgroundRelease, _release;
  Future<void>? _captureRelease;
  Future<bool>? _summaryAudioReady;
  bool _summarySpeaking = false, _reviewPreviewPlaying = false;
  bool vocabularyPlaying = false;
  String? vocabularyWord;
  Timer? _wordGapTimer;
  Completer<void>? _wordGap;
  String failure = '';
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
  late final int _lastPracticeIndex = steps.lastIndexWhere(
    (step) => step['practice'] is Map,
  );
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
      phase != LessonPhase.playing &&
          phase != LessonPhase.feedback &&
          phase != LessonPhase.waiting &&
          !_summarySpeaking &&
          !vocabularyPlaying,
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
    return decode(response.bodyBytes, packageVersion);
  }

  static Map<String, dynamic> decode(Uint8List bytes, String packageVersion) {
    final result = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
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

  void warmFeedback() {
    if (_publicDeck != null && !_closed) unawaited(_player.warmFeedback());
  }

  StepAddressPrefix? _prefix(Map<String, dynamic>? pack, String tone) {
    final clip = (pack?['clips']?[tone] as List?)?.firstOrNull;
    if (clip is! Map || clip['text'] != nickname.trim()) return null;
    final hash = clip['audio']?['sha256'];
    final bytes = pack?['bytes']?[hash];
    final visemes = clip['visemes'];
    if (hash is! String || bytes is! Uint8List || visemes is! List) return null;
    return StepAddressPrefix(clip['text'] as String, hash, bytes, visemes);
  }

  void warmAddresses() {
    if (_closed) return;
    final pack = readyAddresses?.call();
    for (final tone in ['cheer', 'warm']) {
      final prefix = _prefix(pack, tone);
      if (prefix != null) unawaited(_player.warmAddress(prefix));
    }
  }

  Future<void> start({
    Future<void>? afterRelease,
    Future<Map<String, dynamic>?>? addressPreparation,
  }) {
    _consecutive = _onceStreak = _retryCount = 0;
    _nudgesByStep.clear();
    _retriedThisRun.clear();
    bestPostcard = null;
    voiceComparison = null;
    _capsuleEpoch++;
    _capsuleSequence = _displayedComparison = 0;
    _confidentPraises = _snowMoments = 0;
    _snowChecked.clear();
    _reunion = memory
        ?.enter(preview: previewReunion)
        .timeout(const Duration(milliseconds: 350), onTimeout: () => false);
    _addressPreparation = addressPreparation;
    _audioHandoff = _player.unlock().then<void>((_) async {
      await afterRelease;
    });
    classroomEffects?.resetPresentation();
    final startAt = steps.isEmpty
        ? 0
        : initialStepIndex.clamp(0, steps.length - 1);
    return _go(startAt);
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
    if (run.purpose == 'leo-poke') return;
    if (run.purpose == 'retry-word' ||
        run.purpose == 'retry-demo' ||
        run.purpose == 'dialogue-context' ||
        (run.purpose == 'lesson' &&
            (run.clip['board']?['en'] as String? ?? '').isNotEmpty)) {
      avatar.trialBoardGlance();
    }
    final reaction = _pendingReaction;
    if (reaction != null &&
        reaction.generation == _generation &&
        reaction.step == currentStep['id']) {
      _pendingReaction = null;
      _act(switch (reaction.kind) {
        'retry' => MotionMoment.support,
        'recovered' || 'celebrate' => MotionMoment.celebrate,
        _ => MotionMoment.pass,
      }, kind: reaction.kind);
    } else if (run.purpose == 'snow-easter-egg') {
      _smileAtSnow();
    } else if (run.purpose == 'comfort-easter-egg') {
      _act(MotionMoment.support);
    } else if (run.purpose == 'lesson' || run.purpose == 'dialogue-context') {
      _act(MotionMoment.explain);
    }
  }

  Future<void>? _preparePool(String category) =>
      feedbackBank?.ensureCategory(category);

  Map<String, dynamic>? _nextFeedback(
    String category, {
    TrialFeedbackDeck? deck,
  }) {
    final activeDeck = deck ?? _publicDeck ?? _feedback;
    final choice = activeDeck.reserve(category);
    if (choice == null) return null;
    _voiceChoices[choice.clip] = choice;
    if (identical(activeDeck, _publicDeck))
      _publicChoices[choice.clip] = category;
    return choice.clip;
  }

  void _marks() {
    wordFeedback = speaking.wordFeedback.value;
    if (wordFeedback.any((word) => word['status'] == 'wrong'))
      avatar.trialBoardGlance();
  }

  void _voice() {
    if (!_closed &&
        speaking.voiceDetected.value &&
        phase == LessonPhase.waiting) {
      _heardInWindow = true;
      _resetLeoCloseUp();
      _cancelIdleNudge();
      _act(MotionMoment.listen, kind: 'listening');
    }
  }

  bool _current(int generation) => !_closed && generation == _generation;

  void setWakeEnabled(bool enabled) => _wake?.setEnabled(enabled);

  bool get _wakeCanCapture =>
      !_closed &&
      _classroomPrepared &&
      phase != LessonPhase.complete &&
      phase != LessonPhase.failed &&
      _pauseReasons.isEmpty &&
      !_micRaised &&
      speaking.wakeCaptureAvailable;

  void _receiveWakeFrame(Uint8List pcm, double probability) {
    if (_wakeCanCapture) _wake?.add(pcm, probability);
  }

  void _wakeAnswerChanged() {
    if (!speaking.active.value) return;
    _wake?.endHold(submit: false);
    _wake?.clear();
  }

  bool beginWakeHold() {
    if (!_wakeCanCapture || _wake?.beginHold() != true) return false;
    _act(MotionMoment.listen, kind: 'listening');
    return true;
  }

  void endWakeHold({required bool submit}) =>
      _wake?.endHold(submit: submit && _wakeCanCapture);

  void applyWakeEgg(String egg) {
    if (_closed || _pauseReasons.isNotEmpty || phase == LessonPhase.complete)
      return;
    final atmosphere = TrialWeather.modeForEasterEgg(egg);
    if (atmosphere == null) return;
    onAtmosphereEasterEgg?.call(atmosphere);
    if (!_player.playing && _activeClip == null && !speaking.active.value) {
      avatar.trialReact(
        'atmospheric-surprise',
        motion: TrialMotion.atmosphericSurprise,
      );
    }
  }

  void _act(MotionMoment moment, {String? kind}) {
    avatar.trialReact(kind ?? moment.name, motion: _motions.next(moment));
  }

  void _smileAtSnow() {
    avatar.trialReact('snow', motion: TrialMotion.atmosphericSurprise);
  }

  bool get _canFocusLeo =>
      !_closed &&
      _pauseReasons.isEmpty &&
      (phase == LessonPhase.playing || waiting) &&
      !speaking.voiceDetected.value &&
      !_micRaised;

  double? beginLeoPinch() {
    if (!_canFocusLeo) return null;
    _scrubbingLeo = true;
    final current = avatar.readTrialCloseUp() ?? _leoFocusProgress;
    _leoFocusProgress = current;
    avatar.scrubTrialCloseUp(current);
    return current;
  }

  void scrubLeoPinch(double start, double scale) {
    if (!_scrubbingLeo || !_canFocusLeo) return;
    final distance = scale >= 1
        ? (scale - 1) / .45 * (1 - start)
        : (scale - 1) / .35 * start;
    final progress = (start + distance).clamp(0.0, 1.0);
    if (progress == _leoFocusProgress) return;
    _leoFocusProgress = progress;
    avatar.scrubTrialCloseUp(progress);
  }

  void endLeoPinch() {
    if (!_scrubbingLeo) return;
    if (!_canFocusLeo) {
      _resetLeoCloseUp();
      return;
    }
    _scrubbingLeo = false;
    final close = _leoFocusProgress >= .35;
    _leoFocusProgress = close ? 1 : 0;
    avatar.setTrialCloseUp(close);
    if (close)
      avatar.trialReact('close-up-shy', motion: TrialMotion.closeUpShy);
  }

  void _resetLeoCloseUp() {
    if (_closed || (!_scrubbingLeo && _leoFocusProgress == 0)) return;
    _scrubbingLeo = false;
    _leoFocusProgress = 0;
    avatar.setTrialCloseUp(false);
  }

  void _micChanged() {
    final level = waiting && speaking.active.value
        ? speaking.micLevel.value.clamp(0.0, 1.0)
        : 0.0;
    final raised = level >= .08;
    if (_micRaised == raised) return;
    _micRaised = raised;
    if (raised) {
      _resetLeoCloseUp();
      avatar.stopTrialIdle();
    } else if (waiting && (_nudgesByStep[currentStep['id']] ?? 0) >= 2) {
      _scheduleIdleNudge();
    }
  }

  void _scheduleIdleBeat() {
    if (_idleBeatTimer != null) return;
    _idleBeatTimer = Timer(
      Duration(milliseconds: 4500 + _idleRandom.nextInt(3501)),
      () {
        _idleBeatTimer = null;
        if (_closed) return;
        if (phase != LessonPhase.preparing &&
            phase != LessonPhase.failed &&
            _pauseReasons.isEmpty &&
            !_micRaised &&
            !_scrubbingLeo &&
            _activeClip == null &&
            !_player.playing &&
            _pendingReaction == null &&
            (!speaking.active.value || speaking.canIdleNudge)) {
          avatar.trialReact('idle-alive', motion: _motions.nextIdleAlive());
        }
        _scheduleIdleBeat();
      },
    );
  }

  void _cancelIdleNudge() {
    avatar.stopTrialIdle();
    _idleNudge?.cancel();
    _idleNudge = null;
    _snowMomentTimer?.cancel();
    _snowMomentTimer = null;
  }

  void _scheduleIdleNudge() {
    _cancelIdleNudge();
    if (_closed ||
        phase != LessonPhase.waiting ||
        _pauseReasons.isNotEmpty ||
        _heardInWindow ||
        !speaking.active.value ||
        _publicDeck == null) {
      if (!waiting || !speaking.active.value) {
        _micRaised = false;
      }
      return;
    }
    final id = currentStep['id'] as String;
    final generation = _generation;
    if ((_nudgesByStep[id] ?? 0) >= 2) {
      return;
    }
    _idleNudge = Timer(idleNudgeDelay, () => unawaited(_nudge(generation, id)));
    if ((_nudgesByStep[id] ?? 0) == 1 &&
        _snowMoments < 2 &&
        !_snowChecked.contains(id) &&
        inSnow?.call() == true) {
      _snowMomentTimer = Timer(
        snowMomentDelay,
        () => _trySnowMoment(generation, id),
      );
    }
  }

  void _trySnowMoment(int generation, String id) {
    _snowMomentTimer = null;
    if (!_current(generation) ||
        !waiting ||
        _pauseReasons.isNotEmpty ||
        _heardInWindow ||
        _micRaised ||
        _activeClip != null ||
        _player.playing ||
        !speaking.canIdleNudge ||
        inSnow?.call() != true ||
        id != currentStep['id'] ||
        _snowMoments >= 2 ||
        !_snowChecked.add(id))
      return;
    if ((snowChance?.call() ?? _idleRandom.nextDouble()) >= .24) return;
    unawaited(_snowMoment(generation, id));
  }

  Future<void> _snowMoment(int generation, String id) async {
    final voice = await _preparePromptVoice(
      generation,
      category: 'snowAmbientChat',
    );
    if (voice == null) return;
    if (!_idleStillCurrent(generation, id) || inSnow?.call() != true) {
      _discardPromptClip(voice.clip);
      return;
    }
    _snowMoments++;
    _cancelIdleNudge();
    await _playSamePromptFeedback(
      voice.clip,
      generation,
      purpose: 'snow-ambient',
      feedbackBytes: voice.bytes,
    );
  }

  bool _idleStillCurrent(int generation, String id) =>
      _current(generation) &&
      phase == LessonPhase.waiting &&
      _pauseReasons.isEmpty &&
      currentStep['id'] == id &&
      !_heardInWindow &&
      !_micRaised &&
      speaking.canIdleNudge;

  Future<void> _nudge(int generation, String id) async {
    if (!_idleStillCurrent(generation, id)) return;
    final voice = await _preparePromptVoice(generation, category: 'idleNudge');
    if (!_idleStillCurrent(generation, id)) {
      _discardPromptClip(voice?.clip);
      return;
    }
    if (voice == null) {
      _scheduleIdleNudge();
      return;
    }
    _nudgesByStep.update(id, (count) => count + 1, ifAbsent: () => 1);
    await _playSamePromptFeedback(
      voice.clip,
      generation,
      purpose: 'idle-nudge',
      feedbackBytes: voice.bytes,
    );
  }

  void pokeLeo(LeoPokeZone zone) {
    if (_closed ||
        phase == LessonPhase.preparing ||
        phase == LessonPhase.failed ||
        _pauseReasons.isNotEmpty ||
        _activeClip != null ||
        _pendingReaction != null ||
        _player.playing ||
        _micRaised ||
        _pokeThrottle != null ||
        (waiting ? !speaking.canIdleNudge : speaking.active.value))
      return;
    _pokeThrottle = Timer(const Duration(milliseconds: 1500), () {
      _pokeThrottle = null;
    });
    final motion = _motions.nextPoke(zone);
    if (!waiting) {
      avatar.trialReact('leo-poke', motion: motion);
      return;
    }
    _cancelIdleNudge();
    unawaited(
      _playSamePromptFeedback(
        null,
        _generation,
        category: 'leoPoke',
        purpose: 'leo-poke',
        pokeMotion: motion,
      ),
    );
  }

  bool startSlowDemo() {
    if (_closed ||
        !waiting ||
        _pauseReasons.isNotEmpty ||
        _activeClip != null ||
        _player.playing ||
        _scrubbingLeo ||
        _micRaised ||
        !speaking.canIdleNudge) {
      return false;
    }
    final practice = currentStep['practice'] as Map?;
    final target = practice?['target'];
    final demoId = practice?['demoClipId'];
    final answers = (practice?['modelAnswers'] as List? ?? const [])
        .whereType<String>();
    final candidate = practice?['mode'] == 'open'
        ? ((lesson['replyClips'] as Map?)?[demoId] ??
              steps.where((step) => step['id'] == demoId).firstOrNull ??
              (lesson['replays'] as Map?)?[demoId] ??
              (answers.isEmpty ? null : _replay(answers.first)))
        : (target is String ? _replay(target) : null);
    if (candidate is! Map<String, dynamic> || !_player.hasClip(candidate)) {
      return false;
    }
    _cancelIdleNudge();
    _leoFocusProgress = 1;
    avatar.setTrialCloseUp(true);
    unawaited(
      _playSamePromptFeedback(
        {...candidate, 'slowReplay': true},
        _generation,
        purpose: 'slow-demo',
      ),
    );
    return true;
  }

  void _discardPromptClip(Map<String, dynamic>? clip) {
    _voiceChoices.remove(clip);
    _publicChoices.remove(clip);
  }

  Future<({Map<String, dynamic> clip, Uint8List? bytes})?> _preparePromptVoice(
    int generation, {
    required String category,
    Map<String, dynamic>? knownClip,
  }) async {
    Map<String, dynamic>? reserved = knownClip;
    var expired = false;
    try {
      return await (() async {
        if (knownClip == null) {
          if (_preparePool(category) case final load?) await load;
        }
        if (expired || !_current(generation)) return null;
        final clip = reserved = knownClip ?? _nextFeedback(category);
        if (clip == null) return null;
        final bytes = _publicChoices.containsKey(clip)
            ? await _player.prepareOptionalFeedback(clip)
            : null;
        if (expired || !_current(generation)) return null;
        return (clip: clip, bytes: bytes);
      })().timeout(const Duration(milliseconds: 1200));
    } catch (_) {
      expired = true;
      _discardPromptClip(reserved);
      return null;
    }
  }

  Future<void> _playSamePromptFeedback(
    Map<String, dynamic>? clip,
    int generation, {
    required String purpose,
    String? category,
    Uint8List? feedbackBytes,
    TrialMotion? pokeMotion,
  }) async {
    final token = speaking.suspendForModel();
    phase = LessonPhase.feedback;
    // A poke reacts on the tap's stack, before any optional media request.
    if (pokeMotion != null) avatar.trialReact('poke', motion: pokeMotion);
    final pokeHaptic = pokeMotion != null && _hapticsEnabled
        ? _haptics.play(StepEffect.pass).catchError((Object _) {})
        : null;
    notifyListeners();
    if (purpose == 'idle-nudge') _act(MotionMoment.refocus);
    if (purpose == 'snow-ambient') {
      avatar.trialReact('snow-ambient', motion: TrialMotion.snowMoment);
    }
    var attemptedPlayback = false;
    try {
      if (category != null) {
        final voice = await _preparePromptVoice(
          generation,
          category: category,
          knownClip: clip,
        );
        if (!_current(generation)) return;
        clip = voice?.clip;
        feedbackBytes = voice?.bytes;
      }
      if (clip != null) {
        attemptedPlayback = true;
        await _playVoice(clip, purpose: purpose, feedbackBytes: feedbackBytes);
      } else if (purpose == 'snow-easter-egg') {
        _smileAtSnow();
      } else if (purpose == 'comfort-easter-egg') {
        _act(MotionMoment.support);
      }
    } catch (_) {
      // Optional feedback must never close the answer window.
    }
    if (attemptedPlayback && _current(generation)) await _player.drainOutput();
    await pokeHaptic;
    if (!_current(generation)) return;
    if (purpose == 'slow-demo') _resetLeoCloseUp();
    try {
      if (!await _cueForAnswer(
        generation,
        invite: false,
        cue: attemptedPlayback || category == null,
      )) {
        return;
      }
      phase = LessonPhase.waiting;
      await speaking.resumeAfterModel(token);
      if (!_current(generation)) return;
      notifyListeners();
      _scheduleIdleNudge();
    } catch (_) {
      if (!_current(generation)) return;
      failure = _captureFailureMessage();
      phase = LessonPhase.failed;
      notifyListeners();
    }
  }

  void setFeedbackPreferences({
    required bool soundEffects,
    required bool haptics,
  }) {
    if (_soundEffectsEnabled && !soundEffects) _player.cancelEffects();
    if (_hapticsEnabled && !haptics) _haptics.cancel();
    _soundEffectsEnabled = soundEffects;
    _hapticsEnabled = haptics;
  }

  Future<void> _playFeedback(StepEffect effect) async {
    await Future.wait<void>([
      if (_soundEffectsEnabled)
        _player.playEffect(effect)
      else if (effect == StepEffect.micReady)
        _player.effectsDrained,
      if (_hapticsEnabled && effect != StepEffect.softRetry)
        _haptics.play(effect)
      else if (effect == StepEffect.micReady)
        _haptics.drained,
    ]);
  }

  Future<bool> _cueForAnswer(
    int generation, {
    bool invite = true,
    bool cue = true,
  }) async {
    while (_current(generation)) {
      if (_pauseReasons.isNotEmpty) await _pauseRelease?.future;
      if (!_current(generation)) return false;
      if (_pauseReasons.isNotEmpty) continue;
      final pauseEpoch = _pauseEpoch;
      _heardInWindow = false;
      if (!cue) return true;
      _player.useDuplexSession();
      if (invite) _act(MotionMoment.invite);
      // The reader stays muted until the last cue sample and output tail end.
      await _playFeedback(StepEffect.micReady);
      if (_current(generation) && _pauseEpoch == pauseEpoch) return true;
    }
    return false;
  }

  Future<bool> _prepareSummaryAudio(int generation) async {
    final preparation = _capturePreparation;
    _capturePreparation = null;
    final releasing = _captureRelease = () async {
      await preparation;
      await _backgroundRelease;
      await speaking.releaseCapture();
    }();
    try {
      await releasing;
      if (!_current(generation)) return false;
      _player.usePlaybackSession();
      return true;
    } catch (_) {
      return false;
    } finally {
      if (identical(_captureRelease, releasing)) _captureRelease = null;
    }
  }

  Future<void> _finishSummary(int generation, Future<bool> ready) async {
    final pauseEpoch = _pauseEpoch;
    if (!await ready || !_current(generation) || pauseEpoch != _pauseEpoch) {
      return;
    }
    _summarySpeaking = true;
    notifyListeners();
    try {
      _act(MotionMoment.closing);
      await _playFeedback(StepEffect.complete);
      if (_current(generation) && pauseEpoch == _pauseEpoch) {
        await _closing(generation);
      }
    } finally {
      if (_current(generation) && pauseEpoch == _pauseEpoch) {
        _summarySpeaking = false;
        notifyListeners();
      }
    }
  }

  Future<void> _go(
    int nextIndex, {
    double from = 0,
    String? completedReplyKey,
  }) async {
    final generation = ++_generation;
    _resetLeoCloseUp();
    _cancelIdleNudge();
    _stopReviewPlayback();
    _summarySpeaking = false;
    _pendingReaction = null;
    _voiceChoices.clear();
    _publicChoices.clear();
    _addressBytes.clear();
    _namedMoments.clear();
    _openFailures = 0;
    avatar.trialReact('neutral');
    final interrupted = _activeClip?.interrupted;
    if (interrupted != null && !interrupted.isCompleted) interrupted.complete();
    final paused = _pauseRelease;
    _pauseRelease = null;
    _pauseReasons.clear();
    _pausedPhase = null;
    if (paused != null && !paused.isCompleted) paused.complete();
    _player.stop();
    _haptics.cancel();
    speaking.cancel();
    failure = '';
    if (nextIndex <= _lastPracticeIndex && _reviewRequested) {
      _reviewRequested = false;
      lessonReview.reset();
    }
    if (nextIndex >= steps.length) {
      _wake?.setPaused(true);
      _idleBeatTimer?.cancel();
      _idleBeatTimer = null;
      phase = LessonPhase.complete;
      reviewPage = 0;
      boardState.board.value = {'en': 'Thank you.', 'zh': '本次练习结束'};
      if (!_completedOnce) {
        _completedOnce = true;
        onCourseCompleted?.call();
      }
      final ready = _summaryAudioReady = _prepareSummaryAudio(generation);
      notifyListeners();
      lessonReview.show();
      unawaited(_requestReview());
      unawaited(_finishSummary(generation, ready));
      return;
    }
    _wake?.setPaused(false);
    _scheduleIdleBeat();
    _stepIndex = nextIndex.clamp(0, steps.length - 1);
    if (_classroomPrepared && _stepIndex > _lastPracticeIndex) {
      unawaited(_requestReview());
    }
    final current = currentStep;
    final initialVisit = !_enteredOnce;
    _enteredOnce = true;
    onStepEntered?.call(current['id'] as String, initial: initialVisit);
    boardState.show(current);
    if (current['audio'] == null &&
        (current['board']?['en'] as String? ?? '').isNotEmpty) {
      avatar.trialBoardGlance();
    }
    try {
      final releasing = _captureRelease;
      if (releasing != null) {
        await releasing;
        if (!_current(generation)) return;
      }
      final background = _backgroundRelease;
      if (background != null) {
        await background;
        if (!_current(generation)) return;
        if (identical(background, _backgroundRelease))
          _backgroundRelease = null;
      }
      _summaryAudioReady = null;
      if (!_classroomPrepared) {
        phase = LessonPhase.preparing;
        notifyListeners();
        await _audioHandoff;
        if (_closed || generation != _generation) return;
        if (_capturePreparation == null) {
          // Establish the iOS route before teacher audio and hold it until release.
          _player.useDuplexSession();
          _capturePreparation = speaking.prepareCapture().catchError((
            Object _,
          ) {
            // Permission errors are handled again by the actual answer window;
            // teacher audio remains usable and never switches to an RMS fallback.
          });
        }
        // Keep the first WASM allocation clear of the batch MP3 decoding peak.
        await _capturePreparation!;
        if (_closed || generation != _generation) return;
        warmAddresses();
        warmFeedback();
        final preparation = _lessonPreparation ??= _player.prepareLesson(
          openRetryPools.isEmpty
              ? lesson
              : {
                  ...lesson,
                  'feedback': {
                    ...Map<String, dynamic>.from(
                      lesson['feedback'] as Map? ?? {},
                    ),
                    ...openRetryPools,
                  },
                },
          addressPreparation: _addressPreparation,
          onAddressesReady: (clips) => _addresses = TrialFeedbackDeck(clips),
        );
        try {
          await preparation;
        } catch (_) {
          if (identical(_lessonPreparation, preparation)) {
            _lessonPreparation = null;
          }
          rethrow;
        }
        if (_closed || generation != _generation) return;
        _addressPreparation = null;
        _classroomPrepared = true;
      }
      if (_pauseReasons.isNotEmpty) await _pauseRelease?.future;
      if (_closed || generation != _generation) return;
      if (!_opened) {
        _opened = true;
        final comeBack = await (_reunion ?? Future.value(false));
        if (!_current(generation)) return;
        if (comeBack) await _prepareOpeningPool('reunionGreeting');
        if (!_current(generation)) return;
        final reunionClip = comeBack ? _nextFeedback('reunionGreeting') : null;
        final timedCategory = reunionClip == null
            ? await memory?.takeTimeGreeting(
                now: localNow(),
                preview: previewGreeting,
              )
            : null;
        if (timedCategory != null) await _prepareOpeningPool(timedCategory);
        if (!_current(generation)) return;
        final specialOpening =
            reunionClip ??
            (timedCategory == null ? null : _nextFeedback(timedCategory));
        final opening =
            specialOpening ??
            _addressableFeedback('opening', LeoMoment.opening);
        if (opening != null) {
          phase = LessonPhase.playing;
          notifyListeners();
          try {
            if (specialOpening != null) _act(MotionMoment.opening);
            await _playVoice(
              opening,
              addressMoment: specialOpening == null ? LeoMoment.opening : null,
            );
          } catch (_) {
            // A welcome recording is optional.
          }
          if (_closed || generation != _generation) return;
        }
      }
      final practice = current['practice'];
      if (practice is Map<String, dynamic>) {
        if (practice['mode'] == 'open') {
          phase = LessonPhase.playing;
          notifyListeners();
          // Restore unheard dialogue before the partner's line and invitation.
          final leadIn = practice['leadInReplyClipId'];
          for (final key in [
            if (leadIn != completedReplyKey) leadIn,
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
        phase = LessonPhase.playing;
        notifyListeners();
        if (!await _cueForAnswer(generation)) return;
        phase = LessonPhase.waiting;
        notifyListeners();
        await speaking.begin(courseId, current['id'] as String, practice);
        if (_current(generation)) _scheduleIdleNudge();
        return;
      }
      phase = LessonPhase.playing;
      notifyListeners();
      final completed = await _playClip(current, from: from);
      if (_closed || generation != _generation || !completed) return;
      await _go(_stepIndex + 1);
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

  Future<void> _prepareOpeningPool(String category) async {
    await _preparePool(category)
        ?.timeout(const Duration(milliseconds: 400), onTimeout: () {});
  }

  void _answer(SpeakingResult result) {
    if (_closed || phase != LessonPhase.waiting) return;
    if (result.lessonId != null && result.lessonId != courseId) return;
    if (result.stepId != null && result.stepId != currentStep['id']) return;
    if (result.attemptId != null && !_settledAttempts.add(result.attemptId!))
      return;
    _resetLeoCloseUp();
    final atmosphere = TrialWeather.modeForEasterEgg(result.magicEasterEgg);
    final magic = TrialMagic.fromName(result.magicEasterEgg);
    if (atmosphere != null || magic != null) {
      if (atmosphere != null) onAtmosphereEasterEgg?.call(atmosphere);
      _cancelIdleNudge();
      if (magic != null) classroomEffects?.showMagic(magic);
      avatar.trialReact(
        magic?.name ?? 'wish',
        motion: magic == TrialMagic.cheers
            ? TrialMotion.confidentCheer
            : TrialMotion.atmosphericSurprise,
      );
      unawaited(
        _playSamePromptFeedback(
          null,
          _generation,
          category: magic == null
              ? TrialFeedbackBank.romanticCategory
              : '${magic.name}EasterEgg',
          purpose: 'magic-easter-egg',
        ),
      );
      return;
    }
    if (result.snowEasterEgg || result.comfortEasterEgg) {
      final snow = result.snowEasterEgg;
      if (snow) onSnowEasterEgg?.call();
      final category = snow ? 'snowEasterEgg' : 'comfortEasterEgg';
      final load = _preparePool(category);
      final clip = _nextFeedback(category);
      if (load != null || clip != null) {
        _cancelIdleNudge();
        unawaited(
          _playSamePromptFeedback(
            clip,
            _generation,
            category: category,
            purpose: snow ? 'snow-easter-egg' : 'comfort-easter-egg',
          ),
        );
      } else {
        if (snow) {
          _smileAtSnow();
        } else {
          _act(MotionMoment.support);
        }
        _heardInWindow = false;
        _scheduleIdleNudge();
      }
      return;
    }
    _cancelIdleNudge();
    final id = currentStep['id'] as String;
    _consecutive = result.passed ? _consecutive + 1 : 0;
    if (!result.passed) {
      _onceStreak = 0;
      _retryCount++;
      _retriedThisRun.add(id);
      memory?.rememberStruggle(courseId, id);
    }
    if (!result.passed && result.confirmed) {
      _retryPending.add(id);
    }
    if (!result.passed && !result.deferred) {
      _retry(result);
      return;
    }
    final recovered = result.passed && _retryPending.remove(id);
    var earnsComeback = false, earnsStreak = false, earnsConfident = false;
    if (result.passed) {
      final newlyPassed = passed.add(id);
      final firstPass = !_retriedThisRun.contains(id) && !result.supported;
      earnsComeback =
          newlyPassed &&
          firstPass &&
          (memory?.clearOnFirstPass(courseId, id) ?? false);
      if (newlyPassed && firstPass) {
        earnsStreak = ++_onceStreak % 5 == 0;
      } else if (!firstPass) {
        _onceStreak = 0;
      }
      earnsConfident =
          newlyPassed &&
          firstPass &&
          result.meanMicLevel >= .42 &&
          _confidentPraises < 2;
      if (result.postcard case final sample?) {
        final open = currentStep['practice']?['mode'] == 'open';
        final score = sample.score - (open && !firstPass ? 8 : 0);
        final recorded = TrialVoicePostcard(
          sample.wavBytes,
          sample.text,
          score,
        );
        if (bestPostcard == null || score > bestPostcard!.score) {
          bestPostcard = recorded;
        }
        unawaited(_considerCapsule(id, recorded));
      }
      final effects = classroomEffects;
      if (effects != null) {
        unawaited(effects.pass(newlyPassed: newlyPassed));
      }
      if (result.supported)
        _supported.add(id);
      else
        _supported.remove(id);
      deferred.remove(id);
      skipped.remove(id);
      if (effects == null)
        avatar.guidedCelebration.value = DateTime.now().microsecondsSinceEpoch;
    } else {
      deferred.add(id);
    }
    onPracticeSettled?.call();
    speaking.cancel();
    final reply = (lesson['replyClips'] as Map?)?[result.replyKey];
    final generation = ++_generation;
    final effect =
        earnsComeback ||
            earnsStreak ||
            currentStep['practice']?['mode'] == 'open' ||
            _consecutive >= 3
        ? StepEffect.celebrate
        : StepEffect.pass;
    if (result.passed)
      _pendingReaction = (
        step: id,
        generation: generation,
        kind: recovered
            ? 'recovered'
            : effect == StepEffect.celebrate
            ? 'celebrate'
            : 'correct',
      );
    phase = LessonPhase.feedback;
    notifyListeners();
    if (_stepIndex == _lastPracticeIndex) unawaited(_requestReview());
    final leadingPool = earnsComeback
        ? 'comebackVictory'
        : earnsStreak
        ? 'streakFivePraise'
        : earnsConfident
        ? 'confidentPraise'
        : result.passed
        ? null
        : 'deferred';
    final loadingVoice = leadingPool == null ? null : _preparePool(leadingPool);
    unawaited(() async {
      if (result.passed) {
        if (effect == StepEffect.celebrate || recovered) {
          _act(
            MotionMoment.celebrate,
            kind: recovered ? 'recovered' : 'celebrate',
          );
          _pendingReaction = null;
        }
        await _playFeedback(effect);
      }
      if (!_current(generation)) return;
      String? completedReplyKey;
      if (reply is Map<String, dynamic>) {
        try {
          if (await _playVoice(reply)) completedReplyKey = result.replyKey;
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
      if (loadingVoice != null) await loadingVoice;
      if (!_current(generation)) return;
      final nextIndex = _stepIndex + 1;
      final comeback = earnsComeback ? _nextFeedback('comebackVictory') : null;
      Map<String, dynamic>? streak, confident;
      if (comeback == null && earnsStreak) {
        if (leadingPool != 'streakFivePraise') {
          if (_preparePool('streakFivePraise') case final load?) await load;
        }
        if (!_current(generation)) return;
        streak = _nextFeedback('streakFivePraise');
      }
      if (comeback == null && streak == null && earnsConfident) {
        if (leadingPool != 'confidentPraise') {
          if (_preparePool('confidentPraise') case final load?) await load;
        }
        if (!_current(generation)) return;
        confident = _nextFeedback('confidentPraise');
        if (confident != null) _confidentPraises++;
      }
      final encouragement = result.passed
          ? comeback ??
                streak ??
                confident ??
                _addressableFeedback('correct', LeoMoment.encouragement)
          : _nextFeedback('deferred');
      if (encouragement != null) {
        try {
          if (streak != null) {
            _pendingReaction = null;
            avatar.trialReact(
              'streak-five',
              motion: TrialMotion.streakFiveCheer,
            );
          } else if (confident != null) {
            _pendingReaction = null;
            avatar.trialReact('confident', motion: TrialMotion.confidentCheer);
          }
          await _playVoice(
            encouragement,
            addressMoment:
                result.passed &&
                    comeback == null &&
                    streak == null &&
                    confident == null
                ? LeoMoment.encouragement
                : null,
          );
        } catch (_) {}
      } else if (reply is! Map) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (!_closed && generation == _generation) {
        await _go(nextIndex, completedReplyKey: completedReplyKey);
      }
    }());
  }

  bool _hasRetryGuidance(Map practice, bool uncertain, bool soft) {
    final deck = _publicDeck ?? _feedback;
    return (soft && deck.reserve('softVoiceEncourage') != null) ||
        (uncertain && deck.reserve('uncertain') != null) ||
        deck.reserve('unclear') != null ||
        _feedback.openHint(practice['feedbackKey'] as String?) != null;
  }

  void _retry(SpeakingResult result) {
    final mark = result.words.firstOrNull;
    final word = mark?['word'] as String? ?? '';
    final clip = word.isEmpty ? null : _replay(word);
    final practice = currentStep['practice'] as Map? ?? {};
    final openRetry =
        practice['mode'] == 'open' &&
        result.confirmed &&
        (_publicDeck != null || openRetryPools.isNotEmpty);
    if (openRetry) {
      _openFailures++;
      speaking.showModelAnswer();
    }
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
    final uncertain =
        result.words.isEmpty && !result.confirmed && fullTargetHeard;
    final publicDeck = _publicDeck;
    final soft = result.meanMicLevel >= .02 && result.meanMicLevel < .14;
    final openFailures = _openFailures;
    final guidePool = openRetry && publicDeck != null
        ? switch (openFailures) {
            2 => 'openReference',
            >= 3 => 'openDemo',
            _ => null,
          }
        : null;
    final guideLoad = guidePool == null ? null : _preparePool(guidePool);
    final softLoad = soft ? _preparePool('softVoiceEncourage') : null;
    final corrected = practice['mode'] == 'repeat' && result.confirmed;
    if (!openRetry &&
        !corrected &&
        clip == null &&
        word.isEmpty &&
        guideLoad == null &&
        softLoad == null &&
        !_hasRetryGuidance(practice, uncertain, soft)) {
      return;
    }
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
    final openDemo = openRetry && _openFailures == 3;
    final needsDemo =
        openDemo || practice['mode'] == 'repeat' && word.isNotEmpty;
    final fullExpression = needsDemo
        ? (authoredDemoId == null
                  ? null
                  : steps
                            .where(
                              (step) =>
                                  step['id'] == authoredDemoId &&
                                  step['audio'] is Map,
                            )
                            .firstOrNull ??
                        (lesson['replays'] as Map?)?[authoredDemoId]
                            as Map<String, dynamic>?) ??
              _replay(openDemo ? answers.first : target)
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
    if (soft) {
      _pendingReaction = null;
      avatar.trialReact('soft-voice', motion: TrialMotion.leanEarListen);
    }
    notifyListeners();
    unawaited(() async {
      try {
        if (openRetry || corrected) {
          await _playFeedback(StepEffect.softRetry);
          if (!_current(generation)) return;
        }
        if (guideLoad != null) await guideLoad;
        if (softLoad != null) await softLoad;
        if (!_current(generation)) return;
        final softGuide = soft ? _nextFeedback('softVoiceEncourage') : null;
        Map<String, dynamic>? unclear() =>
            softGuide ?? _nextFeedback('unclear');
        final guide = openRetry
            ? switch (openFailures) {
                1 =>
                  publicDeck != null
                      ? _nextFeedback('openFirstRetry')
                      : _feedback.openHint(practice['feedbackKey'] as String?),
                2 => _nextFeedback(
                  'openReference',
                  deck: publicDeck ?? _openRetryDeck,
                ),
                _ => _nextFeedback(
                  'openDemo',
                  deck: publicDeck ?? _openRetryDeck,
                ),
              }
            : uncertain
            ? _nextFeedback('uncertain') ?? unclear()
            : clip != null
            ? _nextFeedback('wordCorrection') ??
                  (_publicDeck == null ? _nextFeedback('wordFocus') : null)
            : practice['mode'] == 'open' &&
                  result.confirmed &&
                  result.transcript.trim().isNotEmpty
            ? _feedback.openHint(practice['feedbackKey'] as String?) ??
                  unclear()
            : unclear();
        if (guide?['speech']?['text'] case final String text) {
          speaking.feedback.value = text;
        }
        if (needsDemo && fullExpression == null) {
          throw StateError('完整示范声音未能准备好，请重试本段');
        }
        if (softGuide != null && !identical(guide, softGuide)) {
          try {
            if (!await _playVoice(softGuide, purpose: 'soft-voice')) return;
          } catch (_) {
            if (!_current(generation)) return;
          }
        }
        if (guide != null) {
          try {
            if (!await _playVoice(guide, purpose: 'retry-guide')) return;
          } catch (_) {
            if (!needsDemo) rethrow;
          }
        }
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
        if (!await _cueForAnswer(generation)) return;
        await speaking.resumeAfterModel(captureToken);
        if (_closed || generation != _generation) return;
        failure = '';
        phase = LessonPhase.waiting;
        _scheduleIdleNudge();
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
    final readyPack = readyAddresses?.call();
    final clips = readyPack?['clips'];
    if (clips is Map) {
      for (final entry in clips.entries) {
        _addresses.addClips(
          entry.key as String,
          (entry.value as List).cast<Map<String, dynamic>>(),
        );
      }
    }
    final choice = _addresses.reserve(category);
    if (choice == null) return null;
    final bytes = readyPack?['bytes']?[choice.clip['audio']?['sha256']];
    if (bytes is Uint8List) {
      _addressBytes[choice.clip] = bytes;
    } else if (!_player.hasClip(choice.clip)) {
      return null;
    }
    _voiceChoices[choice.clip] = choice;
    _namedMoments[choice.clip] = moment;
    return choice.clip;
  }

  Map<String, dynamic>? _addressableFeedback(
    String category,
    LeoMoment moment,
  ) =>
      (_publicDeck == null ? _personal(moment, category) : null) ??
      _nextFeedback(category);

  Future<bool> _playVoice(
    Map<String, dynamic> clip, {
    LeoMoment? addressMoment,
    String purpose = 'feedback',
    Uint8List? feedbackBytes,
  }) {
    final choice = _voiceChoices.remove(clip);
    final legacyMoment = _namedMoments.remove(clip);
    final audioBytes = _addressBytes.remove(clip);
    final publicCategory = _publicChoices.remove(clip);
    StepAddressPrefix? prefix;
    if (publicCategory != null &&
        addressMoment != null &&
        _leoAddress.canAddress(nickname, courseId, addressMoment)) {
      final tone = addressMoment == LeoMoment.closing ? 'warm' : 'cheer';
      final ready = _prefix(readyAddresses?.call(), tone);
      if (ready != null && _player.addressReady(ready)) prefix = ready;
    }
    return _playClip(
      {
        ...clip,
        if (audioBytes != null) 'verifiedAddressBytes': audioBytes,
        if (publicCategory != null) 'publicFeedback': true,
        if (feedbackBytes != null) 'verifiedFeedbackBytes': feedbackBytes,
        if (prefix != null) 'addressPrefix': prefix,
        'board': Map<String, dynamic>.from(boardState.board.value),
      },
      purpose: purpose,
      onStarted: () {
        if (addressMoment == LeoMoment.opening) _act(MotionMoment.opening);
        choice?.commit();
        final moment =
            legacyMoment ??
            (prefix != null && _player.lastPlaybackNamed
                ? addressMoment
                : null);
        if (moment != null) {
          _leoAddress.markAddressed(nickname, courseId, moment);
        } else {
          _leoAddress.markPlain();
        }
      },
    );
  }

  Future<void> _closing(int generation) async {
    final prompts = steps
        .where((step) => step['practice'] is Map)
        .map((step) => step['id'] as String);
    final hour = localNow().hour;
    final context =
        prompts.isNotEmpty && _retryCount == 0 && prompts.every(passed.contains)
        ? 'closingPerfect'
        : _retryCount >= 3 &&
              prompts.every(
                (id) => passed.contains(id) || deferred.contains(id),
              )
        ? 'closingPersevere'
        : hour >= 22 || hour <= 4 || (inSnow?.call() ?? false)
        ? 'closingWarmNight'
        : null;
    if (context != null) {
      if (_preparePool(context) case final load?) await load;
    }
    if (!_current(generation) || !_summarySpeaking) return;
    final situational = context == null ? null : _nextFeedback(context);
    if (situational == null) {
      if (_preparePool('closing') case final load?) await load;
    }
    if (!_current(generation) || !_summarySpeaking) return;
    final clip =
        situational ?? _addressableFeedback('closing', LeoMoment.closing);
    if (clip == null || _closed || generation != _generation) return;
    try {
      await _playVoice(
        clip,
        addressMoment: situational == null ? LeoMoment.closing : null,
      );
    } catch (_) {}
  }

  Future<void> _requestReview() async {
    if (_reviewRequested || _closed) return;
    _reviewRequested = true;
    final sessionId = speaking.trialSessionId;
    final version = lesson['packageVersion'];
    if (sessionId == null ||
        version is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(version)) {
      lessonReview.showOffline(_offlineReview());
      return;
    }
    await lessonReview.load(api, {
      'protocol': 2,
      'lessonId': courseId,
      'lessonVersion': version,
      'sessionId': sessionId,
    }, offlineReview: _offlineReview);
  }

  String _offlineReview() {
    final practice = steps
        .map((step) => step['practice'] as Map?)
        .whereType<Map>()
        .firstOrNull;
    final example =
        practice?['target'] as String? ??
        (practice?['modelAnswers'] as List?)?.whereType<String>().firstOrNull;
    final usableExample =
        example != null &&
        example.length <= 31 &&
        RegExp(r"^[a-zA-Z .!?,'’-]+$").hasMatch(example);
    return '这次缺少完整的作答记录，建议从本课的录音示范开始复习。'
        '${usableExample ? '先听「$example」' : '先听一句课里的表达'}，留意重音和语调，跟着完整说两遍。'
        '第二遍录下自己的声音，和示范对照，选出一处停顿或尾音再练。'
        '接着请同伴先说对话的开头，你用这一句回应；一个人练时可以先播放课里的提问，再开口回应。';
  }

  void pauseForOverlay({
    String reason = 'overlay',
    bool releaseCapture = false,
  }) {
    if (_closed || !_pauseReasons.add(reason)) return;
    _wake?.setPaused(true);
    _resetLeoCloseUp();
    _cancelIdleNudge();
    if (phase == LessonPhase.complete) {
      _stopReviewPlayback();
      _summarySpeaking = false;
    }
    _pauseEpoch++;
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
      _haptics.cancel();
      unawaited(speaking.pause());
      if (phase != LessonPhase.complete) phase = LessonPhase.paused;
      notifyListeners();
    }
    if (releaseCapture && phase != LessonPhase.complete) {
      _backgroundRelease ??= speaking.releaseCapture();
    }
  }

  void resumeFromOverlay({String reason = 'overlay'}) {
    if (_closed || !_pauseReasons.remove(reason) || _pauseReasons.isNotEmpty)
      return;
    if (phase != LessonPhase.complete) _wake?.setPaused(false);
    final generation = _generation;
    unawaited(() async {
      try {
        final release = _backgroundRelease;
        if (release != null) {
          await release;
          if (!_current(generation) || _pauseReasons.isNotEmpty) return;
          if (_pausedPhase != LessonPhase.complete) {
            _player.useDuplexSession();
            await speaking.resumeCaptureAfterBackground();
          }
          _backgroundRelease = null;
        }
        if (_closed || generation != _generation || _pauseReasons.isNotEmpty)
          return;
        if (_pausedPhase == LessonPhase.waiting) {
          final pauseEpoch = _pauseEpoch;
          _player.useDuplexSession();
          await _playFeedback(StepEffect.micReady);
          if (pauseEpoch != _pauseEpoch) return;
        }
        if (!_current(generation) || _pauseReasons.isNotEmpty) return;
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
        _scheduleIdleNudge();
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
      _stopReviewPlayback();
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
      final skippedId = currentStep['id'] as String;
      final mode = (currentStep['practice']?['mode'] as String?) ?? 'repeat';
      if (skipped.add(skippedId)) {
        onStepSkipped?.call(skippedId, mode);
      }
      _consecutive = _onceStreak = 0;
    }
    unawaited(_go(_stepIndex + direction.sign));
  }

  String _soundKey(String text) => englishReplayKey(text);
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
    _playPreview(clip);
  }

  Iterable<Map<String, dynamic>> get _reviewRecordings =>
      (lesson['replays'] as Map? ?? const {}).values
          .whereType<Map<String, dynamic>>();
  late final _reviewClips = <String, Map<String, dynamic>>{
    for (final clip in _reviewRecordings)
      if (clip['speech']?['lang'] == 'en' && clip['speech']?['text'] is String)
        englishReplayKey(clip['speech']['text'] as String): clip,
  };

  List<ReviewReplayLink> reviewLinks(String text) => reviewReplayLinks(
    text,
    _reviewClips.keys.where((key) => _player.hasClip(_reviewClips[key]!)),
  );

  void previewReview(String key) {
    final clip = _reviewClips[key];
    if (phase == LessonPhase.complete &&
        reviewPage == 0 &&
        clip != null &&
        _player.hasClip(clip))
      _playPreview(clip, lookAtText: true);
  }

  Future<void> _considerCapsule(String step, TrialVoicePostcard sample) async {
    final capsule = voiceCapsule;
    if (capsule == null) return;
    final sequence = ++_capsuleSequence, epoch = _capsuleEpoch;
    final pair = await capsule.consider(
      courseId,
      step,
      sample,
      preview: previewCapsule,
    );
    if (pair == null ||
        _closed ||
        epoch != _capsuleEpoch ||
        sequence <= _displayedComparison)
      return;
    _displayedComparison = sequence;
    voiceComparison = pair;
    notifyListeners();
  }

  void togglePostcard() {
    if (bestPostcard case final sample?)
      _playPrivateReview([sample], capsule: false);
  }

  void toggleVoiceCapsule() {
    if (voiceComparison case final pair?) {
      _playPrivateReview([
        pair.beforePostcard,
        pair.afterPostcard,
      ], capsule: true);
    }
  }

  void _playPrivateReview(
    List<TrialVoicePostcard> samples, {
    required bool capsule,
  }) {
    if (_closed || phase != LessonPhase.complete || reviewPage != 0) return;
    final toggledOff = capsule ? capsulePlaying : postcardPlaying;
    _stopReviewPlayback();
    if (toggledOff) {
      notifyListeners();
      return;
    }
    _interruptClosing();
    final serial = ++_previewSerial;
    postcardPlaying = !capsule;
    capsulePlaying = capsule;
    bool current() => !_closed && serial == _previewSerial;
    notifyListeners();
    unawaited(() async {
      try {
        if (!await (_summaryAudioReady ?? Future.value(false)) || !current())
          return;
        _player.usePlaybackSession();
        for (final (index, sample) in samples.indexed) {
          if (index > 0) {
            final gap = _capsuleGap = Completer<void>();
            _capsuleGapTimer = Timer(
              const Duration(milliseconds: 350),
              gap.complete,
            );
            await gap.future;
            if (!current()) return;
            _capsuleGap = null;
            _capsuleGapTimer = null;
          }
          final played = await _player.play({
            'id': capsule ? 'learner-capsule-$index' : 'learner-postcard',
            'board': Map<String, dynamic>.from(boardState.board.value),
            'audio': {'sha256': 'local-review-postcard'},
            'localPostcardWav': sample.normalizedWav(),
          });
          if (!current() || !played) return;
        }
      } catch (_) {
        // Local playback is optional.
      } finally {
        if (current()) {
          postcardPlaying = capsulePlaying = false;
          notifyListeners();
        }
      }
    }());
  }

  void _stopReviewPlayback() {
    if (!vocabularyPlaying &&
        !_reviewPreviewPlaying &&
        !postcardPlaying &&
        !capsulePlaying)
      return;
    postcardPlaying = capsulePlaying = false;
    _capsuleGapTimer?.cancel();
    _capsuleGapTimer = null;
    if (_capsuleGap case final gap? when !gap.isCompleted) gap.complete();
    _capsuleGap = null;
    if (_reviewPreviewPlaying) _summarySpeaking = false;
    _previewSerial++;
    vocabularyPlaying = _reviewPreviewPlaying = false;
    vocabularyWord = null;
    _wordGapTimer?.cancel();
    final gap = _wordGap;
    if (gap != null && !gap.isCompleted) gap.complete();
    _wordGap = null;
    _player.stop();
  }

  void _interruptClosing() {
    _pauseEpoch++;
    if (!_summarySpeaking) return;
    _summarySpeaking = false;
    _player.stop();
  }

  Future<bool> _playReviewClip(
    Map<String, dynamic> clip,
    int serial, {
    bool lookAtText = false,
  }) async {
    if (!await (_summaryAudioReady ?? Future.value(false)) ||
        _closed ||
        serial != _previewSerial ||
        !_player.hasClip(clip))
      return false;
    if (lookAtText) {
      avatar.trialReact(
        'preview',
        motion: MotionDeck.variants[MotionMoment.explain]![2],
      );
    }
    try {
      return await _player.play({
        ...clip,
        'board': Map<String, dynamic>.from(boardState.board.value),
      });
    } catch (_) {
      return false;
    }
  }

  void toggleVocabularyPlayback() {
    if (_closed || phase != LessonPhase.complete || reviewPage == 0) return;
    final wasPlaying = vocabularyPlaying;
    _stopReviewPlayback();
    if (wasPlaying) {
      notifyListeners();
      return;
    }
    _interruptClosing();
    final queue = [
      for (final word in _vocabulary)
        if (_replay((word['replayKey'] ?? word['word']) as String)
            case final clip? when _player.hasClip(clip))
          (word['word'] as String, clip),
    ];
    if (queue.isEmpty) {
      notifyListeners();
      return;
    }
    final serial = ++_previewSerial;
    vocabularyPlaying = true;
    unawaited(() async {
      for (final (index, (word, clip)) in queue.indexed) {
        if (_closed || serial != _previewSerial) return;
        vocabularyWord = word;
        notifyListeners();
        if (!await _playReviewClip(clip, serial, lookAtText: true)) break;
        if (_closed || serial != _previewSerial) return;
        if (index < queue.length - 1) {
          final gap = _wordGap = Completer<void>();
          _wordGapTimer = Timer(wordPlaybackGap, gap.complete);
          await gap.future;
          if (identical(_wordGap, gap)) _wordGap = null;
        }
      }
      if (!_closed && serial == _previewSerial) {
        vocabularyPlaying = false;
        vocabularyWord = null;
        notifyListeners();
      }
    }());
  }

  void _preview(String text, {int? occurrence}) {
    final replay = _replay(text);
    if (_closed || replay == null) return;
    _playPreview({
      ...replay,
      if (occurrence != null)
        'focusTimeline': [
          for (final mark in replay['focusTimeline'] as List? ?? [])
            [mark[0], mark[1], mark[1] == '' ? null : occurrence],
        ],
    });
  }

  void _playPreview(Map<String, dynamic> clip, {bool lookAtText = false}) {
    _resetLeoCloseUp();
    if (phase == LessonPhase.complete) {
      _stopReviewPlayback();
      _interruptClosing();
      final serial = ++_previewSerial;
      _reviewPreviewPlaying = _summarySpeaking = true;
      notifyListeners();
      unawaited(() async {
        await _playReviewClip(clip, serial, lookAtText: lookAtText);
        if (!_closed && serial == _previewSerial) {
          _reviewPreviewPlaying = _summarySpeaking = false;
          notifyListeners();
        }
      }());
      return;
    }
    final original = Map<String, dynamic>.from(boardState.board.value);
    final summaryReady = _summaryAudioReady;
    final serial = ++_previewSerial;
    final reason = 'preview:$serial';
    pauseForOverlay(reason: reason);
    final generation = _generation;
    unawaited(() async {
      avatar.setRenderIdle(false);
      try {
        final ready = summaryReady == null || await summaryReady;
        if (ready && _current(generation) && serial == _previewSerial) {
          await _player.play({...clip, 'board': original});
        }
      } catch (_) {}
      if (!_closed && generation == _generation) {
        resumeFromOverlay(reason: reason);
        avatar.setRenderIdle(
          phase != LessonPhase.playing &&
              phase != LessonPhase.feedback &&
              phase != LessonPhase.waiting,
        );
      }
    }());
  }

  Future<void> get released => _release ?? Future<void>.value();

  @override
  void dispose() {
    _pokeThrottle?.cancel();
    _idleBeatTimer?.cancel();
    bestPostcard = null;
    voiceComparison = null;
    _capsuleEpoch++;
    if (_closed) return;
    _closed = true;
    if (_wake != null) {
      _wake!.dispose();
      speaking.active.removeListener(_wakeAnswerChanged);
      speaking.setWakeFrameListener(null);
    }
    _cancelIdleNudge();
    _stopReviewPlayback();
    _haptics.cancel();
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
    speaking.active.removeListener(_scheduleIdleNudge);
    speaking.micLevel.removeListener(_micChanged);
    _release = Future.wait<void>([
      speaking.release(),
      _player.release(),
      _haptics.drained,
    ]).then((_) {});
    boardState.dispose();
    lessonReview.dispose();
    super.dispose();
  }
}
