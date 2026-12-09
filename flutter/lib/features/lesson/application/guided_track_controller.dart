import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show debugPrint, listEquals, mapEquals;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:just_audio/just_audio.dart' show ProcessingState;

import '../../../core/avatar/scene/speech_player.dart';
import '../../../core/avatar/scene/speech_client.dart' show SpeechClient;
import '../../../core/avatar/scene/teaching_math.dart';
import '../../../core/avatar/scene/automatic_reader.dart';
import '../../auth/auth_api.dart';
import '../domain/pronunciation_feedback.dart';
import '../domain/guided_answer.dart';
import '../domain/guided_dialogue_choices.dart';
import '../domain/guided_spelling_contrast.dart';
import '../domain/guided_spelling_evidence.dart';
import '../domain/guided_review_streak.dart';
import '../domain/guided_word_focus.dart';
import '../domain/course_catalog.dart';
import 'lesson_controller.dart';
import 'learning_sync.dart' show learningEpoch;
import 'leo_classroom_address.dart';

typedef _NarrationResume = ({double time, _Turn? correction});

/// A continuous, authored teaching track. The audio clock drives the board,
/// teacher, speaking turns and course transitions, including after seeking.
class GuidedTrackController extends LessonController {
  GuidedTrackController({
    required this.avatar,
    AuthApi? feedbackApi,
    LeoClassroomAddress? leoAddress,
    this.planAsset = 'assets/guided/first-three.json',
    this.saveReviewToAccount = true,
    this.reviewShortWords = false,
    this.showSourceCourseNumbers = false,
    this.fixedCourseNumber,
    this.onStudyEvent,
  }) : _api = feedbackApi ?? AuthApi(),
       _leoAddress = leoAddress ?? LeoClassroomAddress(),
       _ownsApi = feedbackApi == null {
    _stateEvents = _speaker.processingStateStream.listen((state) {
      if (_closed ||
          _seeking ||
          state != ProcessingState.completed ||
          !running ||
          _seconds < _duration - .25) {
        return;
      }
      _showReview(_lessons.length - 1, natural: true);
    });
  }
  final LessonController avatar;
  final String planAsset;
  final bool saveReviewToAccount;
  final bool reviewShortWords;
  final bool showSourceCourseNumbers;
  final int? fixedCourseNumber;
  final void Function(String type)? onStudyEvent;
  bool _reportedStart = false, _reportedFinish = false;

  int courseNumber(int index) =>
      fixedCourseNumber ??
      (showSourceCourseNumbers
          ? (_lessons.elementAtOrNull(index)?['sourceNumber'] as int? ??
                index + 1)
          : index + 1);
  final AuthApi _api;
  final bool _ownsApi;
  final LeoClassroomAddress _leoAddress;
  late final AutomaticReader _feedbackReader = AutomaticReader.classroom(
    (path) => _api.origin.resolve(path),
    _onCaptureState,
    onTranscript: _onCaptureTranscript,
    onGuidedUtterance: _scoreCapture,
    acceptsFrame: _acceptsTrackFrame,
    onSpeechStart: _onSpeechStart,
  );
  Future<void>? _readerStartup;
  Future<Object?>? _selectionAudioGate;
  String _captureTarget = '';
  bool _openCapture = false;
  _Turn? _captureTurn;
  bool _startedCourse = false, _inBackground = false;
  bool _microphoneWanted = false;
  bool _heardSpeech = false, _earlyAnswer = false;
  Completer<void>? _narrationEndsForFeedback;
  String _microphoneError = '';
  @override
  bool get showingSpeech =>
      _heardSpeech && !running || liveTranscript.isNotEmpty;
  bool _playingReaction = false, _reactionContinues = false;
  Map? _resultBoard;
  String? _clipCaption;
  (String, int?) _clipFocus = ('', null);
  Ticker? _clipCaptionClock;
  bool get showingCourseResult => _resultBoard != null;
  (String, int?) _activeFocus = ('', null);
  String _activeCaption = '';
  final _leoClips =
      <(String, String?, LeoMoment, String), Future<Map<String, dynamic>?>>{};
  int _feedbackGeneration = 0;
  bool feedbackOpen = false, recording = false;
  String feedbackText = '';
  bool _resumeAfterFeedback = false;
  double _feedbackReturn = 0;
  String get feedbackTarget => practice ? prompt : boardText;
  bool get canPracticeTarget =>
      ready &&
      !ended &&
      !reviewing &&
      !loading &&
      (_turn?.openAnswer != true || !practice) &&
      RegExp(r"^[A-Za-z][A-Za-z ',.!?’-]*$").hasMatch(feedbackTarget) &&
      !feedbackTarget.contains('...');
  final SpeechPlayer _speaker = SpeechPlayer();
  late final StreamSubscription<ProcessingState> _stateEvents;
  late final double Function()? _trackClock = () => running ? _seconds : -1;
  List<MouthCue> _mouthCues = [];
  _Turn? _requiredTurn;
  bool get waitingForReading => _requiredTurn != null;
  static const _modelAnswerDelay = Duration(seconds: 2);
  Timer? _modelAnswerTimer;
  String _modelAnswer = '';
  String get modelAnswer => _modelAnswer;
  String get authoredModelAnswer => _modelAnswerFor(_turn);
  Future<void>? _planFuture, _mediaFuture;
  Future<void> _commands = Future.value();
  Ticker? _clock;
  bool _trackHasMoved = false;
  var _epoch = 0, _index = 0;
  bool _closed = false, _seeking = false, _interrupted = false;
  bool running = false, ended = false, loading = false, practice = false;
  bool reviewing = false;
  String? failure;
  bool _previewing = false;
  _Turn? _activeCorrection;
  _NarrationResume? _previewResume, _pendingResume, _interruptedResume;
  bool _restoreReadingAfterInterruption = false;
  bool get previewing => _previewing;
  bool get resumingNarration => _pendingResume != null;
  bool manualNavigation = false;
  List<String> get lessonTitles => [
    for (final lesson in _lessons) lesson['title'] as String,
  ];
  int get sectionNumber => sectionIndex + 1;
  double _heldSeconds = 0, _duration = 0;
  int _requestedLesson = 0;
  String _asset = '';
  final List<Map<String, dynamic>> _lessons = [];
  final List<_Turn> _turns = [];
  final List<int> _sectionStarts = [], _lessonStarts = [];
  final List<int> _segmentStarts = [];
  final List<List<String>> _lessonWords = [];
  final Set<String> _sentenceKeys = {};
  double get _seconds => _speaker.position.inMicroseconds / 1000000;
  _Turn? get _turn => _turns.isEmpty ? null : _turns[_index];
  int get lessonIndex => _turn?.lesson ?? _requestedLesson;
  int get sectionIndex => _turn?.section ?? 0;
  int get sectionCount =>
      _lessons.isEmpty ? 0 : (_lessons[lessonIndex]['sections'] as List).length;
  String get lessonTitle =>
      _lessons.isEmpty ? '' : _lessons[lessonIndex]['title'] as String;
  String get sectionTitle => _turn?.sectionTitle ?? '';
  Map? get _visibleBoard => _resultBoard ?? _turn?.board;
  String get boardText => _visibleBoard?['en'] as String? ?? '';
  String get boardMeaning => _visibleBoard?['zh'] as String? ?? '';
  String get boardIpa => _visibleBoard?['ipa'] as String? ?? '';
  String get prompt {
    final turn = _turn;
    final question = _invitationFor(turn)?['question'];
    return question is String && question.isNotEmpty
        ? question
        : turn?.invitation?['en'] as String? ?? '';
  }

  String get promptMeaning => _turn?.invitation?['zh'] as String? ?? '';
  String get displayedEnglish =>
      practice && !ended && !showingCourseResult && prompt.isNotEmpty
      ? prompt
      : boardText;
  (String, int?) get _visibleFocus {
    if (showingCourseResult || reviewing) return ('', null);
    if (_previewing || _playingReaction) return _clipFocus;
    return running && !practice && _trackHasMoved ? _activeFocus : ('', null);
  }

  String get highlight => _visibleFocus.$1;
  int? get highlightOccurrence => _visibleFocus.$2;
  String get caption =>
      _clipCaption ??
      (_previewing || _playingReaction || !running ? '' : _activeCaption);
  @override
  bool get speakingClip => _clipCaption?.isNotEmpty == true;
  String get language => _turn?.language ?? '';
  String get role => _turn?.role ?? 'teacher';
  final _pronunciations = <String, String>{
    'i': 'aɪ',
    'hi': 'haɪ',
    "i'm": 'aɪm',
    'leo': 'ˈliːəʊ',
    'am': 'æm',
    'name': 'neɪm',
    'my': 'maɪ',
    'lin': 'lɪn',
    'is': 'ɪz',
    "name's": 'neɪmz',
    'your': 'jɔː',
    "what's": 'wɒts',
    'what': 'wɒt',
    'sorry': 'ˈsɒri',
    'pat': 'pæt',
    'again': 'əˈɡen',
    'could': 'kʊd',
    'you': 'juː',
    'say': 'seɪ',
    'that': 'ðæt',
    'ben': 'ben',
    'was': 'wɒz',
    'yes': 'jes',
    'no': 'nəʊ',
    'bev': 'bev',
    'thanks': 'θæŋks',
    'for': 'fɔː',
    'saying': 'ˈseɪɪŋ',
  };
  final _wordClasses = <String, String>{
    'i': '代词',
    'hi': '感叹词',
    'leo': '名词',
    'am': '动词',
    'name': '名词',
    'my': '限定词',
    'lin': '名词',
    'is': '动词',
    'your': '限定词',
    'what': '代词',
    'sorry': '形容词',
    'pat': '名词',
    'again': '副词',
    'could': '情态动词',
    'you': '代词',
    'say': '动词',
    'that': '代词',
    'ben': '名词',
    'was': '动词',
    'yes': '感叹词',
    'no': '感叹词',
    'bev': '名词',
    'thanks': '感叹词',
    'for': '介词',
    'saying': '动词',
  };
  static const _capitalized = {'i', "i'm", 'leo', 'lin', 'pat', 'ben', 'bev'};
  String _defaultWords = 'review-words', _defaultSentences = 'review-sentences';
  String get _wordCatalog =>
      _lessonCatalog(lessonIndex, 'words', _defaultWords);
  String get _sentenceCatalog =>
      _lessonCatalog(lessonIndex, 'sentences', _defaultSentences);

