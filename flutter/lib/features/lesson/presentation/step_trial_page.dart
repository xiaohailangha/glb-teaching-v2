import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/avatar/avatar_view.dart';
import '../../../core/avatar/scene/step_audio.dart';
import '../../../core/avatar/scene/teaching_math.dart';
import '../../../core/avatar/scene/trial_motion.dart';
import '../../../core/avatar/scene/trial_spatial_view.dart';
import '../../auth/auth_api.dart';
import '../../settings/application/app_settings.dart';
import '../../settings/presentation/settings_panel.dart';
import '../application/learning_sync.dart';
import '../application/lesson_controller.dart';
import '../application/lesson_session.dart';
import '../application/trial_classroom_effects.dart';
import '../application/trial_wake_listener.dart';
import '../application/trial_memory.dart';
import '../application/trial_voice_capsule.dart';
import 'weather_atmosphere.dart';
import '../application/leo_classroom_address.dart';
import '../application/trial_address_cache.dart';
import '../application/trial_feedback_deck.dart';
import '../application/step_asset_reader.dart';
import '../application/step_player.dart';
import '../application/trial_feedback_bank.dart';
import '../application/trial_atmosphere.dart';
import 'guided_model_answer_text.dart' show GuidedModelAnswerText;
import 'ipa_text.dart';
import 'landscape_classroom.dart';
import 'learning_text.dart';
import 'lesson_layout.dart';
import 'lesson_navigation.dart';
import 'live_speech_caption.dart';
import 'teaching_engine_panel.dart';
import 'trial_presentation.dart';

/// Independently built trial surface; it never creates LearningSync or writes
/// course activity. The AuthGate keeps ownership of the existing live avatar.
class StepTrialPage extends StatefulWidget {
  const StepTrialPage({
    super.key,
    this.sharedController,
    this.account,
    required this.auth,
    this.onLeave,
    this.root,
    this.assetReader,
    this.snowfallPaused,
    this.weather,
    this.spatialView,
    this.classroomEffects,
    this.welcomeCaptureFactory,
  });
  final LessonController? sharedController;
  final LearnerAccount? account;
  final AuthApi auth;
  final Future<void> Function()? onLeave;
  final Uri? root;
  final StepAssetReader? assetReader;
  final ValueNotifier<bool>? snowfallPaused;
  final TrialWeather? weather;
  final TrialClassroomEffects? classroomEffects;
  final TrialSpatialView? spatialView;
  final TrialWakeCapture Function(TrialWakeListener)? welcomeCaptureFactory;
  @override
  State<StepTrialPage> createState() => _StepTrialPageState();
}

