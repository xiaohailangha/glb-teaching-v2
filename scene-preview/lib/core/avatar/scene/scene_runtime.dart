import 'course_resources.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:vector_math/vector_math.dart' as vm;

import '../../../features/lesson/application/lesson_controller.dart';
import 'lesson_director.dart';
import '../../../features/lesson/domain/course_catalog.dart';
import 'secondary_motion.dart';
import 'speech_client.dart';
import 'phonetic_references.dart';
import '../../../features/lesson/domain/ipa_sounds.dart';
import 'automatic_reader.dart';
import '../../../features/lesson/domain/course_lexicon.dart';
import '../../../features/lesson/domain/pronunciation_feedback.dart';
import 'teaching_math.dart';
import 'scene_asset_bundle.dart';
import 'corneal_highlights.dart';
import 'rendered_frame_meter.dart';
import 'teaching_background.dart';
import 'clothing_bindings.dart';
import 'intent_motion.dart';
import 'neutral_gaze.dart';
import 'lesson_resources.dart';
import 'render_budget.dart';
import 'trial_look_tuning.dart';
import '../trial_studio_light.dart';
import 'narration_timing.dart';
import 'trial_reaction.dart';
import 'trial_motion.dart';
import 'trial_spatial_view.dart';
import 'trial_vad_warmup.dart';

class SceneRuntime extends ChangeNotifier {
  final bool centeredTrial;
  late final _trialLook = TrialLookTuning();
  late final _trialRenderPreview = Uri.base.queryParameters;
  late final _studioTimePreview = trialStudioPreview(Uri.base);
  late final _stageThemePreview = kIsWeb
      ? trialStageThemePreview(Uri.base)
      : null;
  TrialStageTheme _trialStageTheme = TrialStageTheme.nordic;
  SpotLight? _trialRim;
  TrialStudioTime? _trialRimTime;
  RenderBudget? _trialBudget;
  bool _trialAdaptive = false;
  int _slowTrialWindows = 0;
  final _trialReaction = TrialReaction();
  NarrationTiming? _narrationTiming;
  int _captionCharacters = -1;
  void _updateCaption() {
    final timing = _narrationTiming;
    if (timing == null || !playingAudio || loadingAudio) return;
    final count = timing.visibleAt(speech.seconds);
    if (count == _captionCharacters) return;
    _captionCharacters = count;
    emit('narration-caption', {
      'session': session,
      'text': timing.text,
      'visibleCharacters': count,
    });
  }

  SceneRuntime(
    this.controller, {
    this.presentStage,
    this.centeredTrial = const bool.fromEnvironment('SNOW_STEP_TRIAL'),
    this.feedbackDelay = const Duration(milliseconds: 1900),
  }) {
    if (const bool.fromEnvironment('SNOW_STEP_TRIAL')) {
      unawaited(warmTrialVadResources());
    }
    if (presentStage == null) scene = _measuredScene();
    controller.attach(command);
    automatic = AutomaticReader(
      speech.endpoint,
      (state, message) => emit('auto-state', {
        'session': session,
        'enabled': automatic.enabled,
        'state': state,
        'message': message,
      }),
      acceptAssessment,
      onSignal: (level) =>
          emit('mic-signal', {'session': session, 'level': level}),
      onTranscript: (text) =>
          emit('transcript', {'session': session, 'text': text}),
      onRecognized: _recognized,
    );
    speech.onPlaybackError = (error) {
      curriculumCaptureTimer?.cancel();
      curriculumCaptureReady = null;
      playingAudio = false;
      if (mode == 'curriculum') {
        cues = [];
        loadingAudio = false;
        final done = curriculumComplete;
        curriculumComplete = null;
        done?.call(error);
      }
      emit('speech-error', {
        'session': session,
        'message': '语音播放失败，请再点击一次：$error',
      });
    };
  }
  Stage? coachingOriginal;
  List<Stage>? previewReturn;
  String coachingWord = '';
  int retryCount = 0;
  void _feedback(
    String message, {
    String state = 'listening',
    List<Map<String, Object>>? words,
    String? sentence,
  }) {
    emit('auto-state', {
      'session': session,
      'enabled': automatic.enabled,
      'state': state,
      'message': message,
      'words': ?words,
      'sentence': ?sentence,
    });
  }

  void _recognized(String heard) {
    final d = director;
    if (d == null || !d.fruitCourse || d.branch.isNotEmpty) return;
    final text = heard.toLowerCase();
    String? action;
    if (d.stage.id == 'extension_gate') {
      if (RegExp(r'红|学习|继续|yes|red').hasMatch(text)) action = 'next';
      if (RegExp(r'复习|跳过|no|skip').hasMatch(text)) action = 'skip';
    } else if (d.stage.options.any((o) => o['id']!.startsWith('answer_'))) {
      String normalize(String value) =>
          value.replaceAll(RegExp(r'[\s，。！？,.!?；;]'), '');
      final matches = d.stage.options
          .where((o) => normalize(o['label']!.toLowerCase()) == normalize(text))
          .toList();
      if (matches.length == 1) action = matches.single['id'];
    } else {
      final apple = RegExp(r'apple|苹果').hasMatch(text),
          banana = RegExp(r'banana|香蕉').hasMatch(text);
      if (apple != banana) {
        final word = apple ? 'apple' : 'banana';
        action = d.stage.id == 'scene_pick'
            ? 'choose_$word'
            : d.stage.id == 'phrase_select'
            ? 'phrase_$word'
            : word;
      }
    }
    if (action != null && d.stage.options.any((o) => o['id'] == action)) {
      d.respond(action);
      unawaited(_enterStage());
    } else {
      _feedback(
        d.stage.options.any((o) => o['id']!.startsWith('answer_'))
            ? '请点选声音对应的意思，也可以说出选项文字。'
            : '没听清你的选择，可以说水果名称，也可以点图片。',
      );
    }
  }

  void acceptAssessment(String target, Map<String, dynamic> data) {
    final d = director;
    if (d == null || !d.fruitCourse || !automatic.enabled) return;
    final stage = d.stage;
    if (!['listen', 'recall'].contains(stage.phase)) return;
    final report = PronunciationFeedback(target, data['result'] as Map? ?? {});
    if (report.passed) {
      automatic.playing = true;
      background.celebrate(now);
      retryCount = 0;
      _feedback(
        stage.id.startsWith('coach_')
            ? '这一小段读对了！'
            : RegExp(r'[.!?]$').hasMatch(target.trim())
            ? '整句通过！'
            : target.trim().split(' ').length > 1
            ? '这一小段读对了！'
            : '读对了！',
        state: 'success',
        words: report.words.map((w) => w.toJson()).toList(),
      );
      final token = stageGeneration;
      unawaited(
        Future<void>.delayed(feedbackDelay, () {
          if (disposed ||
              token != stageGeneration ||
              director != d ||
              !automatic.enabled) {
            return;
          }
          if (stage.id == 'coach_word') {
            final original = coachingOriginal!;
            final chunks = original.segments
                .where(
                  (c) =>
                      RegExp(r"[a-z]+(?:'[a-z]+)?")
                          .allMatches(c['label']!.toLowerCase())
                          .any((m) => m[0] == coachingWord),
                )
                .toList();
            if (chunks.isNotEmpty &&
                chunks.first['label']!.split(' ').length > 1) {
              _coach(
                chunks.first['label']!,
                chunks.first['clip']!,
                'coach_chunk',
              );
              return;
            }
            _returnToSentence();
            return;
          }
          if (stage.id == 'coach_chunk') {
            _returnToSentence();
            return;
          }
          coachingOriginal = null;
          coachingWord = '';
          final action = stage.options.any((o) => o['id'] == 'attempt')
              ? 'attempt'
              : 'next';
          d.respond(action);
          unawaited(_enterStage());
        }),
      );
      return;
    }
    retryCount++;
    final sentence = coachingOriginal?.speechText.isNotEmpty == true
        ? coachingOriginal!.speechText
        : target;
    _feedback(
      report.message + (retryCount >= 3 ? ' 不着急，可以暂停后再练。' : ''),
      state: 'correction',
      words: report.words.map((w) => w.toJson()).toList(),
      sentence: sentence,
    );
    if (!report.reliable) return;
    final focus = report.focus;
    if (!stage.id.startsWith('coach_') &&
        focus != null &&
        courseLexicon.containsKey(focus.word)) {
      coachingOriginal = stage;
      coachingWord = focus.word;
      if (const {'a', 'an', 'to'}.contains(focus.word)) {
        // A brief reduced word is not a useful standalone scoring gate.
        final chunks = stage.segments
            .where(
              (c) => c['label']!.toLowerCase().split(' ').contains(focus.word),
            )
            .toList();
        if (chunks.isNotEmpty) {
          _coach(chunks.first['label']!, chunks.first['clip']!, 'coach_chunk');
        } else {
          _coach(stage.speechText, stage.practiceClip, 'coach_chunk');
        }
      } else {
        _coach(focus.word, courseLexicon[focus.word]!.clip, 'coach_word');
      }
    } else if (coachingOriginal != null && stage.id.startsWith('coach_')) {
      _coach(stage.speechText, stage.practiceClip, stage.id);
    } else {
      unawaited(_command({'type': 'course-replay', 'session': session}));
    }
  }