  String _lessonCatalog(int index, String type, String fallback) {
    final clips = _lessons.elementAtOrNull(index)?['clips'] as Map?;
    return clips?[type] as String? ?? fallback;
  }

  void _prefetchClips(int index) {
    unawaited(
      SpeechClient.preloadGuidedCatalog(
        _lessonCatalog(index, 'words', _defaultWords),
      ),
    );
    if (_lessons.elementAtOrNull(index)?['clips'] != null) {
      unawaited(
        SpeechClient.preloadGuidedCatalog(
          _lessonCatalog(index, 'sentences', _defaultSentences),
        ),
      );
    }
  }

  final _reviews = <_Turn, PronunciationFeedback>{};
  final _acceptedIntroductions = <_Turn, ({String answer, bool supported})>{};
  final _dialogueChoices = GuidedDialogueChoices();
  final _skipped = <_Turn>{};
  final _readingStreaks = <_Turn, GuidedReviewStreak>{};
  final _deferredReviews = <_Turn, String>{};
  final _unconfirmedReadings = <_Turn>{};
  Future<Map<String, List<Map<String, dynamic>>>>? _leoFeedback;
  final _feedbackOrder = <String, List<Map<String, dynamic>>>{};
  final _lastFeedback = <String, String>{};
  final _random = Random();