class _StepTrialPageState extends State<StepTrialPage>
    with WidgetsBindingObserver {
  static const accent = Color(0xFFBDE5DD);
  late final _spatial = widget.spatialView ?? TrialSpatialView();
  late final _settings = AppSettings(
    requestSpatialPermission: _spatial.requestPermission,
    requestInitialSpatialPermission: () =>
        _spatial.requestPermission(once: true),
  );
  bool _reduceSpatialMotion = false;
  final _motions = MotionDeck();
  late final _avatar = widget.sharedController ?? LessonController();
  late final _root =
      widget.root ??
      widget.auth.origin.resolve(
        const String.fromEnvironment(
          'SNOW_STEP_ROOT',
          defaultValue: '/content/',
        ),
      );
  late final _assetReader =
      widget.assetReader ??
      RemoteStepAssetReader(_root, client: widget.auth.client);
  late final _feedbackBank = TrialFeedbackBank(_assetReader);
  StepAudioPlayer? _effectPreloader;
  List<Map<String, dynamic>>? _catalog;
  Map? _feedbackDescriptor;
  Future<void>? _feedbackRequest;
  final _catalogView = ValueNotifier((loading: false, error: '', loaded: 0));
  Map<String, dynamic> _openRetryPools = const {};
  TrialFeedbackDeck? _openRetryDeck;
  final _lessons = <String, Map<String, dynamic>>{};
  final _lessonHashes = <String, String>{};
  String _globalMaintenanceMessage = '';
  DateTime? _catalogLoadedAt;
  TrialFeedbackDeck _addressDeck = TrialFeedbackDeck({});
  late TrialAddressCache _addressCache = TrialAddressCache(widget.auth);
  Future<void>? _addressRequest;
  Timer? _addressPoll;
  Completer<void>? _addressWait;
  bool _addressesComplete = false;
  var _leoAddress = LeoClassroomAddress(trialMode: true);
  LessonSession? _session;
  LearningSync? _learningSync;
  Map<String, Map<String, dynamic>> _courseProgress = const {};
  bool _overlay = false;
  bool _snowPortrait = false, _snowBackground = false;
  late final _snowPaused = widget.snowfallPaused ?? ValueNotifier<bool>(false);
  late final _classroomEffects =
      widget.classroomEffects ?? TrialClassroomEffects();
  late final _weather = widget.weather ?? TrialWeather(widget.auth);
  String? _renderSettings;
  bool _wakeHintClaimed = false;
  bool _wakePreferencesLoaded = false;
  bool get _manualWake => kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _canWakeOnWelcome =>
      _session == null &&
      _wakePreferencesLoaded &&
      _settings.wakeLeo &&
      !_overlay &&
      !_snowPortrait &&
      !_snowBackground;
  TrialWakeCapture? _welcomeWake;
  Future<void> _welcomeReleased = Future<void>.value();
  StepAudioPlayer? _welcomeVoice;
  double Function()? _welcomeMouthClock;

  void _syncWelcomeWake() {
    if (!_canWakeOnWelcome) {
      unawaited(_stopWelcomeWake());
    } else if (!_manualWake) {
      _startWelcomeWake();
    }
  }

  TrialWakeCapture? _startWelcomeWake() {
    final factory = widget.welcomeCaptureFactory;
    if ((!kIsWeb && factory == null) || !_canWakeOnWelcome) return null;
    final existing = _welcomeWake;
    if (existing != null) return existing;
    late final TrialWakeCapture capture;
    final listener = TrialWakeListener(
      origin: widget.auth.origin,
      client: widget.auth.client,
      manualOnly: _manualWake,
      onEgg: (egg) => _applyWelcomeEgg(capture, egg),
    );
    _welcomeWake = capture =
        factory?.call(listener) ?? TrialWakeCapture(listener);
    unawaited(
      _welcomeReleased.then((_) async {
        if (mounted && identical(_welcomeWake, capture)) await capture.start();
      }),
    );
    return capture;
  }

  void _beginWelcomeWakeHold() {
    if (_startWelcomeWake()?.listener.beginHold() != true) return;
    _avatar.trialReact('listening', motion: _motions.next(MotionMoment.listen));
  }

  void _endWelcomeWakeHold({required bool submit}) =>
      _welcomeWake?.listener.endHold(submit: submit && _canWakeOnWelcome);

  Future<void> _stopWelcomeWake() {
    final capture = _welcomeWake;
    final voice = _welcomeVoice;
    _welcomeWake = null;
    _welcomeVoice = null;
    _clearWelcomeMouth();
    if (capture == null && voice == null) return _welcomeReleased;
    return _welcomeReleased = Future.wait<void>([
      _welcomeReleased,
      if (capture != null) capture.release(),
      if (voice != null) voice.dispose(),
    ]).then<void>((_) {}, onError: (Object _) {});
  }

  void _clearWelcomeMouth() {
    final clock = _welcomeMouthClock;
    _welcomeMouthClock = null;
    if (clock != null && identical(_avatar.guidedTrackClock, clock)) {
      _avatar.guidedTrackClock = null;
      _avatar.setCurriculumPhase('listen');
    }
  }

  void _applyWelcomeEgg(TrialWakeCapture capture, String egg) {
    if (!mounted || !_canWakeOnWelcome || _welcomeWake != capture) return;
    final mode = TrialWeather.modeForEasterEgg(egg);
    if (mode == null) return;
    if (mode == WeatherAtmosphereMode.snow) {
      _weather.activateSnow();
    } else {
      _weather.activateAtmosphere(mode);
    }
    _avatar.trialReact(
      'atmospheric-surprise',
      motion: TrialMotion.atmosphericSurprise,
    );
    unawaited(
      _playWelcomeEgg(capture, switch (mode) {
        WeatherAtmosphereMode.snow => 'snowEasterEgg',
        WeatherAtmosphereMode.meteor => 'wishEasterEgg',
        _ => TrialFeedbackBank.romanticCategory,
      }),
    );
  }

  Future<void> _playWelcomeEgg(
    TrialWakeCapture capture,
    String category,
  ) async {
    if (_welcomeVoice != null) return;
    final listener = capture.listener;
    bool current() => mounted && _canWakeOnWelcome && _welcomeWake == capture;
    StepAudioPlayer? player;
    listener.setTeacherPlaying(true);
    try {
      await _feedbackBank
          .ensureCategory(category)
          ?.timeout(const Duration(milliseconds: 1200));
      if (!current()) return;
      final choice = _feedbackBank.deck?.reserve(category);
      final audio = choice?.clip['audio'];
      if (choice == null || audio is! Map) return;
      final hash = audio['sha256'] as String;
      final voice = player = _welcomeVoice = StepAudioPlayer()
        ..useDuplexSession();
      await voice
          .setFeedbackMedia(hash, () => _feedbackBank.read(audio), current)
          .timeout(const Duration(milliseconds: 1200));
      if (!current()) return;
      final playback = voice.playBound(hash, 0);
      if (await playback.started && current()) {
        choice.commit();
        double clock() => voice.position.inMicroseconds / 1e6;
        _welcomeMouthClock = _avatar.guidedTrackClock = clock;
        _avatar.guidedMouthCues = MouthCue.fromJson(choice.clip['visemes']);
        _avatar.setCurriculumPhase('demonstrate');
      }
      await playback.done;
    } catch (_) {
      // Voice feedback is optional. The atmosphere is already active.
    } finally {
      if (current()) _clearWelcomeMouth();
      await player?.dispose();
      if (identical(_welcomeVoice, player)) _welcomeVoice = null;
      listener.setTeacherPlaying(false);
    }
  }

  Future<void> _showWakeHintOnce() async {
    if (!_wakePreferencesLoaded ||
        _wakeHintClaimed ||
        !_settings.wakeLeo ||
        _overlay)
      return;
    _wakeHintClaimed = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('lesson.wakeLeoHintShown') == true) return;
      if (!mounted || !_settings.wakeLeo || _overlay) {
        _wakeHintClaimed = false;
        return;
      }
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            _manualWake ? '长按 Leo 身旁的空白处，说「Leo，我想看雪」试试。' : '说「Leo，我想看雪」试试。',
          ),
        ),
      );
      if (messenger != null)
        await prefs.setBool('lesson.wakeLeoHintShown', true);
    } catch (_) {
      _wakeHintClaimed = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _avatar.setRenderIdle(true);
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _snowBackground =
        lifecycle != null && lifecycle != AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncSnow();
    });
    _spatial.onUnavailable = _spatialUnavailable;
    _settings.addListener(_applySettings);
    _weather.start();
    _bindLearningSync();
    unawaited(_settingsReady);
    unawaited(_loadCatalog());
  }

  void _bindLearningSync() {
    _learningSync?.dispose();
    _learningSync = null;
    _courseProgress = const {};
    final accountId = widget.account?.id.trim() ?? '';
    if (accountId.isEmpty) return;
    final sync = _learningSync = LearningSync.forAccount(
      accountId,
      api: widget.auth,
      controller: _avatar,
    );
    unawaited(sync.start());
    unawaited(_refreshLearnerProgress());
  }

  void _syncLearningActivity() {
    final session = _session;
    final active =
        session != null &&
        session.phase != LessonPhase.complete &&
        !_overlay &&
        !_snowBackground &&
        !_snowPortrait;
    _learningSync?.updateClassroomState(
      active: active,
      courseId: session?.courseId ?? '',
    );
  }

  Future<void> _refreshLearnerProgress() async {
    final accountId = widget.account?.id.trim() ?? '';
    if (!mounted || accountId.isEmpty) return;
    try {
      final result = await widget.auth.request('learning/progress');
      if (!mounted || widget.account?.id != accountId) return;
      final courses = (result['courses'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item));
      setState(() {
        _courseProgress = {
          for (final row in courses)
            if (row['course'] is String) row['course'] as String: row,
        };
      });
    } catch (_) {
      // Progress decoration is optional and never blocks classroom usage.
    }
  }

  late final _settingsReady = _settings.load().whenComplete(() {
    if (!mounted) return;
    _wakePreferencesLoaded = true;
    _session?.setWakeEnabled(_settings.wakeLeo);
    unawaited(_settings.requestSpatialOnEntry());
    _syncWelcomeWake();
    unawaited(_showWakeHintOnce());
  });

  void _showCatalog({required bool loading, String error = ''}) {
    if (!mounted) return;
    setState(() {
      _catalogView.value = (
        loading: loading,
        error: error,
        loaded: _lessons.length,
      );
    });
  }

  bool _isPublishedEntry(Map<String, dynamic> entry) =>
      entry['status'] != 'maintenance' &&
      entry['url'] is String &&
      entry['sha256'] is String;

  Future<void> _loadCatalog({bool refreshIndex = false}) async {
    if (!mounted || _catalogView.value.loading) return;
    _showCatalog(loading: true);
    var error = '';
    try {
      if (_catalog == null || refreshIndex) {
        final index = jsonDecode(
          utf8.decode(await _assetReader.read('index.json')),
        ) as Map;
        if (!mounted) return;
        if (index['schema'] != 'snow-speaks.step-catalog/1' ||
            index['lessons'] is! List) {
          throw const FormatException();
        }
        final entries = (index['lessons'] as List)
            .map((entry) => Map<String, dynamic>.from(entry as Map))
            .toList();
        final ids = entries
            .map((entry) => entry['id'])
            .whereType<String>()
            .toSet();
        if (entries.length > 1000 || entries.length != ids.length) {
          throw const FormatException();
        }
        final gm = index['globalMaintenance'];
        final gmEnabled = gm is Map && gm['enabled'] == true;
        final gmText = gm is Map ? (gm['message'] as String?)?.trim() : null;
        _globalMaintenanceMessage = gmEnabled
            ? (gmText != null && gmText.isNotEmpty
                  ? gmText
                  : '课堂正在进行课程升级维护，请稍后再来练习。')
            : '';
        final nextPublishedHashes = <String, String>{
          for (final entry in entries.where(_isPublishedEntry))
            entry['id'] as String: entry['sha256'] as String,
        };
        _lessons.removeWhere(
          (id, _) =>
              !nextPublishedHashes.containsKey(id) ||
              (_lessonHashes.containsKey(id) &&
                  _lessonHashes[id] != nextPublishedHashes[id]),
        );
        _lessonHashes.removeWhere((id, _) => !_lessons.containsKey(id));
        if (index['openRetryFeedback'] is Map) {
          _openRetryPools = Map<String, dynamic>.from(
            index['openRetryFeedback'] as Map,
          );
          _openRetryDeck ??= TrialFeedbackDeck(_openRetryPools);
        } else {
          _openRetryDeck ??= TrialFeedbackDeck(_openRetryPools);
        }
        _catalog = entries;
        _catalogLoadedAt = DateTime.now();
        final descriptor = index['feedbackPools'];
        if (descriptor is Map) _feedbackDescriptor = descriptor;
      }
      _ensureFeedback();
      await _settingsReady;
      if (!mounted) return;
      final publishedEntries = _catalog!.where(_isPublishedEntry).toList();
      await Future.wait(
        publishedEntries
            .where((entry) => !_lessons.containsKey(entry['id']))
            .map(_loadCourse),
      );
      if (_lessons.length < publishedEntries.length) {
        error = _lessons.isEmpty ? '课程暂时未能加载。' : '部分课程暂时未能加载。';
      }
    } catch (_) {
      error = '课程暂时未能加载。';
    } finally {
      _showCatalog(loading: false, error: error);
    }
  }

  Future<void> _loadCourse(Map<String, dynamic> entry) async {
    try {
      final source = entry['url'] as String, hash = entry['sha256'] as String;
      final url = _root.resolve(source);
      if (url.origin != _root.origin ||
          !url.path.startsWith(_root.path) ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
        throw const FormatException();
      }
      final lesson = entry['bytes'] is int
          ? LessonSession.decode(await _assetReader.verified(entry), hash)
          : await LessonSession.load(widget.auth, url, hash: hash);
      final id = entry['id'] as String;
      if (!mounted || lesson['id'] != id) return;
      _lessons[id] = lesson;
      _lessonHashes[id] = hash;
      _showCatalog(loading: true);
      _prefetchAddress();
    } catch (_) {
      // The remaining course manifests can still complete independently.
    }
  }

  void _ensureFeedback() {
    final descriptor = _feedbackDescriptor;
    if (!mounted ||
        descriptor == null ||
        _feedbackBank.deck != null ||
        _feedbackRequest != null) {
      return;
    }
    _feedbackRequest = _feedbackBank
        .load(descriptor)
        .then((_) {
          if (!mounted) return;
          if (_feedbackBank.effects.isNotEmpty) {
            final preloader = _effectPreloader ??= StepAudioPlayer();
            unawaited(StepPlayer.warmEffects(preloader, _feedbackBank));
          }
          _session?.warmFeedback();
        })
        .catchError((Object _) {
          // Selection and retry are independent opportunities to recover.
        })
        .whenComplete(() {
          _feedbackRequest = null;
        });
  }

  String? get _addressLesson => _lessons.keys.firstOrNull;

  void _prefetchAddress() {
    final account = widget.account, id = _addressLesson;
    if (!mounted ||
        account == null ||
        account.nickname.trim().isEmpty ||
        id == null ||
        _addressesComplete ||
        _addressRequest != null)
      return;
    final cache = _addressCache;
    _addressRequest = _loadAddress(id, cache).whenComplete(() {
      if (identical(cache, _addressCache)) _addressRequest = null;
    });
  }

  Future<void> _loadAddress(String id, TrialAddressCache cache) async {
    bool current() => mounted && identical(cache, _addressCache);
    for (var attempt = 0; attempt < 30 && current(); attempt++) {
      try {
        final response = await widget.auth.client
            .post(
              widget.auth.origin.resolve('/api/auth/guided/address-prefetch'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'lessonId': id}),
            )
            .timeout(const Duration(seconds: 4));
        if (!current() || response.statusCode == 401) return;
        if (response.statusCode == 200) {
          final pack = jsonDecode(response.body) as Map<String, dynamic>;
          if (pack['schema'] != 'snow-speaks.step-address/1' ||
              pack['lessonId'] != id ||
              pack['clips'] is! Map)
            return;
          cache.remember(id, pack);
          await cache.prefetch(id, mayLoad: current);
          if (!current()) return;
          _session?.warmAddresses();
          if (pack['complete'] != false) {
            final completeCount = (pack['clips'] as Map).values.fold<int>(
              0,
              (total, clips) => total + (clips as List).length,
            );
            final ready = cache.ready(id)?['clips'] as Map?;
            _addressesComplete =
                completeCount == 0 ||
                ready?.values.fold<int>(
                      0,
                      (sum, group) => sum + (group as List).length,
                    ) ==
                    completeCount;
            if (_addressesComplete) return;
          }
        }
      } catch (_) {
        if (!current()) return;
      }
      if (!current()) return;
      final wait = _addressWait = Completer<void>();
      _addressPoll = Timer(
        Duration(milliseconds: attempt < 4 ? 500 : 1500),
        wait.complete,
      );
      await wait.future;
    }
  }

  void _cancelAddressWait() {
    _addressPoll?.cancel();
    final wait = _addressWait;
    if (wait != null && !wait.isCompleted) wait.complete();
    _addressPoll = null;
    _addressWait = null;
  }

  @override
  void didUpdateWidget(covariant StepTrialPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account?.id != widget.account?.id) {
      final old = _session;
      old?.removeListener(_syncLearningActivity);
      old?.dispose();
      if (old != null) {
        _welcomeReleased = old.released;
        _snowPortrait = false;
      }
      _session = null;
      _bindLearningSync();
      _syncSnow();
      _leoAddress = LeoClassroomAddress(trialMode: true);
    }
    if (oldWidget.account?.nickname != widget.account?.nickname ||
        oldWidget.account?.id != widget.account?.id) {
      _cancelAddressWait();
      _addressCache.dispose();
      _addressCache = TrialAddressCache(widget.auth);
      _addressDeck = TrialFeedbackDeck({});
      _addressRequest = null;
      _addressesComplete = false;
      _prefetchAddress();
    }
  }

  late final _trialMemory = TrialMemory();

  int _resolveStartIndex(
    Map<String, dynamic> lesson, {
    int? explicitIndex,
    String? explicitStepId,
  }) {
    final steps = (lesson['steps'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (steps.isEmpty) return 0;
    if (explicitIndex != null) return explicitIndex.clamp(0, steps.length - 1);
    if (explicitStepId != null && explicitStepId.isNotEmpty) {
      final idx = steps.indexWhere((s) => s['id'] == explicitStepId);
      if (idx >= 0) return idx;
    }
    final courseId = lesson['id'] as String? ?? '';
    final saved = _courseProgress[courseId];
    if (saved != null && saved['completed'] != true) {
      final lastStep = saved['lastStep'] as String? ?? '';
      if (lastStep.isNotEmpty) {
        final idx = steps.indexWhere((s) => s['id'] == lastStep);
        if (idx > 0) return idx;
      }
    }
    return 0;
  }

  String? _courseStatusSubtitle(String courseId) {
    final saved = _courseProgress[courseId];
    if (saved == null) return null;
    final reviews = (saved['reviewSteps'] as List? ?? const []).length;
    final passedCount =
        (saved['passedSteps'] as List? ?? const []).length +
        (saved['supportedSteps'] as List? ?? const []).length;
    final completed = saved['completed'] == true;
    final parts = <String>[
      if (completed)
        '已完成'
      else if ((saved['resumeStepIndex'] as int? ?? 0) > 0)
        '上次学到第 ${(saved['resumeStepIndex'] as int) + 1} 步',
      if (passedCount > 0) '通过 $passedCount 题',
      if (reviews > 0) '$reviews 项待复习',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget? _courseSubtitleWidget(String courseId) {
    final text = _courseStatusSubtitle(courseId);
    if (text == null) return null;
    return Text(
      text,
      style: const TextStyle(color: Colors.white60, fontSize: 12),
    );
  }

  void _select(
    Map<String, dynamic> lesson, {
    int? initialStepIndex,
    String? initialStepId,
  }) {
    unawaited(_settings.requestSpatialOnEntry());
    _ensureFeedback();
    _prefetchAddress();
    final addressCache = _addressCache, addressLesson = _addressLesson;
    final release = _stopWelcomeWake();
    final old = _session;
    old?.removeListener(_syncLearningActivity);
    final courseId = lesson['id'] as String;
    final lessonVersion =
        (lesson['packageVersion'] as String?) ?? _lessonHashes[courseId] ?? '';
    final startIndex = _resolveStartIndex(
      lesson,
      explicitIndex: initialStepIndex,
      explicitStepId: initialStepId,
    );
    final next =
        LessonSession(
          avatar: _avatar,
          api: widget.auth,
          root: _root,
          lesson: lesson,
          initialStepIndex: startIndex,
          onStepEntered: (stepId, {required initial}) {
            if (initial) {
              _learningSync?.courseStarted(courseId, stepId, lessonVersion);
            } else {
              _learningSync?.stepEntered(courseId, stepId, lessonVersion);
            }
          },
          onStepSkipped: (stepId, mode) {
            _learningSync?.stepSkipped(courseId, stepId, lessonVersion, mode);
          },
          onCourseCompleted: () {
            final lastStep =
                ((lesson['steps'] as List?)?.lastOrNull as Map?)?['id']
                    as String? ??
                'complete';
            _learningSync?.courseFinished(courseId, lastStep, lessonVersion);
            _syncLearningActivity();
            unawaited(_refreshLearnerProgress());
          },
          onPracticeSettled: () {
            unawaited(_refreshLearnerProgress());
          },
          feedbackBank: _feedbackBank,
          motionDeck: _motions,
          classroomEffects: _classroomEffects,
          memory: _trialMemory,
          previewReunion: TrialMemory.preview(Uri.base),
          previewGreeting: TrialMemory.greetingPreview(Uri.base),
          voiceCapsule: TrialVoiceCapsule(widget.account?.id),
          previewCapsule: TrialVoiceCapsule.preview(Uri.base),
          inSnow: () => _weather.value == WeatherAtmosphereMode.snow,
          onSnowEasterEgg: _weather.activateSnow,
          onAtmosphereEasterEgg: _weather.activateAtmosphere,
          wakeEnabled: _wakePreferencesLoaded && _settings.wakeLeo,
          manualWake: _manualWake,
          addressDeck: _addressDeck,
          readyAddresses: addressLesson == null
              ? null
              : () => addressCache.ready(addressLesson),

          nickname: widget.account?.nickname ?? '',
          leoAddress: _leoAddress,
          openRetryPools: _openRetryPools,
          openRetryDeck: _openRetryDeck,
        )..setFeedbackPreferences(
          soundEffects: _settings.soundEffects,
          haptics: _settings.haptics,
        );
    next.addListener(_syncLearningActivity);
    setState(() => _session = next);
    _syncLearningActivity();
    unawaited(_showWakeHintOnce());
    old?.dispose();
    // start() unlocks audio synchronously inside this course selection gesture.
    unawaited(
      next
          .start(afterRelease: old?.released ?? release)
          .catchError((Object _) {}),
    );
  }

  Future<void> _withOverlay(
    Future<void> Function() show, {
    required String reason,
  }) async {
    if (_overlay) return;
    final current = _session;
    _overlay = true;
    _syncSnow();
    current?.pauseForOverlay(reason: reason);
    try {
      await show();
    } finally {
      _overlay = false;
      if (mounted) _syncSnow();
      if (mounted && identical(current, _session)) {
        current?.resumeFromOverlay(reason: reason);
        unawaited(_showWakeHintOnce());
      }
    }
  }

  Future<void> _courses() => _withOverlay(() async {
    _prefetchAddress();
    unawaited(
      (_learningSync?.flush() ?? Future<void>.value()).whenComplete(
        _refreshLearnerProgress,
      ),
    );
    final loadedAt = _catalogLoadedAt;
    if (loadedAt != null &&
        DateTime.now().difference(loadedAt) > const Duration(seconds: 5)) {
      unawaited(_loadCatalog(refreshIndex: true));
    }
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => ValueListenableBuilder(
          valueListenable: _catalogView,
          builder: (_, catalog, _) => Dialog(
            backgroundColor: const Color(0xFF484A49),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '课程',
                            style: TextStyle(color: Colors.white, fontSize: 22),
                          ),
                        ),
                        IconButton(
                          tooltip: '刷新课程',
                          onPressed: catalog.loading
                              ? null
                              : () => _loadCatalog(refreshIndex: true),
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Colors.white70,
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.close, color: Colors.white70),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_globalMaintenanceMessage.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _globalMaintenanceMessage,
                          style: const TextStyle(color: Color(0xFFEEE3AA)),
                        ),
                      ),
                    if (catalog.loading)
                      const Text(
                        '课程正在准备…',
                        style: TextStyle(color: Colors.white70),
                      ),
                    if (catalog.error.isNotEmpty) _catalogRetry(catalog.error),
                    if (!catalog.loading &&
                        catalog.error.isEmpty &&
                        _globalMaintenanceMessage.isEmpty &&
                        (_catalog?.isEmpty ?? true))
                      const Text(
                        '当前暂无开放课程。',
                        style: TextStyle(color: Colors.white70),
                      ),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            for (final entry
                                in _catalog ?? const <Map<String, dynamic>>[])
                              if (entry['status'] == 'maintenance')
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  enabled: false,
                                  title: Text(
                                    entry['title'] as String? ??
                                        entry['id'] as String? ??
                                        '',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                    ),
                                  ),
                                  subtitle: Text(
                                    ((entry['maintenanceMessage'] as String?)
                                                ?.trim()
                                                .isNotEmpty ==
                                            true)
                                        ? (entry['maintenanceMessage']
                                                  as String)
                                              .trim()
                                        : '课程正在升级维护，请稍后再来。',
                                    style: const TextStyle(
                                      color: Color(0xFFEEE3AA),
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: const Text(
                                    '维护中',
                                    style: TextStyle(
                                      color: Color(0xFFEEE3AA),
                                      fontSize: 12,
                                    ),
                                  ),
                                )
                              else if (_lessons.containsKey(entry['id']))
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  selected: _session?.courseId == entry['id'],
                                  selectedColor: accent,
                                  textColor: Colors.white,
                                  title: Text(entry['title'] as String),
                                  subtitle: _courseSubtitleWidget(
                                    entry['id'] as String,
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if ((_courseProgress[entry['id']]?['completed'] !=
                                              true) &&
                                          ((_courseProgress[entry['id']]?['resumeStepIndex']
                                                      as int?) ??
                                                  0) >
                                              0)
                                        TextButton(
                                          onPressed: () {
                                            final lesson =
                                                _lessons[entry['id']];
                                            if (lesson == null) return;
                                            Navigator.pop(dialogContext);
                                            _select(
                                              lesson,
                                              initialStepIndex: 0,
                                            );
                                          },
                                          child: const Text(
                                            '重头学',
                                            style: TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      if (_session?.courseId == entry['id'])
                                        const Icon(Icons.check, color: accent),
                                    ],
                                  ),
                                  onTap: () {
                                    final lesson = _lessons[entry['id']];
                                    if (lesson == null) return;
                                    Navigator.pop(dialogContext);
                                    _select(lesson);
                                  },
                                ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } finally {}
  }, reason: 'courses');

  Future<void> _showSettings() => _withOverlay(() async {
    await showLearningSettings(
      context,
      settings: _settings,
      showClassroomFeedback: true,
      lesson: _avatar,
      account: widget.account,
      onLeave: widget.onLeave,
      loadSummary: () async {
        await _learningSync?.flush();
        return await widget.auth.request('learning/summary');
      },
      onOpenReviewItem: (courseId, stepId) {
        final lesson = _lessons[courseId];
        if (lesson == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _select(lesson, initialStepId: stepId);
        });
      },
    );
  }, reason: 'settings');

  void _applySettings() {
    _syncSpatial();
    _session?.setWakeEnabled(_wakePreferencesLoaded && _settings.wakeLeo);
    _syncWelcomeWake();
    unawaited(_showWakeHintOnce());
    _session?.setFeedbackPreferences(
      soundEffects: _settings.soundEffects,
      haptics: _settings.haptics,
    );
    final signature =
        '${_settings.preset}/${_settings.adaptive}/${_settings.studioTimeMode.name}';
    if (signature == _renderSettings) return;
    _renderSettings = signature;
    _avatar.setRenderSettings(_settings.command);
  }

  void _syncSnow() {
    _snowPaused.value = _overlay || _snowBackground || _snowPortrait;
    _syncSpatial();
    _syncWelcomeWake();
    _syncLearningActivity();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceSpatialMotion = MediaQuery.disableAnimationsOf(context);
    _syncSpatial();
  }

  void _syncSpatial() {
    _spatial.configure(
      enabled: _settings.spatialActive,
      paused:
          _overlay || _snowBackground || _snowPortrait || _reduceSpatialMotion,
    );
  }

  void _spatialUnavailable() {
    if (mounted) _settings.spatialSensorUnavailable();
  }

  void _resume() {
    if (mounted &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _session?.resumeFromOverlay(reason: 'background');
      if (MediaQuery.sizeOf(context).aspectRatio >= 1) {
        _session?.resumeFromOverlay(reason: 'portrait');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _snowBackground = state != AppLifecycleState.resumed;
    _syncSnow();
    if (state == AppLifecycleState.resumed) {
      _weather.refresh();
      _resume();
    } else {
      _session?.pauseForOverlay(reason: 'background', releaseCapture: true);
    }
  }

  Widget _actions() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '课程',
        onPressed: _courses,
        icon: const Icon(Icons.auto_stories_outlined, color: Colors.white70),
      ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: '设置',
        onPressed: _showSettings,
        icon: const Icon(Icons.settings_outlined, color: Colors.white70),
      ),
    ],
  );

  Widget _catalogRetry(String error) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(error, style: const TextStyle(color: Colors.white70)),
      TextButton(onPressed: () => _loadCatalog(), child: const Text('重试加载')),
    ],
  );

  Widget _body(LessonLayout layout) {
    final current = _session;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.sharedController == null)
          AvatarView(
            controller: _avatar,
            weatherMode: _weather,
            weatherPaused: _snowPaused,
            spatialView: _spatial,
            classroomEffects: _classroomEffects,
          ),
        if (current == null)
          Positioned.fromRect(
            rect: layout.reading,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'hello',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: LessonType(layout.reading.size).welcomeTitle,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_globalMaintenanceMessage.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      _globalMaintenanceMessage,
                      style: const TextStyle(
                        color: Color(0xFFEEE3AA),
                        fontSize: 15,
                      ),
                    ),
                  ],
                  if (_catalogView.value.error.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _catalogRetry(_catalogView.value.error),
                  ],
                ],
              ),
            ),
          ),
        if (current != null)
          StepTrialPanel(
            session: current,
            layout: layout,
            manualWake: _manualWake,
          ),
        if (current == null && _manualWake)
          Positioned.fromRect(
            rect: _wakeBlank(layout.reading, MediaQuery.sizeOf(context).width),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: _beginWelcomeWakeHold,
              onLongPressEnd: (_) => _endWelcomeWakeHold(submit: true),
              onLongPressCancel: () => _endWelcomeWakeHold(submit: false),
            ),
          ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 12,
          right: layout.margin,
          child: _actions(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = Scaffold(
      backgroundColor: Colors.transparent,
      body: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (_wakePreferencesLoaded &&
              _settings.spatialView &&
              !_settings.spatialActive) {
            unawaited(_settings.requestSpatialOnEntry());
          }
          if (!_manualWake) _syncWelcomeWake();
        },
        child: LayoutBuilder(
          builder: (context, box) => _body(
            LessonLayout(box.biggest, safe: MediaQuery.paddingOf(context)),
          ),
        ),
      ),
    );
    if (_session == null) return content;
    return LandscapeClassroom(
      onPortrait: () {
        _snowPortrait = true;
        _syncSnow();
        _session?.pauseForOverlay(reason: 'portrait');
      },
      onLandscape: () {
        _snowPortrait = false;
        _syncSnow();
        _resume();
      },
      child: content,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stopWelcomeWake());
    _learningSync?.dispose();
    _catalogView.dispose();
    _session?.removeListener(_syncLearningActivity);
    _session?.dispose();
    if (widget.classroomEffects == null) {
      _classroomEffects.dispose();
    } else {
      _classroomEffects.resetPresentation();
    }
    _cancelAddressWait();
    _addressCache.dispose();
    _settings.removeListener(_applySettings);
    _settings.dispose();
    _spatial.onUnavailable = null;
    if (widget.spatialView == null) {
      _spatial.dispose();
    } else {
      _spatial.configure(enabled: false, paused: true);
    }
    if (widget.snowfallPaused == null) _snowPaused.dispose();
    if (widget.weather == null) {
      _weather.dispose();
    } else {
      _weather.stop();
    }
    unawaited(_effectPreloader?.dispose());
    _feedbackBank.dispose();
    _assetReader.dispose();
    if (widget.sharedController == null) _avatar.dispose();
    super.dispose();
  }
}