  void _coach(String target, String clip, String id) {
    final d = director, original = coachingOriginal;
    if (d == null || original == null || clip.isEmpty) return;
    d.branch = [
      if (timings.containsKey('coach_$coachingWord'))
        Stage(
          'explain',
          clip: 'coach_$coachingWord',
          wordId: d.word,
          chapter: '一起练习',
          display: target,
          text: wordGuide[coachingWord] ?? '',
          picture: original.picture,
        ),
      Stage(
        'demonstrate',
        clip: clip,
        wordId: d.word,
        chapter: '一起练习',
        display: target,
        text: wordGuide[coachingWord] ?? '',
        picture: original.picture,
      ),
      Stage(
        'listen',
        id: id,
        wordId: d.word,
        chapter: '一起练习',
        display: target,
        speechText: target,
        practiceClip: clip,
        text: wordGuide[coachingWord] ?? '',
        picture: original.picture,
        options: const [
          {'id': 'next', 'label': '继续'},
        ],
      ),
    ];
    unawaited(_enterStage());
  }

  void _returnToSentence() {
    final d = director;
    if (d == null) return;
    d.branch = [];
    _feedback('把刚才的小段放回整句，再完整说一次。', state: 'listening');
    final original = coachingOriginal!;
    final clip = original.practiceClip.isNotEmpty
        ? original.practiceClip
        : d.word;
    d.branch = [
      Stage(
        'explain',
        clip: 'coach_sentence',
        wordId: d.word,
        display: original.speechText,
        chapter: '回到整句',
        text: '把小段放回整句，再完整说一次。',
      ),
      Stage(
        'demonstrate',
        clip: clip,
        wordId: d.word,
        display: original.speechText,
        chapter: original.chapter,
        text: original.text,
        picture: original.picture,
      ),
    ];
    unawaited(_enterStage());
  }

  final Future<void> Function(Stage)? presentStage;
  Future<void> navigateCourse(int direction) async {
    final d = director;
    if (d == null || !d.fruitCourse) return;
    final wasFinished = d.stage.phase == 'finish';
    if (!d.navigate(direction)) return;
    background.cancel();
    stageGeneration++; // Invalidate delayed passes before any asynchronous stop.
    previewReturn = null;
    coachingOriginal = null;
    coachingWord = '';
    retryCount = 0;
    automatic.target('', 'navigation:$stageGeneration');
    _feedback('', words: [], sentence: '');
    emit('transcript', {'session': session, 'text': ''});
    if (wasFinished) unawaited(automatic.start());
    await _enterStage();
  }

  final Duration feedbackDelay;
  final LessonController controller;
  late Scene scene;
  final frameMeter = RenderedFrameMeter();
  final background = TeachingBackground();
  double welcomeMix = 0;
  int _presentedFrames = 0;
  bool _trialPostReadyAo = false;
  Scene _measuredScene() => _MeasuredScene(() {
    if (loaded && !disposed) {
      frameMeter.record(now);
      _presentedFrames++;
      if (_presentedFrames == 2 &&
          !(kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)) {
        scheduleMicrotask(() {
          if (!disposed) emit('scene-presented');
        });
      }
      if (centeredTrial &&
          !_trialPostReadyAo &&
          _presentedFrames == 8 &&
          _trialLook.ao &&
          _trialRenderPreview['trialAo'] != '0') {
        _trialPostReadyAo = true;
        scheduleMicrotask(() {
          if (!disposed && loaded) {
            _applyRenderSettings(quality, _trialAdaptive);
          }
        });
      }
    }
  });
  Node? model;
  SceneAssetBundle? _modelBundle;
  bool _modelClaimed = false, _modelReleased = false;
  late final AutomaticReader automatic;
  final speech = SpeechClient(), motion = NaturalMotion();
  final stopwatch = Stopwatch()..start();
  final lessonResources = LessonResources(CourseResources.instance);
  Map<String, dynamic> get timings => lessonResources.timings;
  Map<String, dynamic> get units => lessonResources.units;
  List<dynamic> fruitStages = [];
  Map<String, List<dynamic>> get courseStages => lessonResources.courses;
  SecondaryMotion? secondary;
  CornealHighlights? highlights;
  AnimationClip? teachingClip, emotionClip;
  List<Node> meshes = [];
  StreamSubscription? endedSubscription;
  bool loaded = false,
      disposed = false,
      closeUp = false,
      playingAudio = false,
      loadingAudio = false;
  String loading = '正在准备 Flutter Scene…',
      quality = isMobileBrowser ? 'medium' : 'high';
  double frameDt = .016,
      aspect = 16 / 9,
      lastStats = 0,
      lastProgress = 0,
      phaseStarted = 0,
      emotionStarted = 0;
  double targetFps = isMobileBrowser ? 30 : 120, playRate = 1;
  bool _renderIdle = false;
  int session = 0,
      stageGeneration = 0,
      visits = 0,
      emotionIndex = 0,
      iteration = 1,
      triangles = 0;
  bool emotionAll = false;
  String mode = 'idle', word = 'apple';
  String curriculumPhase = 'introduce';
  TeachingDirector? director;
  List<MouthCue> cues = [];
  void Function(Object?)? curriculumComplete;
  Timer? curriculumCaptureTimer;
  void Function()? curriculumCaptureReady;
  SpeechClip? currentClip;
  double get now => stopwatch.elapsedMicroseconds / 1e6;
  String get phase =>
      director?.stage.phase ??
      (mode == 'curriculum'
          ? curriculumPhase
          : (mode == 'idle' ? 'idle' : 'demonstrate'));
  bool get waiting => director?.stage.clip == null || loadingAudio;
  double get progress => speech.duration > 0
      ? (speech.seconds / speech.duration).clamp(0.0, 1.0)
      : 0;
  void emit(String event, [Map<String, dynamic> data = const {}]) {
    if (!disposed) controller.handle({'event': event, ...data});
  }

