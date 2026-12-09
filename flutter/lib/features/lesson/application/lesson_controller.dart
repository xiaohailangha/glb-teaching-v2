import '../../../core/avatar/scene/teaching_math.dart';

import 'package:flutter/foundation.dart';

import '../../../core/avatar/trial_studio_light.dart'
    show TrialStudioTimeMode, parseTrialStudioTimeMode;

import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/lesson_word.dart';
import '../domain/emotion.dart';
import '../domain/vocabulary_ledger.dart';
import '../domain/course_lexicon.dart';
import '../domain/course_catalog.dart';
import '../domain/ipa_sounds.dart';
import '../../../core/avatar/scene/render_budget.dart';

typedef AvatarCommand = void Function(Map<String, Object?> command);

class LessonController extends ChangeNotifier {
  Map<String, dynamic>? get teachingCard => null;
  void retrySpeechInput() => replayLesson();
  String? teachingWordClass(String word) => null;
  bool get canNavigateForward => courseStep != 'summary';
  bool get canNavigateBackward => coursePosition > 0;
  String get forwardNavigationLabel => '跳过当前小段';
  String get backwardNavigationLabel => '返回上一小段';
  int reviewPage = 0, reviewPageSize = 8;
  int get reviewPageCount =>
      (courseReviewWords.length / reviewPageSize).ceil().clamp(1, 100);
  void configureReviewPageSize(int value) {
    if (reviewPageSize == value) return;
    reviewPageSize = value;
    reviewPage = reviewPage.clamp(0, reviewPageCount - 1);
    notifyListeners();
  }

  // When a continuous guided track is active, sample its recorded speech envelope.
  double Function()? guidedTrackClock;
  List<MouthCue> guidedMouthCues = const [];
  void setCurriculumPhase(String phase) =>
      _send?.call({'type': 'curriculum-phase', 'phase': phase});
  void unlockCurriculumAudio() => _send?.call({'type': 'audio-unlock'});
  double get curriculumAudioSeconds {
    var seconds = 0.0;
    _send?.call({
      'type': 'audio-position',
      'read': (double value) => seconds = value,
    });
    return seconds;
  }

  Future<void> playCurriculumAudio(Map<String, dynamic> audio) {
    narrationCaption.value = '';
    if (!ready || _send == null) {
      return Future.error(StateError('人物尚未准备好，请稍后再试'));
    }
    final done = Completer<void>();
    _send!({
      'type': 'curriculum-audio',
      'session': ++session,
      'audio': audio,
      'complete': (Object? error) {
        if (!done.isCompleted) {
          if (error == null) {
            done.complete();
          } else {
            done.completeError(error);
          }
        }
      },
    });
    return done.future.timeout(const Duration(seconds: 40));
  }

  void stopCurriculumAudio({bool invalidatePending = false}) {
    if (invalidatePending) ++session;
    narrationCaption.value = '';
    _send?.call({'type': 'stop'});
  }

  // Caption changes are isolated from the classroom and avatar rebuilds.
  bool get speakingClip => false;
  final narrationCaption = ValueNotifier<String>('');
  final narrationCharacters = ValueNotifier<int>(0);
  LessonController({
    this.accountId = '',
    String? accountNickname,
    this.saveAccountNickname,
  }) {
    if (accountNickname != null) nickname = accountNickname;
  }
  String accountId;
  void Function(String, [Map<String, dynamic>])? onLearningEvent;
  Future<void> Function(String)? saveAccountNickname;
  final resourceTick = ValueNotifier<int>(0);
  bool scenePresented = false;
  bool graphicsLost = false;
  String graphicsFailureReason = '';
  double resourceProgress = 0;
  String resourceLabel = '准备出发';
  Future<void> bindAccount({
    String id = '',
    String? name,
    Future<void> Function(String)? saveName,
  }) async {
    stop();
    await _saveQueue;
    accountId = id;
    saveAccountNickname = saveName;
    nickname = name ?? '莉莉';
    courseCheckpoint = null;
    vocabulary.seen.clear();
    vocabulary.newThisCourse.clear();
    await loadCourseProgress();
    if (!_disposed) notifyListeners();
  }

  void resetResources() {
    graphicsLost = false;
    ready = scenePresented = false;
    error = null;
    resourceProgress = 0;
    resourceLabel = '重新准备';
    resourceTick.value++;
    notifyListeners();
  }

