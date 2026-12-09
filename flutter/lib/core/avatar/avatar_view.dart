import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_scene/scene.dart';

import '../../features/lesson/application/lesson_controller.dart';
import '../../features/lesson/application/trial_classroom_effects.dart';
import 'scene/scene_runtime.dart';
import 'trial_studio_light.dart';
import 'scene/trial_spatial_view.dart';
import 'scene/browser_graphics.dart';
import 'scene/render_budget.dart';
import '../../features/lesson/presentation/lesson_layout.dart';
import '../../features/lesson/presentation/lesson_fireworks.dart';
import '../../features/lesson/presentation/weather_atmosphere.dart';
import '../../features/lesson/presentation/trial_magic_particles.dart';

class AvatarView extends StatefulWidget {
  const AvatarView({
    super.key,
    required this.controller,
    this.welcome = false,
    this.teachingLayout = true,
    this.weatherMode,
    this.weatherPaused,
    this.spatialView,
    this.classroomEffects,
  });
  final bool welcome;
  final bool teachingLayout;
  final LessonController controller;
  final ValueListenable<WeatherAtmosphereMode>? weatherMode;
  final ValueListenable<bool>? weatherPaused;
  final ValueListenable<TrialTilt>? spatialView;
  final TrialClassroomEffects? classroomEffects;
  @override
  State<AvatarView> createState() => _AvatarViewState();
}