  Future<void> init() async {
    try {
      emit('resource-progress', {'value': .02, 'label': '布置学习世界'});
      unawaited(NarrationTiming.preload());
      final speechInit = speech.init();
      // Fetch the initial teaching documents alongside the model rather than
      // fetching every course after the entire model has decoded.
      final lessonInit = () async {
        await CourseResources.instance.ready.future;
        if (CourseResources.instance.formal) return;
        await lessonResources.loadCommon(
          curriculum: CourseResources.instance.assets.containsKey(
            'assets/avatar/audio/curriculum-prompts.json',
          ),
        );
        final first = courseCatalog.first;
        fruitStages = await lessonResources.loadCourse(first.id, first.asset);
      }();
      // Attach an error handler immediately while the parallel model load runs.
      final lessonReady = Future.wait([lessonInit]);
      unawaited(lessonReady.then<void>((_) {}, onError: (Object _) {}));
      await Scene.preload(physicalMaterials: true, smaa: centeredTrial).timeout(
        const Duration(seconds: 45),
        onTimeout: () => throw StateError('图形资源准备超时，请重试'),
      );
      if (disposed) return;
      emit('resource-progress', {'value': .04, 'label': '加载学习伙伴'});
      scene.addRenderPass(background);
      scene
        ..antiAliasingMode = AntiAliasingMode.fxaa
        ..environmentIntensity = .8
        ..exposure = 1;
      scene.sceneColorCaptureBatches = 1;
      scene.directionalLight = DirectionalLight(
        direction: vm.Vector3(2, -3.8, 4),
        color: vm.Vector3(1, .93, .85),
        intensity: 2.7,
        castsShadow: true,
        shadowCascadeCount: 1,
        shadowMapResolution: 512,
        shadowMaxDistance: 9,
        shadowDepthBias: .00008,
        shadowNormalBias: .001,
      );
      if (centeredTrial) _setTrialLighting();
      scene.renderQuality
        ..adaptive = true
        ..targetFrameRate = 60
        ..minRenderScale = .75;
      _applyRenderSettings(quality, true);
      loading = '正在加载 Storm 人物…';
      notifyListeners();
      _modelBundle = SceneAssetBundle((completed, total) {
        loading = '正在迎接你的学习伙伴';
        emit('resource-progress', {
          'value': .05 + completed / total * .65,
          'label': '迎接你的学习伙伴',
        });
        if (!disposed) notifyListeners();
      });
      model =
          await loadScene(
            'assets/avatar/models/storm-performance.glb',
            bundle: _modelBundle,
          ).timeout(
            const Duration(seconds: 120),
            onTimeout: () => throw StateError('人物加载超时，请重试'),
          );
      _modelClaimed = true;
      if (disposed) {
        await _releaseModel();
        return;
      }
      emit('resource-progress', {'value': .73, 'label': '布置人物与场景'});
      await repairClothingBindings(model!);
      calibrateNeutralGaze(model!);
      model!.scale = vm.Vector3.all(1.5);
      scene.add(model!);
      await lessonReady.timeout(const Duration(seconds: 30));
      if (disposed) return;
      final rig = jsonDecode(
        await rootBundle.loadString('assets/avatar/models/storm-rig.json'),
      ) as Map<String, dynamic>;
      secondary = SecondaryMotion(
        model!,
        rig,
        centeredTrial: centeredTrial,
        trialRestPose: !centeredTrial || _trialLook.pose,
      );
      model!.addComponent(RestoreSecondaryMotion(secondary!));
      final teaching = model!.findAnimationByName('Teaching_Apple_10s'),
          emotions = model!.findAnimationByName('Emotion_Reel');
      if (teaching == null || emotions == null) {
        throw StateError('Storm 教学或情绪动画未完整导入');
      }
      teachingClip = model!.createAnimationClip(teaching)
        ..pause()
        ..weight = 0;
      emotionClip = model!.createAnimationClip(emotions)
        ..pause()
        ..weight = 0;
      meshes = descendants(model!).where((n) => n.mesh != null).toList();
      final trialMaterials = Set<PhysicallyBasedMaterial>.identity();
      for (final node in meshes) {
        for (final primitive in node.mesh!.primitives) {
          final geometry = primitive.geometry;
          if (geometry is MorphedSkinnedGeometry && !geometry.usesGpuMorphing) {
            throw StateError('${node.name} 表情退回 CPU，停止加载以避免误报 GPU 适配成功');
          }
          final mat = primitive.material;
          if (node.name.contains('eye') &&
              (!centeredTrial || !node.name.contains('eyebrow'))) {
            primitive.castsShadow = false;
          }
          if (mat is PhysicallyBasedMaterial) {
            if (node.name.contains('cornea')) {
              // A zero-thickness cornea needs a clear surface, not a second
              // screen-color capture. The WebGL transmission path obscures
              // this skinned shell; thin alpha preserves the underlying iris.
              mat
                ..roughnessFactor = .035
                ..ior = 1.376
                ..transmission = 0
                ..alphaMode = AlphaMode.blend
                ..baseColorFactor = vm.Vector4(1, 1, 1, .035)
                ..doubleSided = true;
              primitive.castsShadow = false;
            } else if (RegExp(r'eye[._][LR]').hasMatch(node.name)) {
              mat
                ..roughnessFactor = .32
                ..metallicFactor = 0;
            } else if (centeredTrial && trialMaterials.add(mat)) {
              _trialLook.tuneMaterial(node.name, mat);
            }
          }
        }
      }
      highlights = CornealHighlights(model!, secondary!.eyes);
      final driver = Node(name: 'Teaching_pose_after_animation')
        ..addComponent(_PoseDriver(this));
      model!.add(driver);
      model!.children.remove(driver);
      model!.children.insert(0, driver);
      await speechInit;
      endedSubscription = speech.player.processingStateStream.listen((state) {
        if (state == ProcessingState.completed &&
            playingAudio &&
            !loadingAudio) {
          playingAudio = false;
          _audioEnded();
        }
      });
      emit('resource-progress', {'value': .76, 'label': '准备本课声音'});
      // Preserve model-first loading and finish downloading the small whole
      // sound pack before entering a lesson, including persistent web caching.
      await LocalPhoneticReferences.instance.preload();
      // Lesson widgets load their own current picture; unrelated illustrations
      // do not delay the character or fill the browser cache at startup.
      if (disposed) return;
      emit('resource-progress', {'value': .98, 'label': '点亮学习世界'});
      // The app owns one live character. Its nodes retain the realized GPU
      // resources; a release browser need not also pin the import document and
      // encoded source textures for a second copy of that same character.
      if (kIsWeb && kReleaseMode) await _releaseModel();
      loaded = true;
      loading = '';
      emit('ready', {
        'triangles': 425144,
        'morphCount': 52,
        'modelBytes': 153334024,
        'speech': {'configured': speech.configured},
        'runtime': kIsWeb
            ? 'flutter_scene · WebGL2'
            : 'Flutter GPU · flutter_scene',
        'version': 'scene-0.2.0-r21-unit-two',
      });
      notifyListeners();
    } catch (e, stack) {
      if (disposed) return;
      loading = '人物加载失败：$e';
      emit('error', {'message': loading});
      debugPrint('$e\n$stack');
      notifyListeners();
    }
  }

  void _setTrialLighting() {
    if (_trialLook.studio) {
      scene
        ..environmentIntensity = .74
        ..environmentTransform = vm.Matrix3.rotationY(math.pi);
      // Camera sits on -Z; travel direction (+X, -Y, +Z) puts the studio key
      // softbox at upper-front screen-left (-X, +Y, -Z), matching eye highlights
      // and Blender Studio Storm's three-quarter beauty key.
      scene.directionalLight = DirectionalLight(
        direction: vm.Vector3(1.15, -1.25, 2.25),
        color: vm.Vector3(1, .96, .91),
        intensity: 2.05,
        castsShadow: true,
        shadowCascadeCount: 1,
        shadowMapResolution: 1024,
        shadowMaxDistance: 2.4,
        shadowFadeRange: .35,
        shadowDepthBias: .00010,
        shadowNormalBias: .0014,
      );
      _applyTrialStageLightingTheme();
    }
    _trialRim = null;
    _trialRimTime = null;
    if (!_trialLook.rim) return;
    final position = vm.Vector3(.55, 2.05, .85);
    final rim = _trialRim = SpotLight(
      direction: vm.Vector3(0, 1.58, 0) - position,
      range: 4.0,
      innerConeAngle: .35,
      outerConeAngle: .62,
    );
    scene.add(
      Node(name: 'Trial studio rim')
        ..position = position
        ..addComponent(SpotLightComponent(rim)),
    );
    _updateTrialRim();
  }