  String _storageKey(String key) =>
      accountId.isEmpty ? key : 'account:$accountId:$key';

  final vocabulary = VocabularyLedger();
  String nickname = '莉莉';
  static const closingCheers = [
    '辛苦啦！',
    '你真棒！',
    '太酷啦！',
    '给自己点个赞！',
    '这份坚持，真不错！',
    '为你鼓掌！',
  ];
  int _closingIndex = math.Random().nextInt(closingCheers.length);
  String get closingCheer => closingCheers[_closingIndex];
  String get closingSpeech => address('本节课我们就学到这里。$closingCheer');

  String address(String message) =>
      nickname.isEmpty ? message : '$nickname，$message';
  Future<void> setNickname(String value) async {
    final updated = String.fromCharCodes(value.trim().runes.take(12));
    if (saveAccountNickname != null) await saveAccountNickname!(updated);
    nickname = updated;
    if (!_disposed) notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey('learner-nickname-v1'), nickname);
  }

  bool automaticReading = false, automaticStarting = false;
  String automaticFeedback = '', selectedWord = '';
  String automaticState = '', liveTranscript = '', coachSentence = '';
  bool get showingSpeech => liveTranscript.isNotEmpty;
  final guidedCelebration = ValueNotifier<int?>(null);
  double micLevel = 0;
  String spokenWord = '';
  List<Map> speechWordTimings = [];
  List<Map<String, dynamic>> wordFeedback = [];
  Future<void> _saveVocabulary() async {
    final data = jsonEncode(vocabulary.toJson());
    final key = _storageKey('vocabulary-exposure-v1');
    final courseKey = _storageKey('course-new:$courseId');
    final newlySeen = jsonEncode(vocabulary.newThisCourse.toList());
    _saveQueue = _saveQueue.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(key, data);
        await prefs.setString(courseKey, newlySeen);
      } catch (_) {}
    });
  }

  void expose(String text) {
    if (courseMode && courseStep != 'summary') {
      encounteredCourseWords.addAll(
        VocabularyLedger.words(text).where(courseLexicon.containsKey),
      );
    }
    if (vocabulary.expose(text)) {
      onLearningEvent?.call('expose', {'words': vocabulary.seen.toList()});
      unawaited(_saveVocabulary());
    }
  }

  void previewBoardWord(String text, String word, int occurrence) =>
      previewWord(word);

  void previewWord(String raw) {
    final key = raw.toLowerCase();
    final item = courseLexicon[key];
    if (item == null) return;
    selectedWord = key;
    expose(key);
    previewCourse(item.clip);
    notifyListeners();
  }

  bool canPreviewSentence(String text) => false;
  void previewSentence(String text) {}

  final playbackTick = ValueNotifier<int>(0);
  int index = 0, iteration = 0, session = 0;
  bool ready = false, playing = false, repeating = false, closeUp = false;
  bool emotionMode = false, emotionReel = false;
  bool courseMode = false, hideAnswer = false;
  String courseStyle = 'adult', courseText = '', courseStep = '';
  List<Map<String, String>> courseOptions = [];
  bool coursePaused = false;
  String courseSpeechText = '';
  List<Map<String, String>> courseSegments = [];
  String courseDisplay = '', coursePicture = '', courseChapter = '';
  int coursePosition = 0, courseTotal = 1;
  double get courseProgress =>
      ((coursePosition + 1) / courseTotal).clamp(0.0, 1.0);
  final encounteredCourseWords = <String>{};
  List<String> get courseReviewWords {
    final row = courseCatalog.where((c) => c.id == courseId).firstOrNull;
    final words = row?.reviewWords ?? [];
    return words.isEmpty
        ? encounteredCourseWords.toList()
        : words.where(courseLexicon.containsKey).toList();
  }

  String reviewIpa(String word) => courseLexicon[word]?.ipa ?? '';
  List<String>? confirmedCourseWords;
  int confirmedWordTotal = 0;
  String? verifiedCourseClosing;
  String courseId = 'adult-fruit-v2';
  CourseInfo get activeCourse =>
      courseCatalog.firstWhere((c) => c.id == courseId);
  CourseInfo? get nextCourse {
    final i = courseCatalog.indexOf(activeCourse);
    return i + 1 < courseCatalog.length ? courseCatalog[i + 1] : null;
  }

  Future<void> selectCourse(String id) async {
    if (!courseCatalog.any((c) => c.id == id)) return;
    final selection = ++_courseSelection;
    selectingCourse = true;
    stop();
    if (!_disposed) notifyListeners();
    try {
      await _saveQueue;
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || selection != _courseSelection) return;
      courseId = id;
      encounteredCourseWords.clear();
      courseCheckpoint = null;
      final saved = prefs.getString(_storageKey(id));
      if (saved != null) {
        final data = jsonDecode(saved);
        if (data is Map && data['courseId'] == id && data['version'] == 1) {
          courseCheckpoint = Map<String, dynamic>.from(data);
        }
      }
      vocabulary.newThisCourse.clear();
      final ledger = prefs.getString(_storageKey('course-new:$id'));
      if (ledger != null) {
        vocabulary.newThisCourse.addAll(
          (jsonDecode(ledger) as List).cast<String>().map(
            VocabularyLedger.lemma,
          ),
        );
      }
      await prefs.setString(_storageKey('active-course'), id);
      courseMode = false;
      courseStep = '';
    } finally {
      if (selection == _courseSelection) {
        selectingCourse = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  bool selectingCourse = false;
  int _courseSelection = 0;

  Map<String, dynamic>? courseCheckpoint;
  bool get adultCourse => courseMode && courseStyle == 'adult';
  Future<void> _saveQueue = Future.value();

  /// Read only this learner's persisted checkpoints, after pending writes finish.
  Future<Map<String, Map<String, dynamic>>> readCourseCheckpoints() async {
    await _saveQueue;
    final prefs = await SharedPreferences.getInstance();
    final result = <String, Map<String, dynamic>>{};
    for (final course in courseCatalog) {
      try {
        final raw = prefs.getString(_storageKey(course.id));
        if (raw == null) continue;
        final data = jsonDecode(raw);
        if (data is Map &&
            data['version'] == 1 &&
            data['courseId'] == course.id) {
          result[course.id] = Map<String, dynamic>.from(data);
        }
      } catch (_) {
        // One damaged local record must not hide the other courses.
      }
    }
    return result;
  }

  Future<void> loadCourseProgress() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      const resetKey = 'formal723-local-history-reset';
      if (prefs.getBool(resetKey) != true) {
        final oldCourse = RegExp(
          r'^(?:account:[^:]+:)?(?:course-new:)?(?:N26-[A-Z0-9-]+|U[0-9]{2}-[A-Z0-9]+|B1[.]01[-.A-Z0-9]*|adult-[a-zA-Z0-9-]+)$',
        );
        const oldHistory = {
          'active-course',
          'vocabulary-exposure-v1',
          'formal-cloud-revisions',
          'formal-learning-upload-v1',
          'formal-learning-upload-v2',
        };
        for (final key in prefs.getKeys()) {
          if (oldCourse.hasMatch(key) ||
              oldHistory.contains(key.split(':').last)) {
            await prefs.remove(key);
          }
        }
        await prefs.setBool(resetKey, true);
      }
      if (accountId.isEmpty) {
        nickname = prefs.getString(_storageKey('learner-nickname-v1')) ?? '莉莉';
      }
      if (!_disposed) notifyListeners();
      final vocab = prefs.getString(_storageKey('vocabulary-exposure-v1'));
      if (vocab != null) {
        final data = jsonDecode(vocab);
        if (data is Map) vocabulary.restore(data);
      }
      final active = prefs.getString(_storageKey('active-course'));
      courseId = courseCatalog.any((c) => c.id == active)
          ? active!
          : courseCatalog.first.id;
      final courseNew = prefs.getString(_storageKey('course-new:$courseId'));
      if (courseNew != null) {
        vocabulary.newThisCourse
          ..clear()
          ..addAll(
            (jsonDecode(courseNew) as List).cast<String>().map(
              VocabularyLedger.lemma,
            ),
          );
      }
      final saved = prefs.getString(_storageKey(courseId));
      if (!_disposed && courseCheckpoint == null && saved != null) {
        final data = jsonDecode(saved);
        if (data is Map && data['version'] == 1) {
          courseCheckpoint = Map<String, dynamic>.from(data);
          if (vocab == null) {
            for (final word
                in (data['taught'] as List? ?? []).whereType<String>()) {
              vocabulary.expose(word);
            }
            unawaited(_saveVocabulary());
          }
        }
        notifyListeners();
      }
    } catch (_) {
      /* Storage unavailable does not prevent learning. */
    }
  }

  void _saveCourse() {
    final data = jsonEncode(courseCheckpoint);
    final key = _storageKey(courseId);
    _saveQueue = _saveQueue.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(key, data);
      } catch (_) {}
    });
  }

  Future<void> persistBeforeRecovery() async {
    await _saveQueue;
    if (courseCheckpoint == null) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      _storageKey(courseId),
      jsonEncode(courseCheckpoint),
    );
    final active = await prefs.setString(
      _storageKey('active-course'),
      courseId,
    );
    if (!saved || !active) throw StateError('Checkpoint not persisted');
  }

  void pauseCourse() {
    if (!adultCourse || coursePaused) return;
    onLearningEvent?.call('pause');
    coursePaused = true;
    vocabulary.inCourse = false;
    automaticReading = automaticStarting = false;
    playing = false;
    captureState = 'idle';
    session++;
    _send?.call({'type': 'stop', 'session': session});
    notifyListeners();
  }

  void previewCourse(String clip) {
    onLearningEvent?.call('help');
    if (!adultCourse || coursePaused || !ready) return;
    captureState = 'idle';
    _send?.call({'type': 'course-preview', 'clip': clip, 'session': session});
  }

  void previewIpa(String symbol) {
    final id = ipaSounds[symbol];
    if (id == null || !adultCourse || coursePaused || !ready) return;
    _send?.call({
      'type': 'course-sound',
      'clip': 'phoneme_$id',
      'symbol': symbol,
      'session': session,
    });
  }

  void navigateCourse(int direction) {
    onLearningEvent?.call('skip', {'direction': direction});
    if (!adultCourse || coursePaused || !ready) return;
    _send?.call({
      'type': 'course-navigate',
      'direction': direction < 0 ? -1 : 1,
      'session': session,
    });
  }

  int emotionIndex = 0;
  Emotion get emotion => emotions[emotionIndex];
  double rate = 1, progress = 0, level = 0;
  String viseme = '';
  String lessonPhase = 'ready';
  String activeSound = '';
  bool speechAvailable = false;
  String captureState = 'idle', speechFeedback = '';
  bool get capturing => captureState == 'recording';
  bool get processingSpeech => captureState == 'processing';
  bool get canCapture =>
      speechAvailable &&
      !emotionMode &&
      !coursePaused &&
      !(adultCourse && courseStep == 'extension_gate') &&
      (lessonPhase == 'listen' || lessonPhase == 'recall');
  bool get awaitingResponse =>
      !courseMode && !emotionMode && lessonPhase == 'listen';
  String get displayWord => hideAnswer
      ? (lessonPhase == 'recall' ? word.meaning : '…')
      : word.id.toUpperCase();
  String get lessonHeading => switch (lessonPhase) {
    'introduce' => 'LOOK & LISTEN',
    'invite' || 'listen' => 'YOUR TURN',
    'encourage' => 'KEEP GOING',
    _ => 'LISTEN & REPEAT',
  };
  String get lessonHint => courseMode && courseText.isNotEmpty
      ? courseText
      : switch (lessonPhase) {
          'introduce' => '我们一起看看这个单词',
          'demonstrate' => rate < 1 ? '慢慢听，再跟着读' : '听一听它的发音',
          'invite' || 'listen' => '轮到你了，试着说一遍',
          'encourage' => '保持练习，我们继续',
          'phoneme' => '听 /$activeSound/，留意口型',
          'meaning' => '听中文释义',
          _ => '点击单词，开始一起练习',
        };
  String? error;
  Map<String, dynamic> diagnostics = {};
  AvatarCommand? _send;
  final studioTimeMode = ValueNotifier<TrialStudioTimeMode>(
    TrialStudioTimeMode.auto,
  );
  Map<String, Object?> _renderSettings = {
    'type': 'render-settings',
    'quality': isMobileBrowser ? 'medium' : 'high',
    'adaptive': true,
  };
  void setRenderSettings(Map<String, Object?> value) {
    _renderSettings = Map.of(value);
    if (const bool.fromEnvironment('SNOW_STEP_TRIAL', defaultValue: true)) {
      if (value['studioTimeMode'] case final String raw) {
        studioTimeMode.value = parseTrialStudioTimeMode(raw);
      }
    } else {
      _renderSettings.remove('studioTimeMode');
    }
    if (ready) _send?.call(_renderSettings);
  }

  bool _renderIdle = false;
  void trialReact(String kind, {Object? motion}) {
    if (_disposed || !ready) return;
    _send?.call({
      'type': 'trial-react',
      'kind': kind,
      if (motion != null) 'motion': motion,
    });
  }

  void trialBoardGlance() {
    if (!_disposed && ready) _send?.call({'type': 'trial-board-glance'});
  }

  void stopTrialIdle() {
    if (!_disposed && ready) _send?.call({'type': 'trial-idle-stop'});
  }

  double? readTrialCloseUp() {
    if (_disposed || !ready) return null;
    double? progress;
    _send?.call({
      'type': 'trial-focus-read',
      'read': (double value) => progress = value,
    });
    return progress;
  }

  void scrubTrialCloseUp(double progress) {
    if (!_disposed && ready) {
      _send?.call({'type': 'trial-focus-scrub', 'progress': progress});
    }
  }

  void setTrialCloseUp(bool enabled) {
    if (!_disposed && ready) {
      _send?.call({'type': 'trial-focus', 'closeUp': enabled});
    }
  }

  bool get renderIdle => _renderIdle;
  void setRenderIdle(bool idle) {
    if (_disposed || _renderIdle == idle) return;
    _renderIdle = idle;
    if (ready) _send?.call({'type': 'render-activity', 'idle': idle});
  }

  bool _disposed = false;
  LessonWord get word => lessonWords[index];
  void attach(AvatarCommand send) {
    _send = send;
  }

  void handle(Map<String, dynamic> message) {
    if (_disposed) return;
    final event = message['event'];
    if (event == 'graphics-lost' || event == 'error')
      narrationCaption.value = '';
    if (const {
      'resource-progress',
      'scene-presented',
      'ready',
      'error',
      'graphics-lost',
    }.contains(event)) {
      resourceTick.value++;
    }
    if (event == 'graphics-lost') {
      graphicsFailureReason = message['reason'] as String? ?? 'G1';
      graphicsLost = true;
      ready = false;
      playing = false;
    } else if (event == 'resource-progress') {
      resourceProgress = (message['value'] as num).toDouble().clamp(0, .99);
      resourceLabel = message['label'] as String;
    } else if (event == 'scene-presented') {
      scenePresented = true;
      resourceProgress = 1;
      resourceLabel = '准备好了';
    } else if (event == 'ready') {
      ready = true;
      error = null;
      diagnostics = message;
      speechAvailable = (message['speech'] as Map?)?['configured'] == true;
      _send?.call({'type': 'focus', 'closeUp': closeUp});
      _send?.call(_renderSettings);
      _send?.call({'type': 'render-activity', 'idle': _renderIdle});
    } else if (event == 'error') {
      error = message['message']?.toString() ?? '人物加载失败，请重试';
      playing = false;
    } else if (event == 'stats') {
      diagnostics = {...diagnostics, ...message};
    } else {
      if (message['session'] != session) return;
      if (event == 'narration-caption') {
        narrationCharacters.value =
            (message['visibleCharacters'] as int?) ??
            (message['text']?.toString().length ?? 0);
        narrationCaption.value = message['text']?.toString() ?? '';
        return;
      } else if (event == 'mic-signal') {
        micLevel = (message['level'] as num?)?.toDouble() ?? 0;
      } else if (event == 'transcript') {
        liveTranscript = message['text']?.toString() ?? '';
      } else if (event == 'auto-state') {
        automaticReading = message['enabled'] == true;
        if (message['state'] == 'starting') {
          automaticStarting = true;
        } else if (automaticReading || message['state'] == 'error') {
          automaticStarting = false;
        }
        automaticFeedback = message['message']?.toString() ?? '';
        final outcome = {
          'success': 'pass',
          'correction': 'correct',
          'uncertain': 'uncertain',
          'error': 'uncertain',
        }[message['state']];
        if (outcome != null) onLearningEvent?.call(outcome);
        automaticState = message['state']?.toString() ?? automaticState;
        if (message['sentence'] is String) {
          coachSentence = message['sentence'] as String;
        }
        if (message['words'] is List) {
          wordFeedback = (message['words'] as List)
              .whereType<Map>()
              .map((w) => Map<String, dynamic>.from(w))
              .toList();
        }
      } else if (event == 'capture') {
        captureState = message['state']?.toString() ?? 'idle';
        if (captureState == 'recording') speechFeedback = '正在听…';
        if (captureState == 'processing') speechFeedback = '正在处理你的回答…';
        if (captureState == 'error') {
          speechFeedback = message['message']?.toString() ?? '请再试一次';
        }
        if (captureState == 'done') {
          if (message['mode'] == 'recognize') {
            final text = message['text']?.toString().trim() ?? '';
            speechFeedback = text.isEmpty ? '这次没有听清，请再试一次。' : '听到：$text';
            if (adultCourse && text.isNotEmpty) {
              final heard = text
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z ]'), '')
                  .split(' ');
              speechFeedback = courseSpeechText.contains(' ')
                  ? '听到：$text。目标是：$courseSpeechText。请对照内容再练习，识别结果不等于整句发音评分。'
                  : heard.contains(word.id)
                  ? '听到了 ${word.id}，这次想起来了。可以继续，也可以再练。'
                  : '听到：$text。和目标词还不一致，可以再试或听提示。';
            }
          } else {
            final result = message['result'] as Map? ?? {};
            final score = (result['PronAccuracy'] as num?)?.toDouble();
            speechFeedback = score == null || score < 0
                ? '这次读音未能匹配，请听示范后再试。'
                : '本次发音参考：${score.toStringAsFixed(0)} 分';
          }
        }
      } else if (event == 'speech-error') {
        narrationCaption.value = '';
        playing = false;
        speechFeedback = message['message']?.toString() ?? '语音暂时不可用，请重试';
      } else if (event == 'speech-loading') {
        speechFeedback = '正在准备示范…';
      } else if (event == 'lesson-phase') {
        final phase = message['phase']?.toString();
        if (!const [
          'ready',
          'introduce',
          'demonstrate',
          'invite',
          'listen',
          'encourage',
          'phoneme',
          'meaning',
          'explain',
          'choice',
          'recall',
          'support',
          'success',
          'transfer',
          'finish',
        ].contains(phase)) {
          return;
        }
        lessonPhase = phase!;
        spokenWord = '';
        speechWordTimings = [];
        playing = message['speaking'] == true;
        selectedWord = '';
        speechFeedback = '';
        activeSound = message['symbol']?.toString() ?? '';
        emotionMode = false;
        if (courseMode) {
          if (message['checkpoint'] is Map) {
            courseCheckpoint = Map<String, dynamic>.from(
              message['checkpoint'] as Map,
            );
            coursePosition = (message['stageIndex'] as num?)?.toInt() ?? 0;
            courseTotal = (message['stageCount'] as num?)?.toInt() ?? 1;
            courseDisplay = message['display']?.toString() ?? '';
            courseSpeechText = message['speechText']?.toString() ?? '';
            courseSegments = [
              for (final o in message['segments'] as List? ?? [])
                Map<String, String>.from(o as Map),
            ];
            coursePicture = message['picture']?.toString() ?? '';
            courseChapter = message['chapter']?.toString() ?? '';
            final nextWord = lessonWords.indexWhere(
              (w) => w.id == message['word'],
            );
            if (nextWord >= 0) index = nextWord;
            _saveCourse();
          }
          courseText = message['text']?.toString() ?? '';
          final nextStep = message['step']?.toString() ?? '';
          final changedStep = courseStep != nextStep;
          courseStep = nextStep;
          if (changedStep) {
            onLearningEvent?.call(courseStep == 'summary' ? 'finish' : 'stage');
          }
          hideAnswer = message['hideAnswer'] == true;
          if (!hideAnswer && phase != 'phoneme') {
            expose(courseDisplay);
            expose(courseText.replaceAll(RegExp(r'/[^/]+/'), ''));
          }
          if (courseStep == 'summary') {
            unawaited(_saveVocabulary());
          }
          courseOptions = (message['options'] as List? ?? [])
              .whereType<Map>()
              .map(
                (o) => {
                  'id': o['id'].toString(),
                  'label': o['label'].toString(),
                },
              )
              .toList();
        }
      } else if (event == 'emotion') {
        final next = emotions.indexWhere((e) => e.id == message['emotion']);
        if (next < 0) return;
        emotionMode = true;
        emotionIndex = next;
      } else if (event == 'playing' || event == 'progress') {
        if (event == 'playing') {
          speechWordTimings = (message['wordTimings'] as List? ?? [])
              .whereType<Map>()
              .toList();
        }
        if (event == 'playing' && message['text'] is String) {
          expose(message['text'] as String);
        }
        if (speechFeedback == '正在准备示范…') speechFeedback = '';
        final isSpeaking = event == 'playing' || message['speaking'] != false;
        final previousWord = spokenWord;
        spokenWord = '';
        if (isSpeaking) {
          final at = (message['time'] as num?)?.toDouble() ?? 0;
          for (final w in speechWordTimings) {
            if (at >= (w['start'] as num) && at <= (w['end'] as num)) {
              spokenWord = w['word'].toString();
              break;
            }
          }
        }
        final stateChanged =
            playing != isSpeaking ||
            spokenWord != previousWord ||
            iteration != ((message['iteration'] as num?)?.toInt() ?? 1);
        playing = isSpeaking;
        progress = ((message['progress'] as num?)?.toDouble() ?? 0).clamp(0, 1);
        level = (message['level'] as num?)?.toDouble() ?? 0;
        iteration = (message['iteration'] as num?)?.toInt() ?? 1;
        viseme = message['viseme']?.toString() ?? '';
        playbackTick.value++;
        if (!stateChanged) return;
      } else if (event == 'ended' || event == 'stopped') {
        narrationCaption.value = '';
        playing = false;
        progress = event == 'ended' ? 1 : 0;
        level = 0;
        viseme = '';
        activeSound = '';
      }
    }
    notifyListeners();
  }

  void select(int value) {
    stop();
    emotionMode = false;
    index = value.clamp(0, lessonWords.length - 1);
    expose(word.id);
    progress = 0;
    notifyListeners();
    if (ready) play(reason: 'next');
  }

  void step(int delta) {
    if (adultCourse) return;
    if (emotionMode) {
      playEmotion((emotionIndex + delta) % emotions.length);
    } else {
      select((index + delta) % lessonWords.length);
    }
  }

  void play({String reason = 'start'}) {
    if (!ready || error != null) return;
    if (courseMode) {
      playCourse(style: courseStyle);
      return;
    }
    if (emotionMode) {
      playEmotion(emotionIndex);
      return;
    }
    session++;
    playing = true;
    progress = 0;
    iteration = 1;
    lessonPhase = 'demonstrate';
    activeSound = '';
    _send?.call({
      'type': 'play',
      'word': word.id,
      'rate': rate,
      'repeat': repeating ? 3 : 1,
      'session': session,
      'reason': reason,
    });
    notifyListeners();
  }

  void playWord() {
    if (!ready || error != null) return;
    if (adultCourse) {
      previewCourse(word.id);
      return;
    }
    stop();
    emotionMode = false;
    play();
  }

  void playPerformance() {
    if (!ready || error != null) return;
    stop();
    emotionMode = false;
    index = 0;
    closeUp = false;
    _send?.call({'type': 'focus', 'closeUp': false});
    session++;
    playing = true;
    iteration = 1;
    _send?.call({'type': 'performance', 'session': session});
    notifyListeners();
  }

  void playEmotion(int value, {bool all = false}) {
    if (!ready || error != null || value < 0 || value >= emotions.length) {
      return;
    }
    stop();
    emotionMode = true;
    emotionReel = all;
    emotionIndex = value;
    closeUp = false;
    _send?.call({'type': 'focus', 'closeUp': false});
    session++;
    playing = true;
    iteration = 1;
    _send?.call({
      'type': 'emotion',
      'emotion': emotion.id,
      'all': all,
      'session': session,
    });
    notifyListeners();
  }

  void stop() {
    narrationCaption.value = '';
    vocabulary.inCourse = false;
    automaticReading = automaticStarting = false;
    coursePaused = false;
    captureState = 'idle';
    speechFeedback = '';
    session++;
    playing = false;
    progress = 0;
    level = 0;
    viseme = '';
    lessonPhase = 'ready';
    activeSound = '';
    courseMode = false;
    hideAnswer = false;
    courseText = '';
    courseStep = '';
    courseOptions = [];
    _send?.call({'type': 'stop', 'session': session});
  }

  void replayLesson() {
    if (adultCourse) {
      if (coursePaused) {
        playCourse();
        return;
      }
      _send?.call({'type': 'course-replay', 'session': session});
      return;
    }
    if (courseMode) {
      if (courseOptions.any((o) => o['id'] == 'help')) {
        respondToCourse('help');
      } else {
        playCourse(style: courseStyle);
      }
      return;
    }
    if (lessonPhase == 'phoneme') {
      playPhoneme(activeSound);
    } else if (lessonPhase == 'meaning') {
      playMeaning();
    } else {
      play(reason: 'retry');
    }
  }

  void playPhoneme(String symbol) {
    if (!word.sounds.contains(symbol) || ['əl', 'əʊ'].contains(symbol)) return;
    _playPronunciation('phoneme', symbol);
  }

  void playMeaning() => _playPronunciation('meaning', '');

  void _playPronunciation(String kind, String symbol) {
    if (!ready || error != null) return;
    stop();
    emotionMode = false;
    lessonPhase = kind;
    activeSound = symbol;
    playing = true;
    iteration = 1;
    _send?.call({
      'type': 'pronunciation',
      'kind': kind,
      'symbol': symbol,
      'word': word.id,
      'session': session,
    });
    notifyListeners();
  }

  void completeAttempt() {
    if (!awaitingResponse) return;
    if (captureState != 'idle') _send?.call({'type': 'capture-cancel'});
    captureState = 'idle';
    lessonPhase = 'encourage';
    _send?.call({'type': 'lesson-response', 'session': session});
    notifyListeners();
  }

  void playCourse({
    String style = 'adult',
    bool restart = false,
    bool skip = false,
  }) {
    if (!ready || error != null || selectingCourse) return;
    if (!const [
      'adult',
      'child46',
      'child79',
      'child1012',
      'correction',
    ].contains(style)) {
      return;
    }
    stop();
    coachSentence = '';
    wordFeedback = [];
    liveTranscript = '';
    automaticState = 'starting';
    automaticStarting = true;
    if (restart) {
      courseCheckpoint = null;
      _closingIndex =
          (_closingIndex +
              1 +
              math.Random().nextInt(closingCheers.length - 1)) %
          closingCheers.length;
    }
    if (style == 'adult') {
      vocabulary.begin(restart: restart || courseCheckpoint == null);
      unawaited(_saveVocabulary());
    }
    coursePaused = false;
    courseMode = true;
    courseStyle = style;
    onLearningEvent?.call('start', {'restart': restart});
    emotionMode = false;
    index = 0;
    playing = true;
    iteration = 1;
    lessonPhase = 'introduce';
    courseText = '先听声音，再试着读。';
    _send?.call({
      'type': 'course',
      'courseId': courseId,
      'skip': skip,
      'style': style,
      'rate': rate,
      'session': session,
      if (style == 'adult') 'checkpoint': courseCheckpoint,
    });
    notifyListeners();
  }

  void respondToCourse(String action) {
    if (coursePaused) return;
    if (!courseMode || !courseOptions.any((o) => o['id'] == action)) return;
    if (captureState != 'idle') _send?.call({'type': 'capture-cancel'});
    captureState = 'idle';
    courseOptions = [];
    _send?.call({
      'type': 'lesson-response',
      'action': action,
      'session': session,
    });
    notifyListeners();
  }

  void setRate(double value) {
    final resume = playing;
    final wasCourse = courseMode;
    stop();
    rate = value;
    if (resume) {
      if (wasCourse) {
        playCourse(style: courseStyle);
      } else {
        play(reason: 'retry');
      }
    } else {
      notifyListeners();
    }
  }

  void toggleRepeat() {
    repeating = !repeating;
    if (playing) {
      play();
    } else {
      notifyListeners();
    }
  }

  void toggleFocus() {
    closeUp = !closeUp;
    _send?.call({'type': 'focus', 'closeUp': closeUp});
    notifyListeners();
  }

  void toggleCapture() {
    if (!canCapture || processingSpeech) return;
    if (capturing) {
      captureState = 'processing';
      _send?.call({'type': 'capture-stop', 'session': session});
    } else {
      captureState = 'starting';
      _send?.call({'type': 'capture-start', 'session': session});
    }
    notifyListeners();
  }

  void retry() {
    error = null;
    ready = false;
    _send?.call({'type': 'retry'});
    notifyListeners();
  }

  @override
  void dispose() {
    guidedCelebration.dispose();
    studioTimeMode.dispose();
    _disposed = true;
    _send?.call({'type': 'stop'});
    playbackTick.dispose();
    narrationCaption.dispose();
    narrationCharacters.dispose();
    resourceTick.dispose();
    super.dispose();
  }
}