Rect _wakeBlank(Rect lane, double width) =>
    Rect.fromLTRB(lane.right.clamp(0.0, width), lane.top, width, lane.bottom);

class _LeoCanvasGestures extends StatefulWidget {
  const _LeoCanvasGestures({
    required this.session,
    required this.avatar,
    required this.wakeBlank,
    required this.manualWake,
  });
  final LessonSession session;
  final Rect avatar;
  final Rect wakeBlank;
  final bool manualWake;

  @override
  State<_LeoCanvasGestures> createState() => _LeoCanvasGesturesState();
}

class _LeoCanvasGesturesState extends State<_LeoCanvasGestures> {
  final _pointers = <int>{};
  bool _pinched = false, _triedPinch = false, _longFired = false;
  bool _wakeHeld = false;
  Timer? _hold;
  Offset? _holdStart;
  Duration? _holdTimestamp;

  void _cancelHold({bool submitWake = false}) {
    if (_wakeHeld) widget.session.endWakeHold(submit: submitWake);
    _wakeHeld = false;
    _hold?.cancel();
    _hold = null;
    _holdStart = null;
    _holdTimestamp = null;
  }

  void _endPointer(PointerEvent event) {
    final started = _holdTimestamp;
    if (event is PointerUpEvent &&
        started != null &&
        !_pinched &&
        !_longFired &&
        event.timeStamp - started < const Duration(milliseconds: 250) &&
        widget.avatar.contains(event.localPosition)) {
      widget.session.pokeLeo(
        LeoPokeZone.forCanvasTap(
          event.localPosition.dy - widget.avatar.top,
          widget.avatar.height,
        ),
      );
    }
    _cancelHold(submitWake: event is PointerUpEvent && !_pinched);
    _pointers.remove(event.pointer);
  }