  void _applyTrialStageLightingTheme() {
    if (!centeredTrial || !_trialLook.studio) return;
    final klein = (_stageThemePreview ?? _trialStageTheme).usesKleinLighting;
    scene.environmentIntensity = klein ? .76 : .74;
    final light = scene.directionalLight;
    if (light == null) return;
    if (klein) {
      light.color.setValues(.97, .96, .95);
      light.intensity = 2.00;
    } else {
      light.color.setValues(1.0, .96, .91);
      light.intensity = 2.05;
    }
  }

  void _updateTrialRim() {
    final rim = _trialRim;
    if (rim == null) return;
    final period = trialStudioTime(
      DateTime.now().hour,
      preview: _studioTimePreview,
    );
    if (period == _trialRimTime) return;
    _trialRimTime = period;
    final (r, g, b, strength) = switch (period) {
      TrialStudioTime.evening => (1.0, .84, .68, 4.6),
      TrialStudioTime.night => (.72, .84, 1.0, 3.4),
      _ => (.86, .92, 1.0, 4.0),
    };
    rim.color.setValues(r, g, b);
    rim.intensity = strength;
  }

  void _applyRenderSettings(String value, bool adaptive) {
    quality = value;
    final budget = RenderBudget.resolve(
      quality,
      mobileBrowser: isMobileBrowser,
      idle: _renderIdle,
      centeredTrial: centeredTrial,
      desktopAntiAliasing: switch (centeredTrial
          ? _trialRenderPreview['trialAa']
          : null) {
        'taa' when quality == 'high' => AntiAliasingMode.taa,
        'smaa' => AntiAliasingMode.smaa,
        _ => AntiAliasingMode.msaa,
      },
      trialAmbientOcclusion:
          centeredTrial &&
          (_trialRenderPreview['trialAo'] == '1' ||
              (_trialPostReadyAo && _trialRenderPreview['trialAo'] != '0')),
    );
    targetFps = budget.fps;
    scene.renderQuality
      ..adaptive = !centeredTrial && adaptive
      ..targetFrameRate = math.min(targetFps, 60)
      ..minRenderScale = budget.minScale
      ..tier = quality == 'high'
          ? RenderQualityTier.high
          : quality == 'low'
          ? RenderQualityTier.low
          : RenderQualityTier.medium;
    if (centeredTrial) {
      _trialAdaptive = adaptive;
      _slowTrialWindows = 0;
      _applyTrialBudget(budget);
    } else {
      scene.renderScale = budget.scale;
      scene.directionalLight?.castsShadow = budget.shadows;
      scene.antiAliasingMode = budget.antiAliasing;
    }
  }

  void _applyTrialBudget(RenderBudget budget) {
    _trialBudget = budget;
    scene.renderScale = budget.scale;
    final light = scene.directionalLight;
    if (light != null) {
      light.castsShadow = budget.shadows && _trialLook.shadows;
      if (light.castsShadow)
        light.shadowMapResolution = budget.shadowMapResolution;
    }
    scene.ambientOcclusion
      ..enabled = budget.ambientOcclusion && _trialLook.ao
      ..radius = .09
      ..intensity = .95
      ..power = 1.35
      ..multiBounce = .85
      ..directLightAffect = .28
      ..halfResolution = budget.ambientOcclusionHalfResolution;
    scene.antiAliasingMode = budget.antiAliasing;
    final resolved = trialAntiAliasingFallback(
      budget.antiAliasing,
      scene.effectiveAntiAliasingMode,
      smaaSupported: Scene.isAntiAliasingModeSupported(AntiAliasingMode.smaa),
    );
    if (resolved != budget.antiAliasing) scene.antiAliasingMode = resolved;
  }

  void _stepTrialRenderBudget(double? medianFps) {
    final budget = _trialBudget;
    if (!_trialAdaptive ||
        budget == null ||
        medianFps == null ||
        targetFps <= 30)
      return;
    _slowTrialWindows = medianFps < 55 ? _slowTrialWindows + 1 : 0;
    if (_slowTrialWindows < 2) return;
    _slowTrialWindows = 0;
    final next = budget.nextTrialBudget();
    if (next != null) _applyTrialBudget(next);
  }

  void _applyRenderActivity(bool idle) {
    if (_renderIdle == idle) return;
    _renderIdle = idle;
    final fps = RenderBudget.resolve(
      quality,
      mobileBrowser: isMobileBrowser,
      idle: idle,
      centeredTrial: centeredTrial,
    ).fps;
    if (targetFps == fps) return;
    targetFps = fps;
    scene.renderQuality.targetFrameRate = math.min(fps, 60);
    // AvatarView forwards this cap to SceneView's paced tick/repaint clock.
    // The existing scene/model stays mounted; no classroom notification is sent.
    notifyListeners();
  }

  void command(Map<String, Object?> data) {
    if (![
      'play',
      'course',
      'pronunciation',
      'performance',
      'course-replay',
      'course-preview',
      'course-sound',
      'course-navigate',
      'curriculum-audio',
      'audio-unlock',
    ].contains(data['type'])) {
      // The controller sends stop immediately before a new play command.
      // Pause now, before the new gesture unlock, so an older queued stop
      // cannot abort Safari's play promise.
      unawaited(_command(data));
      return;
    }
    unawaited(_commandAfterGesture(data, speech.player.unlockFromGesture()));
  }

  Future<void> _commandAfterGesture(
    Map<String, Object?> data,
    Future<void> gesture,
  ) async {
    try {
      await gesture;
      if (disposed) return;
      if (data['session'] is int && data['session'] != controller.session) {
        return;
      }
      await _command(data);
    } catch (error) {
      if (data['type'] == 'curriculum-audio') {
        (data['complete'] as void Function(Object?))(error);
      }
      emit('speech-error', {
        'session': data['session'],
        'message': '请再次点击播放：$error',
      });
    }
  }