  Future<Map<String, List<Map<String, dynamic>>>> _loadFeedbackAudio() async {
    try {
      final data = jsonDecode(
        await rootBundle.loadString('assets/guided/leo-feedback.json'),
      ) as Map<String, dynamic>;
      return data.map(
        (key, value) =>
            MapEntry(key, (value as List).cast<Map<String, dynamic>>()),
      );
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, dynamic>?> _nextFeedbackClip(String group) async {
    final bank = await (_leoFeedback ??= _loadFeedbackAudio());
    final clips = bank[group];
    if (clips == null || clips.isEmpty) return null;
    final order = _feedbackOrder.putIfAbsent(group, () => []);
    if (order.isEmpty) {
      order.addAll(clips);
      order.shuffle(_random);
      if (order.length > 1 && order.last['text'] == _lastFeedback[group]) {
        order.insert(0, order.removeLast());
      }
    }
    final selected = order.removeLast();
    _lastFeedback[group] = selected['text'] as String;
    return selected;
  }

  void _stopReaction() {
    if (!_playingReaction) return;
    _playingReaction = _reactionContinues = false;
    _resultBoard = null;
    _clearClipCaption();
    avatar.stopCurriculumAudio(invalidatePending: true);
  }

  void _clearClipCaption() {
    _clipCaptionClock?.dispose();
    _clipCaptionClock = null;
    _clipCaption = null;
    _clipFocus = ('', null);
  }

  Ticker? _trackClipCaption(Map<String, dynamic> audio) {
    _clearClipCaption();
    final times = (audio['captionTimeline'] as List? ?? const []).cast<List>();
    final text = audio['text']?.toString() ?? '';
    final firstCaption = times.isEmpty ? text : times.first[1] as String;
    final focus = (audio['focusTimeline'] as List? ?? const []).cast<List>();
    if (times.isEmpty && text.isEmpty && focus.isEmpty) return null;
    final token = _epoch;
    _clipCaptionClock = Ticker((_) {
      if (!_valid(token)) {
        _clearClipCaption();
        return;
      }
      final time = avatar.curriculumAudioSeconds;
      final entry = times.lastWhere(
        (item) => (item[0] as num) <= time,
        orElse: () => const [],
      );
      final caption = time <= 0
          ? ''
          : entry.isEmpty
          ? firstCaption
          : entry[1] as String;
      final nextFocus = time > 0 ? guidedFocusAt(focus, time) : ('', null);
      if (caption == _clipCaption && nextFocus == _clipFocus) return;
      _clipCaption = caption;
      _clipFocus = nextFocus;
      notifyListeners();
    }, debugLabel: 'Guided clip audio')..start();
    return _clipCaptionClock;
  }

  Future<bool> _playReactionClip(
    Map<String, dynamic>? clip, {
    Duration limit = const Duration(seconds: 4),
  }) async {
    if (clip == null) return false;
    final captionClock = _trackClipCaption(clip);
    try {
      await avatar.playCurriculumAudio(clip).timeout(limit);
      return true;
    } catch (error) {
      debugPrint('Guided response playback: $error');
      if (_playingReaction) avatar.stopCurriculumAudio(invalidatePending: true);
      return false;
    } finally {
      if (identical(_clipCaptionClock, captionClock)) _clearClipCaption();
    }
  }

  String _correctionText(PronunciationFeedback report, WordFeedback focus) {
    final word = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)?")
        .allMatches(report.target)
        .map((match) => match[0]!)
        .firstWhere(
          (value) => _previewKey(value) == focus.word,
          orElse: () => focus.word,
        );
    if (focus.status == 'missing') return '补上 $word，再读一遍。';
    final phone =
        phoneNames[focus.phone.replaceAll(RegExp(r'[0-9]'), '').toLowerCase()];
    return phone == null ? '听一下 $word，再读一遍。' : '留意 $word 的 /$phone/，再读一遍。';
  }

  Future<void> _giveCorrection(
    String message,
    String group,
    int generation, {
    WordFeedback? focus,
    Future<Map<String, dynamic>?>? nicknameCue,
    String? courseClip,
  }) async {
    if (_captureTurn == null) {
      _setSpeechFeedback(message, listenAgain: false);
      return;
    }
    feedbackText = message;
    automaticState = 'correction';
    recording = false;
    _feedbackReader.playing = true;
    _playingReaction = true;
    notifyListeners();
    final named = await nicknameCue;
    if (!_captureActive(generation) || !_playingReaction) return;
    final turn = _captureTurn;
    final clip =
        named != null &&
            turn != null &&
            _markLeoAddress(LeoMoment.encouragement, turn.lesson)
        ? named
        : null;
    final reaction = courseClip == null
        ? clip ?? await _nextFeedbackClip(group)
        : {
            ..._courseReaction(courseClip),
            'text': message,
            'captionTimeline':
                (_invitationFor(turn)?['retryCaptionTimelines']
                    as Map?)?[courseClip],
          };
    if (!_captureActive(generation) || !_playingReaction) return;
    await _playReactionClip(
      reaction,
      limit: Duration(
        seconds: courseClip != null ? 20 : (clip == null ? 4 : 7),
      ),
    );
    if (!_captureActive(generation) || !_playingReaction) return;
    if (focus != null && _pronunciations.containsKey(_previewKey(focus.word))) {
      await _playReactionClip({
        'kind': 'local-guided-review',
        'word': _previewKey(focus.word),
        'catalog': _wordCatalog,
      });
    }
    if (!_captureActive(generation) || !_playingReaction) return;
    _playingReaction = false;
    _setSpeechFeedback(message, listenAgain: true);
  }

  Future<void> _acceptTurn(
    _Turn turn, {
    required bool early,
    bool introduction = false,
    String? openResponse,
    (Map, String)? choice,
  }) async {
    final supported = _modelAnswer.isNotEmpty;
    _clearModelAnswer();
    if (openResponse != null && choice == null) {
      _acceptedIntroductions[turn] = (
        answer: openResponse,
        supported: supported,
      );
    }
    if (_requiredTurn == null) {
      unawaited(_pause());
      _requiredTurn = turn;
      _sync(turn.end, force: true);
    }
    _skipped.remove(turn);
    _readingStreaks.remove(turn);
    _deferredReviews.remove(turn);
    _unconfirmedReadings.remove(turn);
    final token = _epoch;
    recording = false;
    automaticState = 'success';
    avatar.guidedCelebration.value = _random.nextInt(1 << 30);
    wordFeedback = [];
    feedbackText = early
        ? '抢答正确！'
        : introduction
        ? '自我介绍成功！'
        : turn.openAnswer
        ? '回答正确！'
        : '读对了！';
    _feedbackReader.playing = true;
    _playingReaction = _reactionContinues = true;
    final success =
        choice?.$1 ??
        guidedSuccessReply(
          _invitationFor(turn),
          _acceptedIntroductions[turn]?.answer,
        );
    final reply = success?['successClip'] as String?;
    final resultBoard = success?['resultBoard'] as Map?;
    if (reply != null && resultBoard != null) {
      _resultBoard = resultBoard;
      notifyListeners();
      final played = await _playReactionClip({
        ..._courseReaction(reply),
        'teachingPhase': 'success',
        'text': success?['resultCaption'],
        'captionTimeline': success?['resultCaptionTimeline'],
      }, limit: const Duration(seconds: 20));
      if (!_valid(token) || !_playingReaction) return;
      _resultBoard = null;
      _playingReaction = _reactionContinues = false;
      if (choice != null) {
        if (!played) {
          _armCapture(turn, turn.answer, openAnswer: true);
          feedbackText = '刚才的回复没有播出，请再说一次。';
          notifyListeners();
          return;
        }
        _dialogueChoices.remember(
          turn.lesson,
          turn.start,
          turn.invitation!,
          choice.$1,
        );
        _acceptedIntroductions[turn] = (
          answer: choice.$2,
          supported: supported,
        );
      }
      continueReading();
      return;
    }
    notifyListeners();
    final named =
        !early &&
            !introduction &&
            _hasReadingProgress(turn.lesson, minimum: 2) &&
            _canAddressLeo(LeoMoment.progress, turn.lesson)
        ? await _leoClip(
            LeoMoment.progress,
            turn.lesson,
          ).timeout(const Duration(milliseconds: 750), onTimeout: () => null)
        : null;
    if (!_valid(token) || !_playingReaction) return;
    final clip =
        named != null && _markLeoAddress(LeoMoment.progress, turn.lesson)
        ? named
        : await _nextFeedbackClip(
            early
                ? 'early'
                : introduction
                ? 'introduction'
                : 'correct',
          );
    if (!_valid(token) || !_playingReaction) return;
    final voice = _playReactionClip(
      clip == null ? null : {...clip, 'teachingPhase': 'success'},
      limit: Duration(seconds: named != null && identical(clip, named) ? 7 : 4),
    );
    await Future.wait([
      voice,
      Future<void>.delayed(const Duration(milliseconds: 850)),
    ]);
    if (!_valid(token) || !_playingReaction) return;
    if (reply != null) {
      await _playReactionClip(
        _courseReaction(reply),
        limit: const Duration(seconds: 20),
      );
      if (!_valid(token) || !_playingReaction) return;
    }
    _playingReaction = _reactionContinues = false;
    continueReading();
  }

  Map<String, dynamic> _courseReaction(String key) => {
    'kind': 'local-guided-review',
    'catalog': _sentenceCatalog,
    'sentence': key,
  };

  Future<bool> _saveReview(Map<String, Object?> item) async {
    if (!saveReviewToAccount) return false;
    for (var attempt = 0; attempt < 2 && !_closed; attempt++) {
      try {
        final reply = await _api
            .request(
              'learning/guided/review',
              method: 'POST',
              data: {...item, 'epoch': learningEpoch},
            )
            .timeout(const Duration(milliseconds: 900));
        return reply['saved'] == true;
      } catch (_) {
        // Both attempts use the same event ID.
      }
    }
    return false;
  }

  Future<void> _deferReview(_Turn turn, GuidedReviewStreak streak) async {
    final target = _captureTarget;
    final words = RegExp(
      r"[a-z]+(?:'[a-z]+)?",
      caseSensitive: false,
    ).allMatches(target).map((word) => word[0]!).toList();
    final position = words.length == 1 ? 0 : streak.wordPosition;
    final fixedReading = !_openCapture;
    if (fixedReading) {
      _deferredReviews[turn] = position == null ? target : words[position];
    }
    _skipped.add(turn);
    _readingStreaks.remove(turn);
    final token = _epoch;
    automaticState = 'review-deferred';
    recording = false;
    feedbackText = '这一项先留着，我们继续。';
    wordFeedback = [];
    _feedbackReader.playing = true;
    _playingReaction = _reactionContinues = true;
    notifyListeners();
    final now = DateTime.now().microsecondsSinceEpoch;
    final saved =
        fixedReading &&
        avatar.accountId.isNotEmpty &&
        await _saveReview({
          'event': '$now-${_random.nextInt(1 << 30)}',
          'at': now ~/ 1000,
          'course': _lessons[turn.lesson]['id'] as String,
          'target': target,
          'wordPosition': position,
          'reason': streak.needsConfirmation
              ? 'needs_confirmation'
              : 'pronunciation',
        });
    if (!_valid(token) || !_playingReaction) return;
    final clip = await _nextFeedbackClip(
      saved ? 'reviewSaved' : 'reviewContinue',
    );
    if (!_valid(token) || !_playingReaction) return;
    feedbackText = saved && streak.needsConfirmation
        ? '这项暂时没确认，已留到复习。我们继续。'
        : clip?['text'] as String? ??
              (saved ? '已留到复习。你练得很认真，我们继续。' : '你练得很认真，我们继续。');
    notifyListeners();
    await Future.wait([
      _playReactionClip(clip, limit: const Duration(milliseconds: 6500)),
      Future<void>.delayed(const Duration(milliseconds: 850)),
    ]);
    if (!_valid(token) || !_playingReaction) return;
    _playingReaction = _reactionContinues = false;
    continueReading();
  }

  String _unconfirmedReading(_Turn? turn, String message) {
    if (turn == null ||
        turn != _requiredTurn ||
        _unconfirmedReadings.add(turn)) {
      return message;
    }
    return '这句暂时没确认。可以再读，或点右箭头继续。';
  }

  String _lessonId(int lesson) => _lessons[lesson]['id'] as String;
  String? get _learnerNickname =>
      avatar.accountId.isEmpty ? null : avatar.nickname;
  bool _canAddressLeo(LeoMoment moment, int lesson) =>
      _leoAddress.canAddress(_learnerNickname, _lessonId(lesson), moment);
  bool _markLeoAddress(LeoMoment moment, int lesson) =>
      _leoAddress.markAddressed(_learnerNickname, _lessonId(lesson), moment);

  bool _hasReadingProgress(int lesson, {int minimum = 1}) =>
      _reviews.entries
          .where((entry) => entry.key.lesson == lesson && entry.value.passed)
          .take(minimum)
          .length ==
      minimum;

  Future<Map<String, dynamic>?> _leoClip(LeoMoment moment, int lesson) {
    final id = _lessonId(lesson);
    final key = (avatar.accountId, _learnerNickname, moment, id);
    return _leoClips.putIfAbsent(
      key,
      () => _requestLeo(moment, id).then((clip) {
        if (clip == null) _leoClips.remove(key);
        return clip;
      }),
    );
  }

  Future<Map<String, dynamic>?> _requestLeo(
    LeoMoment moment,
    String lesson,
  ) async {
    try {
      final response = await _api.request(
        'learning/guided/greeting',
        method: 'POST',
        data: {'moment': moment.name, 'lesson': lesson},
      );
      final clip = response['clip'];
      if (clip is! Map<String, dynamic>) return null;
      // The greeting service supplies audio for this fixed, lesson-specific copy.
      final line = switch ((moment, lesson)) {
        (LeoMoment.opening, 'U01-01') => '这节课我们练介绍自己，也学怎么问名字。',
        (LeoMoment.opening, 'U02-01') => '这节课我们练没听清时，怎么请对方再说一次。',
        (LeoMoment.opening, 'U02-02') => '今天我们练只听清一部分时，怎么把猜到的名字问出来。',
        (LeoMoment.opening, _) => '我们开始今天的练习吧。',
        (LeoMoment.progress, 'U02-01') => '你太厉害了，我们接着来！',
        (LeoMoment.progress, _) => '你这遍说得很清楚，真棒！',
        (LeoMoment.encouragement, _) => '先听一遍，再试试。',
        (LeoMoment.closing, _) => '这课就练到这儿，下次见。',
      };
      return {...clip, 'text': clip['text'] ?? '$_learnerNickname，$line'};
    } catch (_) {
      return null;
    }
  }

  Future<void> _startWithLeo(
    int token,
    int lesson,
    _NarrationResume resume,
  ) async {
    final audio = await _leoClip(
      LeoMoment.opening,
      lesson,
    ).timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (!_valid(token)) return;
    if (audio == null || !_markLeoAddress(LeoMoment.opening, lesson)) {
      _resumeNarration(resume);
    } else {
      _preview(audio);
    }
  }

  Future<void> _speakLeoAtRest(LeoMoment moment, int lesson) async {
    final token = _epoch;
    final audio = await _leoClip(
      moment,
      lesson,
    ).timeout(const Duration(seconds: 2), onTimeout: () => null);
    if (!_valid(token) || audio == null || running || loading || _previewing)
      return;
    if (_feedbackReader.busy || _feedbackReader.gate.voiced > 0) return;
    if (!_markLeoAddress(moment, lesson)) return;
    final resumeListening = feedbackOpen && automaticState == 'listening';
    _feedbackReader.playing = true;
    _previewing = true;
    if (identical(avatar.guidedTrackClock, _trackClock)) {
      avatar.guidedTrackClock = null;
    }
    try {
      _trackClipCaption(audio);
      await avatar.playCurriculumAudio(audio);
    } catch (_) {
      // An optional greeting must not interrupt the lesson or its feedback.
    } finally {
      if (_valid(token)) {
        _clearClipCaption();
        _previewing = false;
        if (resumeListening && feedbackOpen) _feedbackReader.resumeCapture();
        avatar.setCurriculumPhase('listen');
        notifyListeners();
      }
    }
  }

  @override
  List<String> get courseReviewWords =>
      _lessonWords.elementAtOrNull(lessonIndex) ?? const [];

  @override
  String? teachingWordClass(String word) {
    final key = _previewKey(word);
    final classes =
        _lessons.elementAtOrNull(lessonIndex)?['wordClasses'] as Map?;
    return classes?[key] as String? ?? _wordClasses[key];
  }

  @override
  String reviewIpa(String word) {
    final key = _previewKey(word);
    final local =
        _lessons.elementAtOrNull(lessonIndex)?['pronunciations'] as Map?;
    final ipa = local?[key] as String? ?? _pronunciations[key];
    return ipa == null ? '' : '/$ipa/';
  }

  @override
  Map<String, dynamic>? get teachingCard {
    if (!reviewing) return null;
    final attempts = _reviews.entries
        .where((entry) => entry.key.lesson == lessonIndex)
        .map((entry) => entry.value);
    final passed = attempts.where((attempt) => attempt.passed).toList();
    final introductions = _acceptedIntroductions.entries
        .where((entry) => entry.key.lesson == lessonIndex)
        .map((entry) => entry.value);
    final supported = introductions.where((entry) => entry.supported).length;
    final weakWord = _reviews.entries
        .where(
          (entry) =>
              entry.key.lesson == lessonIndex &&
              !_deferredReviews.containsKey(entry.key),
        )
        .map((entry) => entry.value)
        .where((attempt) => !attempt.passed && attempt.confirmedFocus != null)
        .lastOrNull
        ?.confirmedFocus
        ?.word;
    return {
      'summary': true,
      'board': const [],
      'learningSummary': {
        'counts': {
          'follow': passed.length,
          'supported': supported,
          'transfer': introductions.length - supported,
        },
        'sentences': [
          for (final attempt in passed) attempt.target,
          ...introductions
              .map((entry) => entry.answer)
              .where((heard) => heard.isNotEmpty),
        ],
        'review': {
          for (final entry in _deferredReviews.entries)
            if (entry.key.lesson == lessonIndex) entry.value,
          if (weakWord != null) weakWord,
        }.toList(),
        'skipped': _skipped.where((turn) => turn.lesson == lessonIndex).length,
      },
    };
  }

  @override
  CourseInfo get activeCourse => CourseInfo(courseId, '', lessonTitle, '');
  @override
  CourseInfo? get nextCourse => null;
  @override
  int get reviewPageCount => super.reviewPageCount + 1;

  int get _segmentIndex => _segmentStarts.lastIndexWhere((i) => i <= _index);

  @override
  double get courseProgress {
    if (_lessonStarts.isEmpty) return 0;
    final first = _segmentStarts.indexOf(_lessonStarts[lessonIndex]);
    final nextLesson = _lessonStarts.elementAtOrNull(lessonIndex + 1);
    final limit = nextLesson == null
        ? _segmentStarts.length
        : _segmentStarts.indexOf(nextLesson);
    final length = limit - first;
    final position = reviewing ? length + reviewPage : _segmentIndex - first;
    return (position / (length + reviewPageCount - 1)).clamp(0.0, 1.0);
  }

  Future<void> _load() =>
      _planFuture ??= _readPlan().onError((Object e, StackTrace s) {
        _planFuture = null;
        Error.throwWithStackTrace(e, s);
      });
  Future<void> _readPlan() async {
    final data = jsonDecode(await rootBundle.loadString(planAsset)) as Map;
    final lessons = (data['lessons'] as List).cast<Map<String, dynamic>>();
    final turns = <_Turn>[], sections = <int>[], starts = <int>[];
    final vocabulary = <List<String>>[];
    final englishWord = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)?");
    for (var l = 0; l < lessons.length; l++) {
      final words = <String>{};
      starts.add(turns.length);
      final parts = lessons[l]['sections'] as List;
      if (parts.isEmpty) throw const FormatException('课程没有小节');
      double? earliestAnswer;
      for (var s = 0; s < parts.length; s++) {
        sections.add(turns.length);
        final list = parts[s]['cues'] as List;
        if (list.isEmpty) throw const FormatException('小节没有录音');
        for (final cue in list) {
          final turn = _Turn(cue, l, s, parts[s]['title'] as String);
          if (turn.start >= turn.end ||
              turn.end > turn.stop ||
              (turns.isNotEmpty &&
                  (turn.start - turns.last.stop).abs() > .02)) {
            throw const FormatException('录音与板书时间不连续');
          }
          earliestAnswer ??= turn.start;
          if (turn.invitation != null) {
            if (!turn.listenFrom.isFinite ||
                !turn.inviteAt.isFinite ||
                turn.listenFrom < earliestAnswer ||
                turn.listenFrom > turn.start ||
                turn.inviteAt < turn.listenFrom ||
                turn.inviteAt >= turn.end) {
              throw const FormatException('练习时点无效');
            }
            earliestAnswer = turn.stop;
          }
          turns.add(turn);
          if (cue['lang'] == 'en') {
            for (final match in englishWord.allMatches(cue['text'] as String)) {
              words.add(match[0]!.toLowerCase().replaceAll('’', "'"));
            }
          }
        }
      }
      final authoredWords = lessons[l]['vocabulary'] as List?;
      vocabulary.add(
        authoredWords?.cast<String>() ??
            [
              for (final word in words)
                _capitalized.contains(word)
                    ? word[0].toUpperCase() + word.substring(1)
                    : word,
            ],
      );
    }
    final duration = (data['duration'] as num).toDouble();
    if (turns.isEmpty || (turns.last.stop - duration).abs() > .15) {
      throw const FormatException('录音长度有误');
    }
    if (_closed) return;
    final clips = data['clips'] as Map?;
    final customWords = clips?['words'];
    final customSentences = clips?['sentences'];
    if (customWords is String) _defaultWords = customWords;
    if (customSentences is String) _defaultSentences = customSentences;
    final pronunciations = data['pronunciations'] as Map?;
    final wordClasses = data['wordClasses'] as Map?;
    if (pronunciations != null) {
      _pronunciations.addAll(pronunciations.cast<String, String>());
    }
    if (wordClasses != null)
      _wordClasses.addAll(wordClasses.cast<String, String>());
    _lessons.addAll(lessons);
    _prefetchClips(0);
    _leoFeedback ??= _loadFeedbackAudio();
    _turns.addAll(turns);
    final sentencePreviews = data['sentencePreviews'] as List?;
    if (sentencePreviews != null) {
      _sentenceKeys.addAll(sentencePreviews.cast<String>().map(_previewKey));
    } else {
      for (final turn in turns) {
        for (final text in [turn.board['en'], turn.invitation?['en']]) {
          if (text is String &&
              RegExp(r'[.!?]$').hasMatch(text.trim()) &&
              !text.trim().endsWith('...')) {
            _sentenceKeys.add(_previewKey(text));
          }
        }
      }
    }
    _sectionStarts.addAll(sections);
    _lessonStarts.addAll(starts);
    _lessonWords.addAll(vocabulary);
    for (var i = 0; i < turns.length; i++) {
      final previous = i == 0 ? null : turns[i - 1];
      final current = turns[i];
      if (previous == null ||
          previous.lesson != current.lesson ||
          previous.section != current.section ||
          (current.segment != null
              ? current.segment != previous.segment
              : previous.text != current.text ||
                    previous.invitation != null ||
                    current.invitation != null)) {
        _segmentStarts.add(i);
      }
    }
    _asset = data['audio'] as String;
    _duration = duration;
    _mouthCues = MouthCue.fromJson(data['visemes']);
    ready = true;
    courseMode = true;
  }