  @override
  void dispose() {
    _cancelHold();
    super.dispose();
  }

  double? _origin;

  @override
  void didUpdateWidget(_LeoCanvasGestures oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      if (_wakeHeld) oldWidget.session.endWakeHold(submit: false);
      _wakeHeld = false;
      _cancelHold();
      _pointers.clear();
      _pinched = _triedPinch = false;
      _origin = null;
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      if (_pointers.isEmpty) {
        _pinched = _triedPinch = _longFired = false;
        if (widget.avatar.contains(event.localPosition)) {
          _holdStart = event.localPosition;
          _holdTimestamp = event.timeStamp;
          _hold = Timer(const Duration(milliseconds: 800), () {
            _longFired = widget.session.startSlowDemo();
          });
        } else if (widget.manualWake &&
            widget.wakeBlank.contains(event.localPosition)) {
          _holdStart = event.localPosition;
          _hold = Timer(const Duration(milliseconds: 350), () {
            _wakeHeld = widget.session.beginWakeHold();
          });
        }
      } else {
        _cancelHold();
        _pinched = true;
      }
      _pointers.add(event.pointer);
    },
    onPointerMove: (event) {
      if (_holdStart case final start?
          when (event.localPosition - start).distanceSquared > 324) {
        _cancelHold();
      }
    },
    onPointerUp: _endPointer,
    onPointerCancel: _endPointer,
    child: Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.sizeOf(context).width * .55,
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.translucent,
            dragStartBehavior: DragStartBehavior.down,
            onScaleUpdate: (details) {
              if (details.pointerCount < 2 || _longFired) return;
              _pinched = true;
              if (!_triedPinch) {
                _triedPinch = true;
                _origin = widget.session.beginLeoPinch();
              }
              if (_origin case final start?)
                widget.session.scrubLeoPinch(start, details.scale);
            },
            onScaleEnd: (_) {
              if (_origin != null) widget.session.endLeoPinch();
              _origin = null;
            },
          ),
        ),
      ],
    ),
  );
}