  Future<void> _command(Map<String, Object?> c) async {
    try {
      switch (c['type']) {
        case 'trial-react':
          _trialReaction.trigger(
            c['kind'] as String? ?? 'neutral',
            now,
            c['motion'] as TrialMotion?,
          );
        case 'audio-position':
          (c['read'] as void Function(double))(
            loadingAudio ? 0.0 : speech.seconds,
          );
        case 'curriculum-phase':
          curriculumPhase = c['phase'] as String;
          mode = 'curriculum';
          phaseStarted = now;
        case 'audio-unlock':
          break;
        case 'curriculum-audio':
          await stop();
          if (disposed || c['session'] != controller.session) return;
          session = c['session'] as int;
          final token = stageGeneration;
          curriculumComplete = c['complete'] as void Function(Object?);
          curriculumCaptureReady =
              (c['audio'] as Map)['onSpeechReady'] as void Function()?;
          mode = 'curriculum';
          curriculumPhase =
              (c['audio'] as Map)['teachingPhase'] as String? ?? 'demonstrate';
          loadingAudio = true;
          try {
            final clip = await speech.prepareVerified(
              Map<String, dynamic>.from(c['audio'] as Map),
            );
            if (disposed || token != stageGeneration) return;
            cues = clip.cues;
            currentClip = clip;
            final timing = await NarrationTiming.load(c['audio'] as Map);
            if (disposed || token != stageGeneration) return;
            _narrationTiming = timing;
            _captionCharacters = -1;
            playRate = 1;
            await speech.play(
              clip,
              1,
              speech.generation,
              startSeconds:
                  ((c['audio'] as Map)['startSeconds'] as num?)?.toDouble() ??
                  0,
            );
            if (disposed || token != stageGeneration) return;
            loadingAudio = false;
            playingAudio = true;
            _updateCaption();
            phaseStarted = now;
            final boundary = (c['audio'] as Map)['speechEndMs'] as num?;
            if (curriculumCaptureReady != null &&
                boundary != null &&
                boundary > 0) {
              curriculumCaptureTimer = Timer.periodic(
                const Duration(milliseconds: 20),
                (timer) {
                  if (disposed || token != stageGeneration) {
                    timer.cancel();
                    return;
                  }
                  if (speech.seconds * 1000 >= boundary) {
                    timer.cancel();
                    final ready = curriculumCaptureReady;
                    curriculumCaptureReady = null;
                    ready?.call();
                  }
                },
              );
            }
          } catch (e) {
            if (disposed || token != stageGeneration || session != c['session'])
              return;
            curriculumCaptureTimer?.cancel();
            curriculumCaptureReady = null;
            loadingAudio = false;
            playingAudio = false;
            cues = [];
            final done = curriculumComplete;
            curriculumComplete = null;
            done?.call(e);
          }
        case 'render-settings':
          if (centeredTrial) {
            if (c['stageTheme'] case final String raw) {
              _trialStageTheme = parseTrialStageTheme(raw);
              _applyTrialStageLightingTheme();
            }
          }
          _applyRenderSettings(
            c['quality']?.toString() ?? 'medium',
            c['adaptive'] == true,
          );
          notifyListeners();
        case 'render-activity':
          _applyRenderActivity(c['idle'] == true);
        case 'trial-board-glance':
          _trialReaction.glanceAtBoard(now);
        case 'trial-idle-stop':
          _trialReaction.stopIdle(now);
        case 'trial-focus-read':
          (c['read'] as void Function(double))(trialCameraFocus.at(now));
        case 'trial-focus-scrub':
          trialCameraFocus.scrub(c['progress'] as double, now);
        case 'trial-focus':
          trialCameraFocus.retarget(c['closeUp'] == true, now);
        case 'focus':
          closeUp = c['closeUp'] == true;
        case 'stop':
          await stop();
        case 'play':
          await stop();
          if (c['session'] != controller.session) return;
          session = c['session'] as int;
          word = c['word'] as String;
          mode = 'lesson';
          director = TeachingDirector.word(
            word: word,
            rate: (c['rate'] as num? ?? 1).toDouble(),
            repeat: c['repeat'] as int? ?? 1,
            reason: c['reason']?.toString() ?? 'start',
            variation: visits++ % 3,
          );
          await _enterStage();
        case 'course':
          await stop();
          if (c['session'] != controller.session) return;
          session = c['session'] as int;
          if (c['style'] == 'adult' && presentStage == null) {
            final selected = courseCatalog.firstWhere(
              (course) => course.id == c['courseId'],
              orElse: () => courseCatalog.first,
            );
            await lessonResources.loadCourse(selected.id, selected.asset);
            if (disposed || c['session'] != controller.session) return;
          }
          word = 'apple';
          mode = 'course';
          director = c['style'] == 'adult'
              ? TeachingDirector.fruit(
                  courseStages[c['courseId']] ?? fruitStages,
                  courseId: courseStages.containsKey(c['courseId'])
                      ? c['courseId'].toString()
                      : courseCatalog.first.id,
                  rate: (c['rate'] as num? ?? 1).toDouble(),
                  saved: c['checkpoint'] as Map<String, dynamic>?,
                )
              : TeachingDirector.apple(
                  style: c['style']?.toString() ?? 'adult',
                  rate: (c['rate'] as num? ?? 1).toDouble(),
                  variation: visits++ % 3,
                );
          if (c['skip'] == true && director!.fruitCourse) {
            final d = director!;
            final stage = d.stage;
            if (stage.phase == 'listen' || stage.phase == 'recall') {
              if (stage.id.startsWith('scene_')) {
                d.index = d.stages.indexWhere((s) => s.id == 'extension_gate');
              } else {
                d.index++;
              }
            }
          }
          if (c['style'] == 'adult') unawaited(automatic.start());
          await _enterStage();
        case 'course-navigate':
          if (c['session'] != session) return;
          await navigateCourse((c['direction'] as num?)?.toInt() ?? 1);
        case 'course-replay':
        case 'course-preview':
        case 'course-sound':
          if (c['session'] != session || director?.fruitCourse != true) return;
          unawaited(speech.cancelCapture());
          final d = director!;
          if (c['type'] != 'course-replay' || d.stage.clip == null) {
            final original = d.stage;
            if (original.answer.isNotEmpty) d.helped.add(original.id);
            final clip =
                c['clip']?.toString() ??
                (original.practiceClip.isNotEmpty
                    ? original.practiceClip
                    : original.answer.startsWith('phrase_')
                    ? original.answer
                    : d.word);
            if (!timings.containsKey(clip) &&
                !(c['type'] == 'course-sound' &&
                    ipaSounds.values.any((id) => clip == 'phoneme_$id')))
              return;
            previewReturn ??= List.of(d.branch);
            final soundOnly = c['type'] == 'course-sound';
            d.branch = [
              Stage(
                clip.startsWith('phoneme_') || clip.startsWith('group_')
                    ? 'phoneme'
                    : 'demonstrate',
                clip: clip,
                wordId: d.word,
                chapter: original.chapter,
                display: soundOnly
                    ? original.display
                    : timings[clip]?['symbol']?.toString() ??
                          timings[clip]?['text']?.toString() ??
                          original.display,
                picture: original.picture,
                hide: original.hideAnswer,
                text: soundOnly ? original.text : '再听一次，然后回到练习。',
                symbol: soundOnly ? c['symbol']?.toString() ?? '' : '',
              ),
            ];
          }
          await _enterStage();
        case 'pronunciation':
          await stop();
          if (c['session'] != controller.session) return;
          session = c['session'] as int;
          word = c['word'] as String;
          mode = 'lesson';
          final kind = c['kind'] as String,
              symbol = c['symbol']?.toString() ?? '';
          final clip = kind == 'meaning'
              ? 'meaning_$word'
              : ipaSounds.containsKey(symbol)
              ? 'phoneme_${ipaSounds[symbol]}'
              : units.keys.cast<String?>().firstWhere(
                  (key) =>
                      ['phoneme', 'group'].contains(units[key]['kind']) &&
                      units[key]['symbol'] == symbol,
                  orElse: () => null,
                );
          if (clip == null) throw StateError('音标音频缺失');
          director = TeachingDirector.pronunciation(
            word: word,
            kind: kind,
            clip: clip,
            symbol: symbol,
          );
          await _enterStage();
        case 'lesson-response':
          if (c['session'] != session) return;
          final next = director?.respond(c['action']?.toString() ?? 'attempt');
          if (next != null) await _enterStage();
        case 'performance':
          await stop();
          if (c['session'] != controller.session) return;
          session = c['session'] as int;
          word = 'performance';
          mode = 'performance';
          phaseStarted = now;
          await _play('performance', 1, curated: true);
        case 'acting-story':
          await stop();
          if (c['session'] != controller.session) return;
          session = c['session'] as int;
          mode = 'story';
          phaseStarted = now;
        case 'emotion':
          await stop();
          if (c['session'] != controller.session) return;
          session = c['session'] as int;
          mode = 'emotion';
          emotionStarted = now;
          emotionIndex = emotionIds
              .indexOf(c['emotion'] as String)
              .clamp(0, 11);
          emotionAll = c['all'] == true;
          emit('emotion', {
            'session': session,
            'emotion': emotionIds[emotionIndex],
          });
        case 'auto-start':
          if (c['session'] != session) return;
          await speech.cancelCapture();
          await automatic.start();
        case 'auto-stop':
          await automatic.stop();
        case 'capture-start':
          await automatic.stop();
          if (c['session'] != session ||
              !waiting ||
              !['listen', 'recall'].contains(phase)) {
            return;
          }
          await speech.startCapture(
            session: session,
            emit: emit,
            text: director?.stage.speechText.isNotEmpty == true
                ? director!.stage.speechText
                : director?.word ?? word,
            mode: phase == 'recall' ? 'recognize' : 'assess',
          );
        case 'capture-stop':
          await speech.finishCapture(
            session: session,
            emit: emit,
            text: director?.stage.speechText.isNotEmpty == true
                ? director!.stage.speechText
                : director?.word ?? word,
            mode: phase == 'recall' ? 'recognize' : 'assess',
          );
        case 'capture-cancel':
          await speech.cancelCapture();
        case 'retry':
          await stop();
          await endedSubscription?.cancel();
          endedSubscription = null;
          teachingClip = null;
          emotionClip = null;
          meshes = [];
          secondary = null;
          highlights = null;
          if (presentStage == null) scene.dispose();
          scene = _measuredScene();
          frameMeter.reset();
          if (centeredTrial) {
            _presentedFrames = 0;
            _trialPostReadyAo = false;
          }
          loaded = false;
          notifyListeners();
          await init();
      }
    } catch (e) {
      emit('error', {'message': e.toString(), 'session': session});
    }
  }