  Future<void> prepare([int initialLesson = 0]) async {
    final token = ++_epoch;
    _requestedLesson = initialLesson;
    try {
      await _load();
      if (!_valid(token)) return;
      _prefetchClips(initialLesson);
      _sync(_lessonStart(initialLesson), force: true);
      if (_canAddressLeo(LeoMoment.opening, initialLesson)) {
        unawaited(_leoClip(LeoMoment.opening, initialLesson));
      }
    } catch (e) {
      _failed(token);
    }
  }

  bool _valid(int token) => !_closed && token == _epoch;
  double _lessonStart(int id) =>
      _turns[_lessonStarts[id.clamp(0, _lessonStarts.length - 1)]].start;
  Future<void> _source() =>
      _mediaFuture ??= _setSource().onError((Object e, StackTrace s) {
        _mediaFuture = null;
        Error.throwWithStackTrace(e, s);
      });
  Future<void> _setSource() async {
    await _speaker.setAsset(_asset);
  }

  // Preserve the menu item's user gesture before its route reports selection.
  void unlockAudioForSelection() {
    _startedCourse = true;
    _microphoneWanted = true;
    _microphoneError = '';
    _warmMicrophone();
    _selectionAudioGate = _speaker.unlockFromGesture().then<Object?>(
      (_) => null,
      onError: (Object error) => error,
    );
    avatar.unlockCurriculumAudio();
  }

  Future<void> start(int lessonIndex) {
    _startedCourse = true;
    _requestedLesson = lessonIndex;
    _dialogueChoices.clear();
    _acceptedIntroductions.removeWhere(
      (turn, _) =>
          turn.lesson == lessonIndex &&
          (turn.choiceKey != null || turn.followsChoice),
    );
    _skipped.removeWhere(
      (turn) =>
          turn.lesson == lessonIndex &&
          (turn.choiceKey != null || turn.followsChoice),
    );
    return _playAt(() => _lessonStart(lessonIndex), opening: true);
  }