class StepTrialPanel extends StatelessWidget {
  const StepTrialPanel({
    super.key,
    required this.session,
    required this.layout,
    this.manualWake = false,
  });
  final LessonSession session;
  final LessonLayout layout;
  final bool manualWake;

  @override
  Widget build(BuildContext context) {
    final lane = layout.reading, type = LessonType(layout.reading.size);
    final control = LessonLayout.controlSize(MediaQuery.sizeOf(context));
    final compact = MediaQuery.sizeOf(context).height < 440;
    final footerTop = math.max(
      0.0,
      (control - type.caption * LiveSpeechCaption.lineHeight) / 2,
    );
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final complete = session.phase == LessonPhase.complete;
        final summary = complete && session.reviewPage == 0;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fromRect(
              rect: lane,
              child: complete
                  ? TeachingEnginePanel(
                      controller: session,
                      summaryReview: _LessonReview(
                        session: session,
                        compact: compact,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.lessonTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: type.caption,
                            color: Colors.white70,
                          ),
                        ),
                        SizedBox(height: compact ? 5 : 10),
                        Semantics(
                          identifier: 'trial-lesson-progress',
                          child: TrialLessonProgress(
                            progress: session.progress,
                            waiting: session.waiting,
                            micLevel: session.speaking.micLevel,
                          ),
                        ),
                        SizedBox(height: compact ? 6 : 14),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ValueListenableBuilder<Map<String, dynamic>>(
                              valueListenable: session.boardState.board,
                              builder: (context, board, _) =>
                                  _board(board, type, compact),
                            ),
                          ),
                        ),
                        ValueListenableBuilder<String>(
                          valueListenable: session.speaking.feedback,
                          builder: (context, feedback, _) {
                            final message =
                                session.phase == LessonPhase.preparing
                                ? '准备本课声音…'
                                : session.failure.isNotEmpty
                                ? session.failure
                                : feedback;
                            return Text(
                              message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: type.caption,
                                color: Colors.white70,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
            ),
            Positioned(
              left: layout.subtitleCenter - layout.avatar.width / 2,
              width: layout.avatar.width,
              bottom: layout.navigationBottom,
              height: control,
              child: Padding(
                padding: EdgeInsets.only(top: footerTop),
                child: ValueListenableBuilder<String>(
                  valueListenable: session.boardState.caption,
                  builder: (context, caption, _) => LearningText(
                    caption.replaceAll(RegExp(r'[\r\n]+'), ' ').trim(),
                    controller: session,
                    size: type.caption,
                    animate: false,
                    singleLineCaption: true,
                    captionMaxLines: 1,
                    showWordFeedback: false,
                    textStyle: LiveSpeechCaption.typography(type.caption)
                        .copyWith(color: Colors.white70),
                  ),
                ),
              ),
            ),
            Positioned(
              left: lane.left,
              right: layout.margin,
              bottom: layout.navigationBottom,
              height: control,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: summary
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '完整 ${session.courseReviewWords.length} 词词表 · 用右箭头查看',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'NotoSansSC',
                                fontSize: type.caption,
                                color: Colors.white54,
                              ),
                            ),
                          )
                        : complete
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: VocabularyFooter(
                              controller: session,
                              fontSize: type.caption,
                            ),
                          )
                        : Padding(
                            padding: EdgeInsets.only(top: footerTop, right: 8),
                            child: ValueListenableBuilder<String>(
                              valueListenable: session.speaking.transcript,
                              builder: (context, transcript, _) =>
                                  ValueListenableBuilder<bool>(
                                    valueListenable: session.speaking.active,
                                    builder: (context, active, _) =>
                                        LiveSpeechCaption(
                                          text: transcript,
                                          active: active,
                                          incremental: true,
                                          fontSize: type.caption,
                                          maxLines: 1,
                                        ),
                                  ),
                            ),
                          ),
                  ),
                  LessonNavigation(controller: session),
                ],
              ),
            ),
            Positioned.fill(
              child: _LeoCanvasGestures(
                session: session,
                avatar: layout.avatarViewport,
                manualWake: manualWake,
                wakeBlank: _wakeBlank(lane, MediaQuery.sizeOf(context).width),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _board(Map<String, dynamic> board, LessonType type, bool compact) {
    final en = board['en'] as String? ?? '', zh = board['zh'] as String? ?? '';
    if (session.currentStep['practice']?['mode'] == 'open') {
      return _openBoard(board, zh, type, compact);
    }
    final ipa = board['ipa'] as String? ?? '', pos = board['pos'] as String?;
    final wordType = TrialType(layout.reading.size);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ValueListenableBuilder<(String, int?)>(
          valueListenable: session.boardState.focus,
          builder: (context, focus, _) =>
              ValueListenableBuilder<List<Map<String, dynamic>>>(
                valueListenable: session.speaking.wordFeedback,
                builder: (context, _, _) => LearningText(
                  en,
                  controller: session,
                  size: math.min(compact ? 28.0 : 44.0, type.main(en)),
                  trailing: TeachingEnginePanel.wordClassTag(pos, wordType),
                  trailingWidth: TeachingEnginePanel.wordClassWidth(
                    pos,
                    wordType,
                  ),
                  focusPhrase: focus.$1,
                  focusOccurrence: focus.$2,
                  animateFocus: true,
                  waveWordMarks: true,
                  redCorrections: true,
                  animate: false,
                ),
              ),
        ),
        if (ipa.isNotEmpty)
          IpaText(
            ipa,
            controller: session,
            compact: true,
            singleLine: true,
            minimumTargetHeight: compact ? 32 : 40,
            style: TextStyle(
              fontFamily: 'NotoSansIPA',
              fontSize: type.ipa,
              color: const Color(0xFFBDE5DD),
            ),
          ),
        if (zh.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: compact ? 4 : 8),
            child: LearningText(
              zh,
              controller: session,
              size: type.body,
              animate: false,
              showWordFeedback: false,
              textStyle: const TextStyle(
                fontWeight: FontWeight.w400,
                height: 1.3,
                color: Color(0xFFBDE5DD),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: compact ? 3 : 12),
          child: ValueListenableBuilder<String>(
            valueListenable: session.speaking.modelAnswer,
            builder: (context, answer, _) => GuidedModelAnswerText(
              answer: answer.isEmpty ? _sampleAnswer() : answer,
              fontSize: compact ? 17 : type.body,
              visible: answer.isNotEmpty,
            ),
          ),
        ),
      ],
    );
  }

  Widget _openBoard(
    Map<String, dynamic> board,
    String task,
    LessonType type,
    bool compact,
  ) {
    final dialogue = board['context'] as Map?;
    final rows = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: compact ? 8 : 14,
      children: [
        Semantics(
          identifier: 'open-dialogue-context',
          child: Text(
            dialogue == null
                ? 'Your turn · 自由表达'
                : '${dialogue['speaker'] ?? 'Leo'}: "${dialogue['en'] ?? ''}" · ${dialogue['zh'] ?? ''}',
            key: dialogue == null
                ? null
                : const ValueKey('open-dialogue-context'),
            maxLines: 2,
            style: TextStyle(
              fontSize: type.caption,
              color: Colors.white60,
              height: 1.3,
            ),
          ),
        ),
        Semantics(
          identifier: 'open-dialogue-prompt',
          child: Text(
            board['en'] as String? ?? 'You: "…"',
            key: const ValueKey('open-dialogue-prompt'),
            style: TextStyle(
              fontSize: compact ? 24 : 34,
              fontWeight: FontWeight.w500,
              color: Colors.white,
              height: 1.3,
            ),
          ),
        ),
        if (task.isNotEmpty)
          Semantics(
            key: const ValueKey('open-dialogue-task'),
            identifier: 'open-dialogue-task',
            child: LearningText(
              task,
              controller: session,
              size: type.body,
              animate: false,
              showWordFeedback: false,
              textStyle: const TextStyle(
                fontWeight: FontWeight.w400,
                height: 1.3,
                color: Color(0xFFBDE5DD),
              ),
            ),
          ),
        ValueListenableBuilder<String>(
          valueListenable: session.speaking.modelAnswer,
          builder: (context, answer, _) => GuidedModelAnswerText(
            answer: '正确答案: "${answer.isEmpty ? _sampleAnswer() : answer}"',
            fontSize: compact ? 17 : type.body,
            visible: answer.isNotEmpty,
            neonGlow: true,
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) => FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: SizedBox(width: bounds.maxWidth, child: rows),
      ),
    );
  }

  String _sampleAnswer() {
    if (session.phase != LessonPhase.waiting) return '';
    final practice = session.currentStep['practice'] as Map?;
    return (practice?['modelAnswers'] as List?)?.firstOrNull as String? ?? '';
  }
}