  Future<void> stop() async {
    _narrationTiming = null;
    _captionCharacters = -1;
    emit('narration-caption', {'session': session, 'text': ''});
    curriculumCaptureTimer?.cancel();
    curriculumCaptureReady = null;
    final done = curriculumComplete;
    curriculumComplete = null;
    done?.call(StateError('声音播放已取消'));
    stageGeneration++;
    director = null;
    mode = 'idle';
    playingAudio = false;
    loadingAudio = false;
    currentClip = null;
    cues = [];
    coachingOriginal = null;
    previewReturn = null;
    background.cancel();
    coachingWord = '';
    retryCount = 0;
    // Retire the audio immediately. Microphone cleanup must not postpone the
    // stop until after a newer navigation has already started another clip.
    await Future.wait([speech.stop(), automatic.stop()]);
  }

  Future<void> _enterStage() async {
    final stage = director!.stage, token = ++stageGeneration;
    if (coachingOriginal != null &&
        director!.branch.isEmpty &&
        stage.id != coachingOriginal!.id) {
      coachingOriginal = null;
      coachingWord = '';
      emit('auto-state', {
        'session': session,
        'enabled': automatic.enabled,
        'message': '',
        'words': <Map<String, Object>>[],
        'sentence': '',
      });
    }
    if (presentStage != null) {
      automatic.playing = stage.clip != null;
      await presentStage!(stage);
      return;
    }
    speech.generation++;
    emit('narration-caption', {'session': session, 'text': ''});
    playingAudio = false;
    await speech.player.stop();
    if (disposed || token != stageGeneration || director == null) return;
    playingAudio = false;
    loadingAudio = false;
    if (stage.phase == 'finished') {
      final finishedSession = session;
      director = null;
      mode = 'idle';
      emit('lesson-phase', {'session': finishedSession, 'phase': 'ready'});
      emit('ended', {'session': finishedSession, 'progress': 1});
      return;
    }
    if (stage.phase == 'finish') {
      await automatic.stop();
      emit('auto-state', {
        'session': session,
        'enabled': false,
        'message': '课程已结束，麦克风已关闭。',
      });
    }
    if (disposed || token != stageGeneration || director == null) return;
    phaseStarted = now;
    if (coachingOriginal == null) {
      _feedback(
        '',
        state: stage.clip == null ? 'listening' : 'model',
        words: [],
        sentence: '',
      );
    } else if (controller.automaticState == 'success') {
      _feedback('', state: stage.clip == null ? 'listening' : 'model');
    }
    if (stage.clip == null &&
        ['listen', 'recall', 'choice'].contains(stage.phase)) {
      emit('transcript', {'session': session, 'text': ''});
    }
    String autoText = '', autoKey = '';
    if (director!.fruitCourse) {
      if (['listen', 'recall'].contains(stage.phase) &&
          stage.id != 'extension_gate') {
        autoText = stage.speechText.isNotEmpty
            ? stage.speechText
            : director!.word;
        autoKey = stage.id;
      } else if (director!.branch.isEmpty &&
          stage.phase == 'demonstrate' &&
          director!.index + 1 < director!.stages.length) {
        final next = director!.stages[director!.index + 1];
        if (next.phase == 'listen') {
          autoText = next.speechText.isNotEmpty
              ? next.speechText
              : director!.word;
          autoKey = next.id;
        }
      }
    }
    if (director!.fruitCourse &&
        stage.clip == null &&
        (stage.phase == 'choice' || stage.id == 'extension_gate')) {
      autoText = 'choice';
      autoKey = stage.id;
    }
    automatic.target(autoText, autoKey, recognizeOnly: autoText == 'choice');
    automatic.playing = stage.clip != null;
    word = director!.word;
    iteration = stage.iteration;
    emit('lesson-phase', {
      'session': session,
      'phase': stage.phase,
      'speaking': stage.clip != null,
      'iteration': iteration,
      'symbol': stage.symbol,
      'course': director!.course,
      'step': stage.id,
      'text': stage.text,
      'options': stage.options,
      'hideAnswer': stage.hideAnswer,
      if (director!.fruitCourse) ...{
        'word': word,
        'display': stage.display,
        'speechText': stage.speechText,
        'segments': stage.segments,
        'picture': stage.picture,
        'chapter': stage.chapter,
        'checkpoint': director!.checkpoint,
        'stageIndex': director!.index,
        'stageCount': director!.stages.length,
      },
    });
    if (director!.fruitCourse && stage.id == 'summary') {
      await _play(
        'fruit_finish',
        1,
        stageToken: token,
        speechText: controller.closingSpeech,
      );
      return;
    }
    if (director!.fruitCourse && stage.id == 'fruit_intro') {
      await _play(
        'fruit_intro',
        stage.rate,
        stageToken: token,
        speechText: controller.address('你好。今天我们一起认识苹果和香蕉，慢慢来就好。'),
      );
      return;
    }
    if (stage.clip == null) return;
    final clip = stage.clip!,
        curated = ['phoneme', 'group'].contains(units[clip]?['kind']);
    await _play(clip, stage.rate, curated: curated, stageToken: token);
  }