  Future<void> _playAt(
    double Function() target, {
    _Turn? correction,
    _NarrationResume? resume,
    bool opening = false,
    bool manual = false,
  }) {
    if (_closed) return Future.value();
    if (opening || manual) {
      _readingStreaks.clear();
      avatar.guidedCelebration.value = null;
    }
    _stopReaction();
    _endPreview();
    _closeFeedback();
    _requiredTurn = null;
    reviewing = false;
    _microphoneWanted = _startedCourse;
    _warmMicrophone();
    manualNavigation = manual;
    _activeCorrection = correction;
    if (_seeking) _speaker.cancelPendingSeek();
    if (running) unawaited(_speaker.pause());
    final destination = ready ? target().clamp(0.0, _duration) : null;
    if (manual && destination != null) {
      final lesson = _turns[_indexAt(destination)].lesson;
      final invalidated = _dialogueChoices.rewind(lesson, destination);
      bool stale(_Turn turn) =>
          turn.lesson == lesson &&
          (invalidated.contains(turn.choiceKey) ||
              turn.followsChoice &&
                  (invalidated.contains(turn.followUpChoiceKey) ||
                      destination <= turn.start));
      _acceptedIntroductions.removeWhere((turn, _) => stale(turn));
      _skipped.removeWhere(stale);
    }
    _pendingResume =
        resume ??
        (destination == null
            ? null
            : (time: destination, correction: correction));
    final token = ++_epoch;
    // Called in the tap stack. The same unlocked element plays all courses.
    if (opening && _selectionAudioGate == null) unlockAudioForSelection();
    final gate =
        _selectionAudioGate ??
        _speaker.unlockFromGesture().then<Object?>(
          (_) => null,
          onError: (Object error) => error,
        );
    _selectionAudioGate = null;
    _stopTrackClock();
    loading = true;
    _seeking = true;
    running = false;
    ended = false;
    coursePaused = false;
    failure = null;
    _interrupted = false;
    if (destination != null) {
      _sync(destination, force: true);
    } else {
      notifyListeners();
    }
    _commands = _commands.then((_) async {
      if (!_valid(token)) return;
      try {
        final unlockError = await gate;
        if (unlockError != null) throw unlockError;
        await _load();
        if (!_valid(token)) return;
        final time = destination ?? target().clamp(0.0, _duration);
        if (destination == null) {
          _pendingResume = (time: time, correction: correction);
          _sync(time, force: true);
        }
        if (opening) _prefetchClips(lessonIndex);
        await _source();
        if (!_valid(token)) return;
        await _speaker.seek(Duration(microseconds: (time * 1000000).round()));
        if (!_valid(token)) return;
        if (opening && _canAddressLeo(LeoMoment.opening, lessonIndex)) {
          unawaited(
            _startWithLeo(token, lessonIndex, (
              time: time,
              correction: correction,
            )),
          );
          return;
        }
        loading = false;
        _seeking = false;
        _pendingResume = null;
        running = true;
        playing = true;
        avatar.guidedTrackClock = _trackClock;
        avatar.guidedMouthCues = _mouthCues;
        _sync(time, force: true);
        // Native just_audio's play Future resolves at pause/end, while the
        // browser resolves at playback start. Never serialize commands on it.
        unawaited(
          _speaker.play().catchError((Object _) {
            _failed(token);
          }),
        );
        final lesson = lessonIndex;
        final boundary = _lessonStarts.elementAtOrNull(lesson + 1);
        final lessonEnd = boundary == null ? _duration : _turns[boundary].start;
        final last = _turns[(boundary ?? _turns.length) - 1];
        final reviewAt = last.closing
            ? min(last.end + .5, lessonEnd)
            : lessonEnd;
        final next =
            correction ??
            _turns
                .where(
                  (t) =>
                      t.lesson == lesson &&
                      t.invitation != null &&
                      t.stop > time,
                )
                .firstOrNull;
        final stopAt = correction == null
            ? next?.end
            : _turns
                  .firstWhere(
                    (t) => t.start == correction.replayStart,
                    orElse: () => correction,
                  )
                  .end;
        if (next != null) _armOnTrack(next, time, correction != null);
        _clock = Ticker((_) {
          if (!_valid(token) || !running) return;
          final position = _seconds;
          if (position > time) _trackHasMoved = true;
          if (onStudyEvent != null &&
              !_reportedStart &&
              position > time + .02) {
            _reportedStart = true;
            onStudyEvent?.call('start');
          }
          if (next != null && stopAt != null && position >= stopAt) {
            _waitForReading(next);
          } else if (position >= reviewAt) {
            _showReview(lesson, natural: true);
          } else {
            _sync(position);
            if (next != null) _armOnTrack(next, position, correction != null);
          }
        }, debugLabel: 'Guided main track audio')..start();
      } catch (e) {
        _failed(token);
      }
    });
    return _commands;
  }

  int _indexAt(double time) {
    int low = 0, high = _turns.length;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      if (_turns[mid].start <= time) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return low;
  }

  void _sync(double time, {bool force = false}) {
    if (_closed || _turns.isEmpty) return;
    _heldSeconds = time;
    final low = _indexAt(time);
    final f = _turns[low];
    final wait =
        f.invitation != null &&
        time >= f.end &&
        time < f.stop &&
        !ended &&
        (!f.followsChoice || _invitationFor(f) != null);
    final focus = wait || reviewing || !_trackHasMoved
        ? ('', null)
        : f.focusAt(time);
    final focusChanged = focus != _activeFocus;
    final caption = f.captionAt(time);
    final captionChanged = caption != _activeCaption;
    if (!force &&
        low == _index &&
        practice == wait &&
        !focusChanged &&
        !captionChanged) {
      return;
    }
    final previous = _turn;
    final oldSegment = _segmentIndex;
    final phaseChanged = practice != wait;
    _index = low;
    _activeFocus = focus;
    _activeCaption = caption;
    if (!force && oldSegment != _segmentIndex) manualNavigation = false;
    practice = wait;
    courseId = _lessons[f.lesson]['id'] as String;
    coursePosition = f.section;
    courseTotal = sectionCount;
    if (phaseChanged || force) {
      avatar.setCurriculumPhase(
        running && !wait && !ended ? 'demonstrate' : 'listen',
      );
    }
    if (force ||
        phaseChanged ||
        focusChanged ||
        captionChanged ||
        oldSegment != _segmentIndex ||
        previous?.text != f.text ||
        previous?.highlight != f.highlight ||
        !mapEquals(previous?.board, f.board)) {
      notifyListeners();
    }
  }

  void _armOnTrack(_Turn turn, double time, bool correction) {
    if (correction ||
        _previewing ||
        _captureTurn == turn ||
        time < turn.listenFrom ||
        time >= turn.end ||
        turn.followsChoice && _invitationFor(turn) == null) {
      return;
    }
    if (turn.allowEarly || time >= turn.inviteAt) {
      _armCapture(turn, turn.answer, openAnswer: turn.openAnswer);
    }
  }

  bool _acceptsTrackFrame() {
    if (_inBackground || _previewing || _playingReaction) return false;
    if (!running) return true;
    final progress = _seconds;
    // Browser echo cancellation runs on the input. Also exclude the teacher's
    // English mic echo (with a small acoustic tail) from answer evidence.
    // The Chinese invitation stays open, including before the final example.
    final current = _turns[_indexAt(progress)];
    final recent = _turns[_indexAt(progress - .17)];
    return !(current.language == 'en' && progress < current.end ||
        recent.language == 'en' && progress < recent.end + .17);
  }

  void _waitForReading(_Turn turn) {
    unawaited(_pause());
    _sync(turn.end, force: true);
    _requiredTurn = turn;
    if (turn.followsChoice && _invitationFor(turn) == null) {
      _skipped.add(turn);
      continueReading();
      return;
    }
    _listenForRequiredTurn();
    _releasePendingFeedback();
  }

  void _listenForRequiredTurn() {
    final turn = _requiredTurn;
    if (turn == null) return;
    if (_captureTurn != turn || !feedbackOpen) {
      _armCapture(turn, turn.answer, openAnswer: turn.openAnswer);
    }
    if (!turn.openAnswer ||
        _heardSpeech ||
        _modelAnswerTimer != null ||
        _modelAnswer.isNotEmpty) {
      return;
    }
    final answer = _modelAnswerFor(turn);
    if (answer.isEmpty) return;
    final generation = _feedbackGeneration;
    _modelAnswerTimer = Timer(_modelAnswerDelay, () {
      _modelAnswerTimer = null;
      if (!_captureActive(generation) ||
          _requiredTurn != turn ||
          _inBackground ||
          _previewing ||
          _playingReaction ||
          _heardSpeech) {
        return;
      }
      _modelAnswer = answer;
      notifyListeners();
    });
  }

  String _modelAnswerFor(_Turn? turn) {
    if (turn?.openAnswer != true) return '';
    final answer = _invitationFor(turn)?['modelAnswer'];
    return answer is String ? answer.trim() : '';
  }

  void _clearModelAnswer() {
    _modelAnswerTimer?.cancel();
    _modelAnswerTimer = null;
    _modelAnswer = '';
  }

  void continueReading() => _continueReading();

  void _continueReading({bool manual = false}) {
    final turn = _requiredTurn;
    if (turn == null) return;
    final limit =
        _lessonStarts.elementAtOrNull(turn.lesson + 1) ?? _turns.length;
    if (identical(turn, _turns[limit - 1])) {
      _showReview(turn.lesson);
      return;
    }
    unawaited(_playAt(() => turn.stop, manual: manual));
  }

  void retryReading() {
    final turn = _requiredTurn;
    if (turn != null) {
      if (_microphoneError.isNotEmpty) {
        _microphoneError = '';
        _warmMicrophone();
      }
      if (turn.followsChoice) {
        unawaited(_replayDialogueAnswer(turn));
      } else {
        unawaited(_playAt(() => turn.replayStart, correction: turn));
      }
    }
  }

  Map? _invitationFor(_Turn? turn) {
    final invitation = turn?.invitation;
    if (invitation == null) return null;
    return _dialogueChoices.practice(turn!.lesson, invitation);
  }

  SpokenAnswerRule? _ruleFor(_Turn? turn) {
    if (turn?.followsChoice != true) return turn?.rule;
    final invitation = _invitationFor(turn);
    return invitation == null
        ? null
        : SpokenAnswerRule.fromPractice(invitation);
  }

  Future<void> _replayDialogueAnswer(_Turn turn) async {
    final reply = _dialogueChoices.priorReply(turn.lesson, turn.invitation!);
    if (reply == null || _playingReaction) return;
    final token = _epoch;
    _closeFeedback();
    _playingReaction = true;
    _feedbackReader.playing = true;
    await _playReactionClip({
      ..._courseReaction(reply['successClip'] as String),
      'teachingPhase': 'listen',
      'text': reply['resultCaption'],
      'captionTimeline': reply['resultCaptionTimeline'],
    }, limit: const Duration(seconds: 20));
    if (!_valid(token) || !_playingReaction || _requiredTurn != turn) return;
    _playingReaction = false;
    _listenForRequiredTurn();
  }