class _AvatarViewState extends State<AvatarView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final SceneRuntime runtime;
  late final AnimationController welcome;
  late final BrowserGraphicsWatch graphics;
  late final TrialMagic? _magicPreview = widget.weatherMode != null && kIsWeb
      ? TrialMagicParticles.preview(Uri.base)
      : null;
  bool _foreground = true, _graphicsLost = false;
  Timer? _studioChange;
  Gradient _studioGradient = neutralTrialStudioGradient;

  void _scheduleStudioLight() {
    _studioChange?.cancel();
    if (widget.weatherMode == null) {
      _studioGradient = neutralTrialStudioGradient;
      return;
    }
    final now = DateTime.now();
    final preview = kIsWeb ? trialStudioPreview(Uri.base) : null;
    _studioGradient = trialStudioGradient(now.hour, preview: preview);
    if (preview != null) return;
    if (!_foreground) return;
    _studioChange = Timer(nextTrialStudioChange(now).difference(now), () {
      if (mounted) setState(_scheduleStudioLight);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleStudioLight();
    runtime = SceneRuntime(widget.controller)..spatialView = widget.spatialView;
    graphics = BrowserGraphicsWatch(
      () {
        if (!mounted || _graphicsLost) return;
        widget.controller.pauseCourse();
        unawaited(runtime.stop().catchError((Object _) {}));
        widget.controller.handle({
          'event': 'graphics-lost',
          'reason': graphics.lastReason,
        });
        setState(() => _graphicsLost = true);
      },
      onFrame: () {
        if (mounted && !widget.controller.scenePresented && runtime.loaded) {
          widget.controller.handle({'event': 'scene-presented'});
        }
      },
    );
    welcome = AnimationController(
      vsync: this,
      value: widget.welcome ? 1 : 0,
      duration: const Duration(milliseconds: 650),
    );
    void updateWelcome() {
      runtime.welcomeMix = welcome.value;
      runtime.background.welcomeMix = welcome.value;
    }

    welcome.addListener(updateWelcome);
    updateWelcome();
    Future.microtask(runtime.init);
  }

  @override
  void didUpdateWidget(AvatarView old) {
    super.didUpdateWidget(old);
    runtime.spatialView = widget.spatialView;
    if ((old.weatherMode == null) != (widget.weatherMode == null)) {
      _scheduleStudioLight();
    }
    if (old.welcome != widget.welcome) {
      welcome.animateTo(widget.welcome ? 1 : 0, curve: Curves.easeInOutCubic);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    runtime.resetFrameSamples();
    if (mounted) {
      setState(() {
        _foreground = state == AppLifecycleState.resumed;
        _scheduleStudioLight();
      });
      if (_foreground) WidgetsBinding.instance.scheduleFrame();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: runtime,
    builder: (context, _) => LayoutBuilder(
      builder: (context, size) {
        final safe = MediaQuery.paddingOf(context);
        final layout = LessonLayout(size.biggest, safe: safe);
        // Balance visible space from the safe screen edge to the teaching
        // text, rather than centering inside an already inset hit target.
        final full = Offset.zero & size.biggest;
        final framing = widget.teachingLayout ? layout.avatarViewport : full;
        // Preserve the teaching camera's original framing while removing its
        // rectangular clip. Formal and portrait views use their existing area.
        final wideTrial =
            widget.weatherMode != null &&
            widget.teachingLayout &&
            full.width > full.height;
        runtime.trialViewport = wideTrial
            ? TrialCameraViewport(framing, full.size)
            : null;
        final area = wideTrial ? full : framing;
        runtime.aspect = framing.width / framing.height;
        runtime.centeredTeaching = widget.teachingLayout;
        runtime.background.enabled = !widget.teachingLayout;
        runtime.background.reduced = MediaQuery.disableAnimationsOf(context);
        final showScene = runtime.loaded && !_graphicsLost;
        final weather = widget.weatherMode, paused = widget.weatherPaused;
        final effects = widget.classroomEffects;
        if (!showScene && weather == null) {
          return const SizedBox.expand();
        }
        return _studioBackdrop(
          weather,
          Stack(
            children: [
              if (weather != null)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([weather, paused]),
                    builder: (context, _) {
                      final mode = weather.value;
                      final snow = mode == WeatherAtmosphereMode.snow
                          ? effects
                          : null;
                      final spatial = mode == WeatherAtmosphereMode.none
                          ? null
                          : widget.spatialView;
                      return ListenableBuilder(
                        listenable: Listenable.merge([
                          spatial,
                          snow?.gustPulse,
                          if (isMobileBrowser) effects?.fireworks,
                        ]),
                        builder: (context, _) {
                          if (MediaQuery.disableAnimationsOf(context)) {
                            return const SizedBox.shrink();
                          }
                          final weatherPaused =
                              (paused?.value ?? false) || !_foreground;
                          final rawTilt = spatial?.value.x ?? 0.0;
                          final tilt = mode == WeatherAtmosphereMode.snow
                              ? (rawTilt * 1.45).clamp(-1.45, 1.45)
                              : (rawTilt * 2.25).clamp(-2.25, 2.25);
                          final int? maxFps = isMobileBrowser
                              ? (effects?.fireworks.value == null ? 30 : 18)
                              : null;
                          return WeatherAtmosphere(
                            mode: mode,
                            paused: weatherPaused,
                            tiltX: tilt,
                            gustPulse: snow?.gustPulse.value ?? 0,
                            maxFps: maxFps,
                          );
                        },
                      );
                    },
                  ),
                ),
              if (widget.teachingLayout)
                Positioned.fill(
                  child: effects == null
                      ? ValueListenableBuilder<int?>(
                          valueListenable: widget.controller.guidedCelebration,
                          builder: (_, seed, _) => seed == null
                              ? const SizedBox.shrink()
                              : LessonFireworks(
                                  key: ValueKey(seed),
                                  seed: seed,
                                ),
                        )
                      : ValueListenableBuilder<TrialFirework?>(
                          valueListenable: effects.fireworks,
                          builder: (_, event, _) => event == null
                              ? const SizedBox.shrink()
                              : LessonFireworks(
                                  key: ValueKey(event.seed),
                                  seed: event.seed,
                                  cold: event.cold,
                                  onFinished: () =>
                                      effects.finishFirework(event.seed),
                                  mobileLite: isMobileBrowser,
                                  maxFps: isMobileBrowser ? 30 : null,
                                ),
                        ),
                ),
              if (effects != null || _magicPreview != null)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([effects?.magic, paused]),
                    builder: (context, _) {
                      final event =
                          effects?.magic.value ??
                          (_magicPreview == null
                              ? null
                              : (kind: _magicPreview, serial: 0));
                      if (event == null) return const SizedBox.shrink();
                      return TrialMagicParticles(
                        key: ValueKey(event),
                        kind: event.kind,
                        paused: (paused?.value ?? false) || !_foreground,
                      );
                    },
                  ),
                ),
              if (showScene)
                Positioned.fromRect(
                  rect: area,
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: SceneView(
                        runtime.scene,
                        onTick: runtime.tick,
                        cameraBuilder: (_) => runtime.camera(),
                        pixelRatio: 1,
                        maxFrameRate: runtime.targetFps,
                        autoTick: _foreground,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget _studioBackdrop(
    ValueListenable<WeatherAtmosphereMode>? weather,
    Widget stage,
  ) {
    if (weather == null ||
        !const bool.fromEnvironment('SNOW_STEP_TRIAL', defaultValue: true)) {
      return DecoratedBox(
        decoration: BoxDecoration(gradient: _studioGradient),
        child: stage,
      );
    }
    final urlPreview = kIsWeb ? trialStudioPreview(Uri.base) : null;
    return ListenableBuilder(
      listenable: widget.controller.studioTimeMode,
      child: stage,
      builder: (context, child) {
        final effectivePreview =
            urlPreview ?? widget.controller.studioTimeMode.value.fixedTime;
        final gradient = effectivePreview == null
            ? _studioGradient
            : trialStudioGradient(
                DateTime.now().hour,
                preview: effectivePreview,
              );
        return AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 480),
          curve: Curves.easeInOut,
          decoration: BoxDecoration(gradient: gradient),
          child: child,
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _studioChange?.cancel();
    welcome.dispose();
    graphics.dispose();
    runtime.dispose();
    super.dispose();
  }
}