  Future<void> _play(
    String key,
    double rate, {
    bool curated = false,
    int? stageToken,
    String? speechText,
  }) async {
    final token = stageToken ?? ++stageGeneration,
        audioGeneration = ++speech.generation,
        expectedSession = session;
    loadingAudio = true;
    automatic.playing = true;
    emit('speech-loading', {'session': session});
    try {
      SpeechClip clip;
      if (speechText != null) {
        try {
          clip = await speech
              .prepare(key, {'text': speechText})
              .timeout(const Duration(seconds: 8));
        } catch (_) {
          // Greetings are optional; a network delay must not block the lesson.
          if (key == 'fruit_finish') {
            if (token == stageGeneration) {
              loadingAudio = false;
              automatic.playing = false;
            }
            return;
          }
          clip = await speech.prepare(
            key,
            Map<String, dynamic>.from(timings[key] ?? {}),
          );
        }
      } else {
        clip = await speech.prepare(
          key,
          Map<String, dynamic>.from(timings[key] ?? {}),
          curated: curated,
        );
      }
      if (disposed || token != stageGeneration || session != expectedSession) {
        return;
      }
      cues = clip.cues;
      currentClip = clip;
      playRate = rate;
      _narrationTiming = await NarrationTiming.load({
        ...?timings[key],
        if (speechText != null) 'text': speechText,
      });
      _captionCharacters = -1;
      if (disposed || token != stageGeneration || session != expectedSession)
        return;
      await speech.play(clip, rate, audioGeneration);
      if (disposed || token != stageGeneration || session != expectedSession) {
        return;
      }
      phaseStarted = now;
      loadingAudio = false;
      playingAudio = true;
      _updateCaption();
      emit('playing', {
        'session': session,
        'iteration': iteration,
        'text': timings[key]?['text']?.toString() ?? '',
        'wordTimings': timings[key]?['wordTimings'] ?? [],
        'progress': 0,
      });
    } catch (e) {
      if (token == stageGeneration) {
        loadingAudio = false;
        playingAudio = false;
        emit('speech-error', {'session': session, 'message': e.toString()});
      }
    }
  }

  void _audioEnded() {
    _narrationTiming = null;
    emit('narration-caption', {'session': session, 'text': ''});
    playingAudio = false;
    automatic.playing = false;
    if (mode == 'curriculum') {
      curriculumCaptureTimer?.cancel();
      final ready = curriculumCaptureReady;
      curriculumCaptureReady = null;
      ready?.call();
      cues = [];
      final done = curriculumComplete;
      curriculumComplete = null;
      done?.call(null);
      return;
    }
    if (director != null) {
      if (director!.stage.phase == 'finish' ||
          director!.stage.options.isNotEmpty) {
        return;
      }
      if (director!.fruitCourse && ['support', 'success'].contains(phase)) {
        final token = stageGeneration, current = director;
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 900), () {
            if (disposed || token != stageGeneration || current != director) {
              return;
            }
            director!.advance();
            unawaited(_enterStage());
          }),
        );
        return;
      }
      director!.advance();
      if (director!.branch.isEmpty && previewReturn != null) {
        director!.branch = previewReturn!;
        previewReturn = null;
      }
      unawaited(_enterStage());
    } else if (mode == 'performance') {
      mode = 'idle';
      emit('ended', {'session': session, 'progress': 1});
    }
  }

  void tick(Duration elapsed, double dt) {
    if (!loaded || disposed) return;
    frameDt = dt.clamp(0.0, .06);
    final at = now;
    background.time = at;
    final speaking = playingAudio && !loadingAudio;
    _updateCaption();
    final trackTime = mode == 'curriculum'
        ? controller.guidedTrackClock?.call()
        : null;
    motion.update(
      frameDt,
      cues: trackTime == null ? cues : controller.guidedMouthCues,
      audioTime: trackTime == null || trackTime < 0
          ? speech.seconds
          : trackTime,
      rate: playRate,
      speaking: speaking || (trackTime != null && trackTime >= 0),
    );
    final w = motion.weights;
    if (mode == 'performance') {
      teachingClip!
        ..weight = 1
        ..seek(speech.seconds.clamp(0.0, 9.999));
      emotionClip!.weight = 0;
      applyPerformanceFace(w, speech.seconds);
    } else if (mode == 'emotion') {
      final age = at - emotionStarted,
          total = emotionAll ? (12 - emotionIndex) * 6 : 6;
      if (age >= total) {
        mode = 'idle';
        emit('ended', {'session': session, 'progress': 1});
      } else {
        final index = emotionIndex + (emotionAll ? age ~/ 6 : 0);
        teachingClip!.weight = 0;
        emotionClip!
          ..weight = 1
          ..seek(index * 6 + age % 6);
        applyEmotionFace(w, emotionIds[index], age % 6);
      }
    } else {
      final age = at - phaseStarted;
      if (mode == 'story') {
        if (age >= 24) {
          mode = 'idle';
          emit('ended', {'session': session, 'progress': 1});
        }
        teachingClip!
          ..weight = 1
          ..seek(math.min(age, 18) / 18 * 9.999);
        emotionClip!.weight = 0;
        applyPerformanceFace(w, math.min(age, 18) / 18 * 9.999);
      } else if (director != null || mode == 'curriculum') {
        final p = loadingAudio ? 0.0 : progress;
        // Select one coherent authored gesture per thought; do not scrub or
        // loop the whole ten-second reel on each spoken word.
        teachingClip!.weight = centeredTrial ? 0 : 1;
        if (!centeredTrial) teachingClip!.seek(lessonPoseTime(phase, age));
        emotionClip!.weight = 0;
        applyCourseFace(
          w,
          phase,
          p,
          age,
          director?.variation ?? 0,
          director?.style ?? 'adult',
        );
        w['SmileLeft'] = math.min(w['SmileLeft']!, 1 - .78 * articulation(w));
        w['SmileRight'] = math.min(w['SmileRight']!, 1 - .78 * articulation(w));
      } else {
        teachingClip!.weight = 0;
        emotionClip!.weight = 0;
      }
    }
    if (at - lastProgress > .1 && mode != 'idle') {
      emit('progress', {
        'session': session,
        'progress': mode == 'emotion'
            ? ((at - emotionStarted) /
                      (emotionAll ? (12 - emotionIndex) * 6 : 6))
                  .clamp(0.0, 1.0)
            : mode == 'story'
            ? ((at - phaseStarted) / 24).clamp(0.0, 1.0)
            : progress,
        'time': speech.seconds,
        'speaking': playingAudio && !loadingAudio,
        'iteration': iteration,
      });
      lastProgress = at;
    }
    if (at - lastStats > 3) {
      final fps = frameMeter.fps(at);
      final medianFps = centeredTrial ? frameMeter.medianFps(at) : null;
      if (centeredTrial) {
        _updateTrialRim();
        _stepTrialRenderBudget(medianFps);
      }
      final stats = <String, dynamic>{
        'fps': double.parse(fps.toStringAsFixed(1)),
        'runtime': kIsWeb
            ? 'flutter_scene · WebGL2'
            : 'Flutter GPU · flutter_scene',
        'triangles': 425144,
        'morphCount': 52,
        'hairBones': secondary?.hair.length ?? 0,
        'hairPeakRadians': secondary?.hairPeak ?? 0,
        'quality': quality,
        'targetFps': targetFps,
        'renderIdle': _renderIdle,
        'renderScale': scene.renderScale * scene.adaptiveRenderScale,
        if (centeredTrial) ...{
          'medianFps': medianFps,
          'effectiveAntiAliasingMode': scene.effectiveAntiAliasingMode.name,
          'ambientOcclusion': scene.ambientOcclusion.enabled,
          'shadowMapResolution': scene.directionalLight?.castsShadow == true
              ? scene.directionalLight?.shadowMapResolution
              : 0,
        },
        'frameImagesHeld': scene.heldFrameImages,
        'sourceClock': 'audio playback position',
        'fpsSource': 'new scene draws, excluding held GPU frames',
        'modelBytes': 153334024,
      };
      emit('stats', stats);
      if (centeredTrial && _trialRenderPreview['trialRenderProbe'] == '1') {
        debugPrint('Snow Speaks render: ${jsonEncode(stats)}');
      }
      lastStats = at;
    }
  }

  void applyProceduralPose(double dt) {
    if (!loaded) return;
    final trialPose = _trialReaction.pose(now, centeredTrial: centeredTrial);
    final talking =
        playingAudio && !loadingAudio ||
        (mode == 'curriculum' &&
            (controller.guidedTrackClock?.call() ?? -1) >= 0);
    secondary?.update(
      dt.clamp(0.0, .06),
      motion.weights,
      speaking: playingAudio && !loadingAudio,
      engaged: mode != 'idle',
      emoting: mode == 'emotion',
      phase: phase,
      storyTime: mode == 'story' ? now - phaseStarted : null,
      stageElapsed: now - phaseStarted,
      reactionNod: _trialReaction.motion == null ? _trialReaction.nod(now) : 0,
      trialPose: trialPose,
      pokeMotion: trialPose != null && (_trialReaction.motion?.isPoke ?? false),
      boardAttention: _trialReaction.boardAttention(now),
      spatialFollow: spatialView?.value.x ?? 0,
    );
    // Apply after secondary facial motion so its idle emotion blend cannot
    // erase the live listening/correct-answer reaction. Articulation is kept.
    _trialReaction.apply(
      motion.weights,
      now,
      pose: trialPose,
      speaking: talking,
      centeredTrial: centeredTrial,
    );
    for (final node in meshes) {
      final names = node.morphTargetNames;
      if (names.isEmpty) continue;
      for (var i = 0; i < names.length; i++) {
        final name = names[i];
        // Gesture has a local facial correction on the head. Its separate
        // arm and clothing deltas would stack on top of the FK choreography.
        final gesture =
            centeredTrial &&
            name == 'Gesture' &&
            trialPose != null &&
            _trialReaction.motion?.isClassroomEmotion == true &&
            RegExp(r'storm[_-]head').hasMatch(node.name.toLowerCase());
        node.setMorphWeight(
          i,
          gesture
              ? (trialPose.expression * .32).clamp(0.0, .5)
              : motion.weights[name] ?? 0,
        );
      }
    }
    highlights?.update(camera(), motion.weights);
  }

  ValueListenable<TrialTilt>? spatialView;

  final trialCameraFocus = TrialCameraFocus();
  TrialCameraViewport? trialViewport;

  PerspectiveCamera camera() {
    final tilt = spatialView?.value ?? neutralTrialTilt;
    final baseDistance = ui.lerpDouble(
      1.68,
      .78,
      closeUp ? 1 : trialCameraFocus.at(now),
    )!;
    final distance =
        baseDistance *
        math.max(1, .59 / (aspect * (centeredTeaching ? .9 : .55)));
    if (welcomeMix > 0) {
      final portrait = aspect < 1;
      return _StageCamera(
        ui.lerpDouble(distance, portrait ? 3.8 : 2.35, welcomeMix)!,
        ui.lerpDouble(
          1.64 - (distance - baseDistance) * .195,
          portrait ? 1.30 : 1.47,
          welcomeMix,
        )!,
        ui.lerpDouble(-.56, portrait ? 0 : -.45, welcomeMix)!,
        (portrait ? .20 : 0) * welcomeMix,
        tilt,
        trialViewport,
        centeredTrial: centeredTrial,
      );
    }
    return _StageCamera(
      distance,
      1.64 - (distance - baseDistance) * .195,
      // Center the complete silhouette in its lane. Left-edge alignment used
      // to push animated hair against the viewport and visibly crop it.
      centeredTeaching ? 0 : -.56,
      0,
      tilt,
      trialViewport,
      centeredTrial: centeredTrial,
    );
  }

  bool centeredTeaching = false;

  void resetFrameSamples() {
    frameMeter.reset();
  }

  Future<void> _releaseModel() async {
    if (!_modelClaimed || _modelReleased) return;
    _modelReleased = true;
    await releaseScene(
      'assets/avatar/models/storm-performance.glb',
      bundle: _modelBundle,
    );
  }

  @override
  void dispose() {
    disposed = true;
    curriculumCaptureTimer?.cancel();
    curriculumCaptureReady = null;
    unawaited(endedSubscription?.cancel());
    unawaited(automatic.dispose());
    unawaited(speech.dispose());
    if (presentStage == null) scene.dispose();
    _modelBundle?.close();
    unawaited(_releaseModel());
    super.dispose();
  }
}