  void _showReview(int lesson, {bool natural = false}) {
    if (reviewing) return;
    final limit = _lessonStarts.elementAtOrNull(lesson + 1) ?? _turns.length;
    final last = _turns[limit - 1];
    if (onStudyEvent != null &&
        natural &&
        _reportedStart &&
        !_reportedFinish &&
        _turns
            .getRange(_lessonStarts[lesson], limit)
            .every(
              (turn) =>
                  turn.invitation == null ||
                  _reviews[turn]?.passed == true ||
                  _acceptedIntroductions.containsKey(turn) ||
                  _skipped.contains(turn),
            )) {
      _reportedFinish = true;
      onStudyEvent?.call('finish');
    }
    _pendingResume = null;
    _endPreview();
    unawaited(_pause(notify: false));
    _stopReaction();
    _closeFeedback();
    _microphoneWanted = false;
    _requiredTurn = null;
    reviewing = true;
    reviewPage = 0;
    if (!last.closing &&
        _hasReadingProgress(lesson) &&
        _canAddressLeo(LeoMoment.closing, lesson)) {
      unawaited(_speakLeoAtRest(LeoMoment.closing, lesson));
    }
    _sync(last.closing ? last.end : last.start, force: true);
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 100), () {
        if (!_closed && reviewing && !_microphoneWanted)
          return _stopMicrophone();
      }),
    );
  }

  void _failed(int token) {
    if (!_valid(token)) return;
    _pendingResume = null;
    _stopTrackClock();
    _seeking = running = playing = loading = false;
    failure = '声音暂时未能播放，点按重试';
    coursePaused = true;
    avatar.setCurriculumPhase('listen');
    notifyListeners();
  }

  void _stopTrackClock() {
    _clock?.dispose();
    _clock = null;
    _trackHasMoved = false;
  }

  Future<void> _pause({bool cancelSeek = false, bool notify = true}) async {
    if (_closed) return;
    ++_epoch;
    if (running) _heldSeconds = _seconds;
    _stopTrackClock();
    running = playing = loading = _seeking = false;
    coursePaused = true;
    avatar.setCurriculumPhase('listen');
    if (notify) notifyListeners();
    if (cancelSeek) _speaker.cancelPendingSeek();
    await _speaker.pause();
  }

  void toggleCoursePause() {
    _interrupted = false;
    if (running || loading) {
      unawaited(_pause());
    } else if (ended || !ready) {
      unawaited(
        start(ended && fixedCourseNumber == null ? 0 : _requestedLesson),
      );
    } else {
      final time = _heldSeconds;
      unawaited(_playAt(() => time));
    }
  }

  Future<void> practiceTarget() async {
    if (_closed || !canPracticeTarget || waitingForReading) return;
    final resume = feedbackOpen ? _resumeAfterFeedback : running;
    final target = feedbackTarget;
    final replay = _turn!.replayStart;
    _endPreview();
    _stopReaction();
    unawaited(_pause());
    _resumeAfterFeedback = resume;
    _feedbackReturn = replay;
    _microphoneError = '';
    _armCapture(null, target, openAnswer: false);
  }

  void _warmMicrophone() {
    if (!_microphoneWanted ||
        _closed ||
        _inBackground ||
        reviewing ||
        _feedbackReader.enabled ||
        _readerStartup != null ||
        _microphoneError.isNotEmpty)
      return;
    // Keep one playback-and-recording session during the lesson. Switching
    // categories on each answer changes the system output level on iOS.
    _speaker.useDuplexSession();
    final start = _feedbackReader.start();
    _readerStartup = start;
    unawaited(
      start.whenComplete(() {
        if (identical(_readerStartup, start)) _readerStartup = null;
        if (!_feedbackReader.enabled) {
          if (_microphoneError.isEmpty) {
            _warmMicrophone();
          } else {
            _speaker.restoreAudioSession();
          }
        }
      }),
    );
  }

  Future<void> _stopMicrophone({bool dispose = false}) async {
    try {
      if (dispose) {
        await _feedbackReader.dispose();
      } else {
        await _feedbackReader.stop();
      }
    } finally {
      if (!_microphoneWanted) _speaker.restoreAudioSession();
    }
  }

  void _armCapture(_Turn? turn, String target, {required bool openAnswer}) {
    _closeFeedback();
    final generation = ++_feedbackGeneration;
    feedbackOpen = recording = true;
    _captureTurn = turn;
    _captureTarget = target.replaceAll('’', "'");
    _openCapture = openAnswer;
    automaticState = 'starting';
    feedbackText = _microphoneError;
    _feedbackReader.target(_captureTarget, '$courseId:$_index:$generation');
    _feedbackReader.resumeCapture();
    if (!openAnswer &&
        turn != null &&
        _hasReadingProgress(turn.lesson) &&
        _canAddressLeo(LeoMoment.progress, turn.lesson)) {
      unawaited(_leoClip(LeoMoment.progress, turn.lesson));
    }
    if (_feedbackReader.enabled) {
      _onCaptureState('listening', '');
    } else if (_microphoneError.isNotEmpty) {
      _onCaptureState('error', _microphoneError);
    } else {
      _warmMicrophone();
      notifyListeners();
    }
  }

  void _onSpeechStart() {
    if (!feedbackOpen || _closed) return;
    _modelAnswerTimer?.cancel();
    _modelAnswerTimer = null;
    _heardSpeech = true;
    _earlyAnswer =
        running &&
        _captureTurn?.allowEarly == true &&
        _seconds - .1 < _captureTurn!.inviteAt;
    wordFeedback = [];
    feedbackText = '';
    liveTranscript = '';
    notifyListeners();
  }

  void _releasePendingFeedback() {
    _narrationEndsForFeedback?.complete();
    _narrationEndsForFeedback = null;
  }

  Future<void> _waitToGiveFeedback() async {
    if (running) await (_narrationEndsForFeedback ??= Completer<void>()).future;
  }

  bool _captureActive(int generation) =>
      !_closed && feedbackOpen && generation == _feedbackGeneration;

  void _onCaptureState(String state, String message) {
    if (_closed || _inBackground || reviewing) return;
    if (state == 'error') {
      _microphoneError = message.isEmpty ? '暂时无法听到你的声音，请检查麦克风权限。' : message;
    }
    if (!feedbackOpen || _closed) return;
    automaticState = state;
    recording =
        state == 'starting' || state == 'listening' || state == 'processing';
    if (state == 'error') feedbackText = _microphoneError;
    notifyListeners();
  }

  void _onCaptureTranscript(String text) {
    if (_closed ||
        !feedbackOpen ||
        _feedbackReader.playing ||
        text == liveTranscript)
      return;
    if (running && text.isNotEmpty) {
      final answer = _ruleFor(_captureTurn)?.classify(_captureTarget, text);
      if (answer == GuidedAnswer.offTopic || answer == GuidedAnswer.unclear)
        return;
    }
    liveTranscript = text;
    notifyListeners();
  }

  void _setSpeechFeedback(String message, {required bool listenAgain}) {
    feedbackText = message;
    recording = listenAgain;
    automaticState = listenAgain ? 'listening' : 'rest';
    if (listenAgain) {
      _heardSpeech = false;
      _feedbackReader.resumeCapture();
    } else {
      _feedbackReader.playing = true;
      _feedbackReader.target('', 'reviewed:$_feedbackGeneration');
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> _assessCapturedPhrase(
    String target,
    Uint8List wav,
  ) => _api
      .request(
        'learning/guided/oral',
        method: 'POST',
        data: {'target': target, 'audio': base64Encode(wav)},
      )
      .timeout(const Duration(seconds: 5));

  Future<bool> _verifyCapturedSpelling(
    String target,
    Uint8List wav,
    GuidedSpellingRival? rival,
    int generation,
  ) async {
    final report = (await _assessCapturedPhrase(target, wav))['result'];
    if (report is! Map || !_captureActive(generation)) return false;
    if (rival == null) {
      return GuidedSpellingEvidence.compare(target, report, wav).matches;
    }
    // The oral endpoint allows one pending assessment per user.
    final competingReport = (await _assessCapturedPhrase(
      rival.target,
      wav,
    ))['result'];
    if (competingReport is! Map || !_captureActive(generation)) return false;
    final positive = SpellingContrastAssessment.fromReference(
      reference: target,
      result: report,
    );
    final competing = SpellingContrastAssessment.fromReference(
      reference: rival.target,
      result: competingReport,
    );
    final terminalIndex = positive.referenceTokens.length - 2;
    final result = switch (rival.kind) {
      GuidedSpellingContrastKind.doubleE =>
        GuidedSpellingContrast.compareDoubleE(
          wav: wav,
          positive: positive,
          competing: competing,
          doubleIndex: terminalIndex,
          positiveVerified: GuidedSpellingEvidence.compare(
            target,
            report,
            wav,
          ).matches,
        ),
      GuidedSpellingContrastKind.repeatedE =>
        GuidedSpellingContrast.compareRepeatedE(
          wav: wav,
          positive: positive,
          singleE: competing,
          firstEIndex: terminalIndex,
        ),
    };
    return result.allowsRecovery;
  }

  Future<void> _scoreCapture(Uint8List wav, Future<String> transcript) async {
    final generation = _feedbackGeneration;
    final target = _captureTarget;
    final turn = _captureTurn;
    final early = _earlyAnswer;
    if (!_captureActive(generation)) return;
    GuidedReviewStreak? streak;
    Future<bool> advanceIfStuck({
      PronunciationFeedback? report,
      bool matchesBoard = false,
    }) async {
      if (streak != null ||
          turn == null ||
          turn != _requiredTurn ||
          early ||
          !_captureActive(generation))
        return false;
      final current = _readingStreaks.putIfAbsent(turn, GuidedReviewStreak.new);
      streak = current;
      if (!current.record(report, matchesBoard: matchesBoard)) return false;
      await _deferReview(turn, current);
      return true;
    }

    try {
      final heard = await transcript.timeout(
        const Duration(milliseconds: 2500),
        onTimeout: () => '',
      );
      if (!_captureActive(generation)) return;
      final rule = _ruleFor(turn);
      var answer = rule?.classify(target, heard) ?? guidedAnswer(target, heard);
      String? spellingHint;
      final spelling = _openCapture ? rule?.spellingCheck(heard) : null;
      if (spelling != null &&
          (answer == GuidedAnswer.matches || !running && spelling.recover)) {
        final verified = await _verifyCapturedSpelling(
          spelling.target,
          wav,
          spelling.rival,
          generation,
        );
        if (!_captureActive(generation)) return;
        if (verified) {
          answer = GuidedAnswer.matches;
        } else if (answer == GuidedAnswer.matches || heard.trim().isNotEmpty) {
          answer = GuidedAnswer.offTopic;
          spellingHint = spelling.hint;
        }
      }
      Map? choiceReply;
      if (answer == GuidedAnswer.matches && turn?.choiceKey != null) {
        choiceReply = _dialogueChoices.chosenReply(turn!.invitation!, heard);
        if (choiceReply == null) answer = GuidedAnswer.offTopic;
      }
      // Ambient/off-topic speech during narration must not change playback
      // or give the learner an unsolicited correction.
      if (running &&
          answer != GuidedAnswer.matches &&
          (early ||
              answer == GuidedAnswer.offTopic ||
              answer == GuidedAnswer.unclear)) {
        _ignoreNarrationCapture();
        return;
      }
      if (heard.isNotEmpty) liveTranscript = heard;
      if (_openCapture && answer == GuidedAnswer.matches && turn != null) {
        await _acceptTurn(
          turn,
          early: early,
          introduction: rule?.asksForName == true,
          openResponse: heard,
          choice: choiceReply == null ? null : (choiceReply, heard),
        );
        return;
      }
      final checkUntranscribedWord =
          reviewShortWords &&
          !_openCapture &&
          !running &&
          heard.trim().isEmpty &&
          guidedSingleWord(target);
      if (!checkUntranscribedWord &&
          (answer == GuidedAnswer.unclear ||
              answer == GuidedAnswer.offTopic ||
              answer == GuidedAnswer.missingName)) {
        final (message, clip) = switch (answer) {
          GuidedAnswer.offTopic
              when _openCapture && rule?.asksForName != true =>
            (
              spellingHint ??
                  rule?.meaningCorrection(heard) ??
                  turn?.invitation?['retryText'] as String? ??
                  '这次还不能确认，请按本轮要求再说一次。',
              'retry',
            ),
          GuidedAnswer.offTopic => (
            _openCapture ? '请用英语介绍自己的名字，再说一次。' : '这次请读屏幕上的英文。',
            'offTopic',
          ),
          GuidedAnswer.missingName => ('再告诉我你的名字。', 'introductionName'),
          _ => (_unconfirmedReading(turn, '这次没听清，再说一次。'), 'retry'),
        };
        await _waitToGiveFeedback();
        if (_captureActive(generation)) {
          if (await advanceIfStuck()) return;
          final meaningClips =
              _invitationFor(turn)?['meaningRetryClips'] as Map?;
          final selectedMeaningClip = meaningClips?[message] as String?;
          final defaultRetryClip = turn?.invitation?['retryClip'] as String?;
          final retryClip = rule?.usesMeaning == true
              ? selectedMeaningClip
              : defaultRetryClip;
          await _giveCorrection(
            message,
            clip,
            generation,
            courseClip: answer == GuidedAnswer.offTopic ? retryClip : null,
          );
        }
        return;
      }
      final reference = rule?.assessmentTarget(target, heard) ?? target;
      final response = await _assessCapturedPhrase(reference, wav);
      if (!_captureActive(generation)) return;
      final result = response['result'];
      if (result is! Map) {
        await _waitToGiveFeedback();
        if (!_captureActive(generation) || await advanceIfStuck()) return;
        _setSpeechFeedback(
          '这次没有取得清楚的录音，可以再说一次。',
          listenAgain: waitingForReading,
        );
        return;
      }
      final agreement = guidedWordAgreement(reference, heard);
      final report = PronunciationFeedback(
        reference,
        result,
        transcriptWords: agreement,
        allowShortWordTolerance: reviewShortWords,
      );
      if (guidedReadingPasses(
        answer,
        agreement,
        report,
        allowAcousticOnly: checkUntranscribedWord,
      )) {
        if (turn != null) {
          _reviews[turn] = report;
          await _acceptTurn(turn, early: early);
        } else {
          _setSpeechFeedback('这句读得很清楚。', listenAgain: false);
        }
        return;
      }
      if (running && early) {
        _ignoreNarrationCapture();
        return;
      }
      await _waitToGiveFeedback();
      if (!_captureActive(generation)) return;
      if (report.passed) {
        if (await advanceIfStuck()) return;
        final shown = _unconfirmedReading(turn, '识别和发音评测还不一致，再试一次。');
        await _giveCorrection(shown, 'retry', generation);
        return;
      }
      Future<Map<String, dynamic>?>? nicknameCue;
      final focus = report.reliable ? report.confirmedFocus : null;
      final matchesBoard = guidedWordAgreement(
        target,
        reference,
      ).every((agrees) => agrees == true);
      if (turn != null && focus != null && !early) {
        _reviews[turn] = report;
      }
      if (await advanceIfStuck(report: report, matchesBoard: matchesBoard))
        return;
      if (turn != null &&
          focus != null &&
          (streak?.confirmed ?? 0) >= 2 &&
          _canAddressLeo(LeoMoment.encouragement, turn.lesson)) {
        nicknameCue = _leoClip(
          LeoMoment.encouragement,
          turn.lesson,
        ).timeout(const Duration(milliseconds: 750), onTimeout: () => null);
      }
      if (focus != null &&
          matchesBoard &&
          listEquals(
            guidedWordKeys(displayedEnglish),
            guidedWordKeys(reference),
          )) {
        wordFeedback = [
          for (final (position, word) in report.words.indexed)
            if (const {'wrong', 'practice', 'missing'}.contains(word.status))
              {...word.toJson(), 'position': position},
        ];
      }
      await _giveCorrection(
        focus == null
            ? _unconfirmedReading(turn, '这次没听清，再说一次。')
            : _correctionText(report, focus),
        focus == null
            ? 'retry'
            : focus.status == 'missing'
            ? 'missing'
            : 'pronunciation',
        generation,
        focus: focus,
        nicknameCue: nicknameCue,
      );
    } catch (_) {
      if (!_captureActive(generation)) return;
      if (running) {
        _ignoreNarrationCapture();
      } else {
        if (await advanceIfStuck()) return;
        _setSpeechFeedback('暂时未收到发音反馈，可以再说一次。', listenAgain: waitingForReading);
      }
    }
  }

  void _ignoreNarrationCapture() {
    liveTranscript = '';
    _setSpeechFeedback('', listenAgain: true);
  }

  void _closeFeedback() {
    _clearModelAnswer();
    if (!feedbackOpen) return;
    ++_feedbackGeneration;
    feedbackOpen = recording = false;
    liveTranscript = automaticState = '';
    _feedbackReader.playing = true;
    _feedbackReader.target('', 'closed:$_feedbackGeneration');
    feedbackText = '';
    _captureTurn = null;
    _releasePendingFeedback();
    _heardSpeech = false;
    wordFeedback = [];
  }

  void cancelPractice() {
    if (!feedbackOpen) return;
    final resume = _resumeAfterFeedback;
    final time = _feedbackReturn;
    _closeFeedback();
    if (resume) {
      unawaited(_playAt(() => time));
    } else {
      _sync(time, force: true);
    }
  }

  void _endPreview() {
    if (!_previewing) return;
    _previewing = false;
    _previewResume = null;
    _clearClipCaption();
    avatar.stopCurriculumAudio(invalidatePending: true);
  }

  @override
  void previewIpa(String symbol) =>
      _preview({'kind': 'local-phonetic-reference', 'symbol': symbol});

  @override
  void previewWord(String word) {
    _previewWord(word);
  }

  @override
  void previewBoardWord(String text, String word, int occurrence) {
    _previewWord(
      word,
      occurrence: _previewKey(text) == _previewKey(displayedEnglish)
          ? occurrence
          : null,
    );
  }

  void _previewWord(String word, {int? occurrence}) {
    final key = _previewKey(word);
    if (!_pronunciations.containsKey(key)) return;
    final lesson = _lessons.elementAtOrNull(lessonIndex);
    final captions = lesson?['wordCaptions'] as Map?;
    final timing = lesson?['wordCaptionTimings'] as Map?;
    final spoken = captions?[key] as String? ?? key;
    _preview({
      'kind': 'local-guided-review',
      'word': key,
      'catalog': _wordCatalog,
      'text': spoken,
      'captionTimeline': timing?[key],
      if (occurrence != null && _previewKey(spoken) == key)
        'focusTimeline': [
          [0, key, occurrence],
        ],
    });
  }

  String _previewKey(String text) => text
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ');

  @override
  bool canPreviewSentence(String text) =>
      _sentenceKeys.contains(_previewKey(text));

  @override
  void previewSentence(String text) {
    if (canPreviewSentence(text)) {
      final key = _previewKey(text);
      final previews =
          _lessons.elementAtOrNull(lessonIndex)?['sentenceTimings'] as Map?;
      final timing = previews?[key] as Map?;
      _preview({
        'kind': 'local-guided-review',
        'sentence': key,
        'catalog': _sentenceCatalog,
        'text': text,
        'captionTimeline': timing?['caption'],
        if (_previewKey(displayedEnglish) == key)
          'focusTimeline': timing?['focus'],
      });
    }
  }

  void _preview(Map<String, dynamic> audio) {
    if (!ready ||
        _closed ||
        ended ||
        (loading && _pendingResume == null) ||
        (feedbackOpen && _captureTurn == null && !waitingForReading)) {
      return;
    }
    final advancing = _reactionContinues;
    _stopReaction();
    if (advancing && _requiredTurn != null) {
      final next = _requiredTurn!.stop;
      _previewResume = (time: next, correction: null);
    }
    final resume = _previewing
        ? _previewResume
        : running
        ? (time: _seconds, correction: _activeCorrection)
        : _previewResume ?? _pendingResume;
    final reading = _requiredTurn;
    final cancelSeek = loading && _pendingResume != null;
    _endPreview();
    _closeFeedback();
    _pendingResume = null;
    _previewResume = resume;
    _previewing = true;
    unawaited(_pause(cancelSeek: cancelSeek));
    avatar.unlockCurriculumAudio();
    final token = _epoch;
    if (identical(avatar.guidedTrackClock, _trackClock)) {
      avatar.guidedTrackClock = null;
    }
    unawaited(() async {
      try {
        _trackClipCaption(audio);
        await avatar.playCurriculumAudio({
          ...audio,
          'teachingPhase': 'demonstrate',
        });
      } catch (_) {
        if (_valid(token) && resume == null && !reviewing && reading == null) {
          feedbackText = '试听暂时未能播放，请再点一次';
        }
      } finally {
        if (_valid(token)) {
          _clearClipCaption();
          _previewing = false;
          _previewResume = null;
          if (resume != null) {
            _resumeNarration(resume);
          } else if (reading != null && identical(_requiredTurn, reading)) {
            _listenForRequiredTurn();
          } else {
            avatar.setCurriculumPhase('listen');
            notifyListeners();
          }
        }
      }
    }());
  }

  void _resumeNarration(_NarrationResume resume) {
    unawaited(
      _playAt(() => resume.time, correction: resume.correction, resume: resume),
    );
  }

  void pauseForInterruption() {
    if (_closed || _inBackground) return;
    _inBackground = true;
    _microphoneWanted = false;
    unawaited(_stopMicrophone());
    final advancing = _reactionContinues;
    _stopReaction();
    if (advancing && _requiredTurn != null) {
      _interruptedResume = (time: _requiredTurn!.stop, correction: null);
      _closeFeedback();
      notifyListeners();
      return;
    }
    if (feedbackOpen && !running) {
      _restoreReadingAfterInterruption = waitingForReading;
      _interrupted = _resumeAfterFeedback;
      _heldSeconds = _feedbackReturn;
      _closeFeedback();
      notifyListeners();
      return;
    }
    _closeFeedback();
    if (_previewing || _pendingResume != null) {
      _interruptedResume = _previewing ? _previewResume : _pendingResume;
      _restoreReadingAfterInterruption = _previewing && waitingForReading;
      _pendingResume = null;
      ++_epoch;
      _endPreview();
      unawaited(_pause());
      return;
    }
    if (running || loading) {
      _interrupted = true;
      unawaited(_pause());
    } else if (waitingForReading) {
      _restoreReadingAfterInterruption = true;
    }
  }

  void resumeAfterInterruption() {
    if (_closed || !_inBackground) return;
    _inBackground = false;
    _microphoneError = '';
    _microphoneWanted =
        _restoreReadingAfterInterruption ||
        _interrupted ||
        _interruptedResume != null;
    _warmMicrophone();
    final resume = _interruptedResume;
    _interruptedResume = null;
    if (resume != null && !_closed) {
      _resumeNarration(resume);
      return;
    }
    if (_restoreReadingAfterInterruption) {
      _restoreReadingAfterInterruption = false;
      _listenForRequiredTurn();
      return;
    }
    if (!_interrupted || _closed) return;
    _interrupted = false;
    if (!ready) {
      unawaited(start(_requestedLesson));
      return;
    }
    final time = _heldSeconds;
    unawaited(_playAt(() => time));
  }

  @override
  void pauseCourse() {
    _microphoneWanted = false;
    _interrupted = false;
    _pendingResume = null;
    _interruptedResume = null;
    _restoreReadingAfterInterruption = false;
    _endPreview();
    _stopReaction();
    _closeFeedback();
    unawaited(_stopMicrophone());
    unawaited(_pause());
  }

  void replayExpression() {
    final time = _turn?.replayStart;
    if (time != null) unawaited(_playAt(() => time));
  }

  void replaySection() {
    final i = _sectionStarts.lastWhere((s) => s <= _index, orElse: () => -1);
    if (i >= 0) {
      final time = _turns[i].start;
      unawaited(_playAt(() => time));
    }
  }

  @override
  void replayLesson() => replayExpression();
  @override
  bool get canNavigateBackward =>
      _index >= (_segmentStarts.elementAtOrNull(1) ?? _turns.length) &&
      _turns.isNotEmpty;
  @override
  bool get canNavigateForward => reviewing
      ? reviewPage < reviewPageCount - 1
      : !ended && _segmentStarts.isNotEmpty;
  @override
  String get forwardNavigationLabel => reviewing ? '下一页单词' : '跳过当前小段';
  @override
  String get backwardNavigationLabel =>
      reviewing && reviewPage > 0 ? '上一页单词' : '返回上一小段';
  void navigateSection(int delta) {
    if (_sectionStarts.isEmpty || delta == 0) return;
    final ordinal = _sectionStarts.lastIndexWhere((s) => s <= _index);
    final next = (ordinal + delta).clamp(0, _sectionStarts.length - 1);
    if (next == ordinal) return;
    final time = _turns[_sectionStarts[next]].start;
    unawaited(_playAt(() => time));
  }

  @override
  void navigateCourse(int direction) {
    if (direction == 0 || _segmentStarts.isEmpty || (ended && direction > 0))
      return;
    final current = _segmentIndex;
    if (reviewing) {
      final page = reviewPage + direction.sign;
      if (page < 0) {
        final time = _turns[_segmentStarts[current]].start;
        unawaited(_playAt(() => time));
      } else if (page < reviewPageCount) {
        ++_epoch;
        _endPreview();
        reviewPage = page;
        notifyListeners();
      }
      return;
    }
    if (direction > 0 && waitingForReading) {
      final turn = _requiredTurn!;
      if (_reviews[turn]?.passed != true &&
          !_acceptedIntroductions.containsKey(turn)) {
        if (_skipped.add(turn)) onStudyEvent?.call('skip');
      }
      _continueReading(manual: true);
      return;
    }
    final next = current + direction.sign;
    if (next < 0) return;
    if (next >= _segmentStarts.length ||
        (direction > 0 && _turns[_segmentStarts[next]].lesson != lessonIndex)) {
      _showReview(lessonIndex);
      return;
    }
    final time = _turns[_segmentStarts[next]].start;
    unawaited(_playAt(() => time, manual: true));
  }

  @override
  void dispose() {
    avatar.guidedCelebration.value = null;
    _stopReaction();
    _endPreview();
    _closeFeedback();
    _microphoneWanted = false;
    unawaited(_stopMicrophone(dispose: true));
    if (_ownsApi) _api.dispose();
    _closed = true;
    ++_epoch;
    _stopTrackClock();
    if (identical(avatar.guidedTrackClock, _trackClock)) {
      avatar.guidedTrackClock = null;
      avatar.setCurriculumPhase('listen');
    }
    unawaited(_stateEvents.cancel());
    unawaited(_speaker.dispose());
    super.dispose();
  }
}

class _Turn {
  _Turn(Map cue, this.lesson, this.section, this.sectionTitle)
    : start = (cue['start'] as num).toDouble(),
      end = (cue['end'] as num).toDouble(),
      stop = (cue['stop'] as num).toDouble(),
      replayStart = (cue['replayStart'] as num).toDouble(),
      board = cue['board'] as Map,
      invitation = cue['practice'] as Map?,
      text = (cue['caption'] ?? cue['text']) as String,
      highlight = cue['highlight'] as String? ?? '',
      segment = cue['segment'] as String?,
      focusTimeline = (cue['focusTimeline'] as List? ?? const []).cast<List>(),
      captionTimeline = (cue['captionTimeline'] as List? ?? const [])
          .cast<List>(),
      closing = cue['closing'] == true,
      language = cue['lang'] as String,
      role = cue['role'] as String;
  final int lesson, section;
  final String sectionTitle, text, language, role, highlight;
  final String? segment;
  final bool closing;
  final List<List> focusTimeline;
  final List<List> captionTimeline;
  final double start, end, stop, replayStart;
  final Map board;
  final Map? invitation;
  bool get followsChoice => invitation?['followUp'] != null;
  String? get choiceKey => invitation?['choiceKey'] as String?;
  String? get followUpChoiceKey {
    final followUp = invitation?['followUp'];
    return followUp is Map ? followUp['choiceKey'] as String? : null;
  }

  late final SpokenAnswerRule? rule = invitation == null
      ? null
      : SpokenAnswerRule.fromPractice(invitation!);
  String get answer => invitation!['en'] as String;
  bool get openAnswer => rule?.open == true;
  bool get allowEarly => invitation?['allowEarly'] != false;
  double get listenFrom =>
      (invitation?['listenFrom'] as num?)?.toDouble() ?? start;
  double get inviteAt => (invitation?['inviteAt'] as num?)?.toDouble() ?? start;

  List _timedEntry(List<List> entries, double seconds) => entries.lastWhere(
    (item) => (item[0] as num) <= seconds - start,
    orElse: () => const [],
  );

  (String, int?) focusAt(double seconds) => guidedFocusAt(
    focusTimeline,
    seconds - start,
    end: end - start,
    fallback: highlight,
  );

  String captionAt(double seconds) {
    final entry = _timedEntry(captionTimeline, seconds);
    return entry.isEmpty ? text : entry[1] as String;
  }
}