/// The visible listening state belongs to the existing progress track.
class TrialLessonProgress extends StatelessWidget {
  const TrialLessonProgress({
    super.key,
    required this.progress,
    required this.waiting,
    required this.micLevel,
  });

  static const _mint = Color(0xFFBDE5DD);
  final double progress;
  final bool waiting;
  final ValueListenable<double> micLevel;

  @override
  Widget build(BuildContext context) {
    final track = LinearProgressIndicator(
      value: progress,
      minHeight: 2,
      color: _mint,
      backgroundColor: Colors.white24,
    );
    if (!waiting || MediaQuery.disableAnimationsOf(context)) return track;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        track,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: LayoutBuilder(
                builder: (context, bounds) => ValueListenableBuilder<double>(
                  valueListenable: micLevel,
                  builder: (context, level, _) => TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: level.clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 90),
                    curve: Curves.easeOutCubic,
                    builder: (context, amount, _) {
                      if (amount <= .0001) return const SizedBox.shrink();
                      const glow = Color(0xFFE6FFF8);
                      final thickness = 2 + 1.5 * amount;
                      final waveWidth =
                          bounds.maxWidth * (.08 + .92 * math.pow(amount, .7));
                      return OverflowBox(
                        alignment: Alignment.centerLeft,
                        minHeight: 0,
                        maxHeight: 3.5,
                        child: SizedBox(
                          key: const ValueKey('trial-listening-track'),
                          height: thickness,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: ExcludeSemantics(
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    minHeight: thickness,
                                    color: _mint,
                                    backgroundColor: Colors.transparent,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                width: waveWidth,
                                child: DecoratedBox(
                                  key: const ValueKey(
                                    'trial-listening-progress-fill',
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(3),
                                    ),
                                    gradient: LinearGradient(
                                      colors: [glow, glow.withValues(alpha: 0)],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: glow.withValues(
                                          alpha: .35 + .50 * amount,
                                        ),
                                        blurRadius: 8 + 4 * amount,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LessonReview extends StatefulWidget {
  const _LessonReview({required this.session, required this.compact});
  final LessonSession session;
  final bool compact;

  @override
  State<_LessonReview> createState() => _LessonReviewState();
}

class _LessonReviewState extends State<_LessonReview> {
  final _taps = <String, TapGestureRecognizer>{};

  @override
  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    super.dispose();
  }

  Widget _englishLinks(String review, bool ready) {
    final style = TextStyle(
      fontFamily: 'NotoSansSC',
      fontSize: widget.compact ? 13 : 16,
      height: 1.44,
      color: const Color(0xFFBDE5DD),
    );
    final links = ready ? widget.session.reviewLinks(review) : const [];
    if (links.isEmpty) return Text(review, style: style);
    final children = <InlineSpan>[];
    var offset = 0;
    for (final link in links) {
      children.add(TextSpan(text: review.substring(offset, link.start)));
      final tap = _taps.putIfAbsent(link.key, TapGestureRecognizer.new);
      tap.onTap = () => widget.session.previewReview(link.key);
      children.add(
        TextSpan(
          text: review.substring(link.start, link.end),
          recognizer: tap,
          mouseCursor: SystemMouseCursors.click,
          style: const TextStyle(
            color: Color(0xFFDDF6EE),
            decoration: TextDecoration.underline,
            decorationColor: Color(0x709FCEC2),
          ),
        ),
      );
      offset = link.end;
    }
    children.add(TextSpan(text: review.substring(offset)));
    return Text.rich(TextSpan(children: children), style: style);
  }

  Widget _voiceButton({
    required String identifier,
    required String label,
    required String text,
    required bool active,
    required VoidCallback toggle,
    required double top,
  }) => Padding(
    padding: EdgeInsets.only(top: top),
    child: Semantics(
      identifier: identifier,
      child: TextButton(
        onPressed: toggle,
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xFFD8F2EB),
          backgroundColor: Colors.white.withValues(alpha: .07),
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active ? Icons.stop_rounded : Icons.play_arrow_rounded,
              size: 17,
            ),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: widget.session.lessonReview,
    builder: (context, review, _) {
      final session = widget.session;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (review.isNotEmpty)
            Semantics(
              identifier: 'lesson-review-copy',
              child: ValueListenableBuilder<bool>(
                valueListenable: session.lessonReview.linksReady,
                builder: (context, ready, _) => _englishLinks(review, ready),
              ),
            ),
          ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              final sample = session.bestPostcard,
                  pair = session.voiceComparison;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sample != null)
                    _voiceButton(
                      identifier: 'trial-voice-postcard',
                      label: '听听今天最地道的一句',
                      text: sample.text,
                      active: session.postcardPlaying,
                      toggle: session.togglePostcard,
                      top: review.isEmpty ? 0 : 8,
                    ),
                  if (pair != null)
                    _voiceButton(
                      identifier: 'trial-voice-capsule',
                      label: '听听你的进步：当初 vs 今天',
                      text: pair.text,
                      active: session.capsulePlaying,
                      toggle: session.toggleVoiceCapsule,
                      top: sample == null && review.isEmpty ? 0 : 6,
                    ),
                ],
              );
            },
          ),
        ],
      );
    },
  );
}