final class _MeasuredScene extends Scene {
  _MeasuredScene(this.onRenderedFrame);
  final void Function() onRenderedFrame;
  @override
  void renderViews(
    List<RenderView> views,
    ui.Canvas canvas, {
    ui.Rect? region,
    double? pixelRatio,
  }) {
    final before = renderStats.frameCount;
    super.renderViews(views, canvas, region: region, pixelRatio: pixelRatio);
    final frame = renderStats.latest;
    if (renderStats.frameCount > before &&
        frame != null &&
        frame.views.any((view) => !view.offscreen && view.counters.draws > 0)) {
      onRenderedFrame();
    }
  }
}

class _PoseDriver extends Component {
  _PoseDriver(this.runtime);
  final SceneRuntime runtime;
  @override
  void tick(double dt) => runtime.applyProceduralPose(dt);
}

/// Projects the original teaching rectangle onto the full scene surface.
class TrialCameraViewport {
  TrialCameraViewport(ui.Rect framing, ui.Size surface)
    : widthRatio = framing.width / surface.width,
      heightRatio = framing.height / surface.height,
      centerX = 2 * framing.center.dx / surface.width - 1,
      centerY = 1 - 2 * framing.center.dy / surface.height;

  final double widthRatio, heightRatio, centerX, centerY;
}

class _StageProjection extends PerspectiveProjection {
  _StageProjection(this.x, this.y, this.viewport)
    : super(fovRadiansY: 30 * math.pi / 180, near: .05, far: 12);

  final double x, y;
  final TrialCameraViewport? viewport;

  @override
  vm.Matrix4 getProjectionMatrix(double aspectRatio, {vm.Vector2? jitter}) {
    final m = super.getProjectionMatrix(aspectRatio, jitter: jitter);
    final framing = viewport;
    if (framing == null) {
      m[8] += x;
      m[9] += y;
      return m;
    }
    // The base lens already widens with the full surface's aspect. Scale
    // both axes by the height ratio to retain the original pixels per meter.
    // Reproject the old lens shift and then place its center in full-screen NDC.
    m[0] *= framing.heightRatio;
    m[5] *= framing.heightRatio;
    m[8] += x * framing.widthRatio + framing.centerX;
    m[9] += y * framing.heightRatio + framing.centerY;
    return m;
  }
}

class TrialCameraFocus {
  double _origin = 0, _target = 0, _started = 0;

  double at(double now) {
    final t = ((now - _started) / .35).clamp(0.0, 1.0);
    return _origin + (_target - _origin) * t * t * (3 - 2 * t);
  }

  void scrub(double progress, double now) {
    _origin = _target = progress.clamp(0.0, 1.0);
    _started = now;
  }

  void retarget(bool closeUp, double now) {
    final next = closeUp ? 1.0 : 0.0;
    if (next == _target) return;
    _origin = at(now);
    _target = next;
    _started = now;
  }
}

vm.Vector3 trialOrbit(double distance, double height, TrialTilt tilt) {
  // A right tilt moves the observer left. Leo's authored yaw uses the same
  // horizontal side after conversion to the model's left-handed basis.
  final yaw = -tilt.x.clamp(-1.0, 1.0) * 10.0 * math.pi / 180;
  return vm.Vector3(
    distance * math.sin(yaw),
    height,
    -distance * math.cos(yaw),
  );
}

class _StageCamera extends PerspectiveCamera {
  _StageCamera(
    double distance,
    double height,
    double x,
    double y,
    TrialTilt tilt,
    TrialCameraViewport? viewport, {
    required bool centeredTrial,
  }) : projection = _StageProjection(x, y, viewport),
       super(
         position: centeredTrial
             ? trialOrbit(distance, height, tilt)
             : vm.Vector3(.025, height, -distance),
         target: vm.Vector3(0, height - .02, 0),
       );

  @override
  final PerspectiveProjection projection;
}
