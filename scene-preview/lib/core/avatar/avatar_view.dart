import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_scene/scene.dart';

import '../../features/lesson/application/lesson_controller.dart';
import 'scene/scene_runtime.dart';
import 'trial_studio_light.dart';
import 'scene/trial_spatial_view.dart';
import 'scene/browser_graphics.dart';
import '../../features/lesson/presentation/lesson_layout.dart';
import '../../features/lesson/presentation/lesson_fireworks.dart';
import '../../features/lesson/presentation/weather_atmosphere.dart';

class AvatarView extends StatefulWidget {
  const AvatarView({
    super.key,
    required this.controller,
    this.welcome = false,
    this.teachingLayout = true,
    this.weatherMode,
    this.weatherPaused,
    this.spatialView,
  });
  final bool welcome;
  final bool teachingLayout;
  final LessonController controller;
  final ValueListenable<WeatherAtmosphereMode>? weatherMode;
  final ValueListenable<bool>? weatherPaused;
  final ValueListenable<TrialTilt>? spatialView;
  @override
  State<AvatarView> createState() => _AvatarViewState();
}

class _AvatarViewState extends State<AvatarView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final SceneRuntime runtime;
  late final AnimationController welcome;
  late final BrowserGraphicsWatch graphics;
  bool _foreground = true, _graphicsLost = false;
  Timer? _studioChange;
  LinearGradient _studioGradient = neutralTrialStudioGradient;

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
        final area = widget.teachingLayout
            ? layout.avatarViewport
            : Offset.zero & size.biggest;
        runtime.aspect = area.width / area.height;
        runtime.centeredTeaching = widget.teachingLayout;
        runtime.background.enabled = !widget.teachingLayout;
        runtime.background.reduced = MediaQuery.disableAnimationsOf(context);
        final showScene = runtime.loaded && !_graphicsLost;
        final weather = widget.weatherMode, paused = widget.weatherPaused;
        if (!showScene && weather == null) {
          return const SizedBox.expand();
        }
        final textShade = weather == null
            ? Colors.transparent
            : trialStudioReadingShade(_studioGradient);
        final shadeLeft = (layout.reading.left - 32.0).clamp(
          0.0,
          size.maxWidth,
        );
        final shadeWidth = size.maxWidth - shadeLeft;
        return DecoratedBox(
          decoration: BoxDecoration(gradient: _studioGradient),
          child: Stack(
            children: [
              if (weather != null)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([weather, paused]),
                    builder: (context, _) {
                      WeatherAtmosphere layer(double tilt) => WeatherAtmosphere(
                        mode: weather.value,
                        paused: (paused?.value ?? false) || !_foreground,
                        tiltX: tilt,
                      );
                      final spatial = widget.spatialView;
                      if (spatial == null ||
                          weather.value == WeatherAtmosphereMode.none) {
                        return layer(0);
                      }
                      return ValueListenableBuilder<TrialTilt>(
                        valueListenable: spatial,
                        builder: (_, tilt, _) => layer(tilt.x),
                      );
                    },
                  ),
                ),
              if (widget.teachingLayout)
                Positioned.fill(
                  child: ValueListenableBuilder<int?>(
                    valueListenable: widget.controller.guidedCelebration,
                    builder: (context, seed, _) => seed == null
                        ? const SizedBox.shrink()
                        : LessonFireworks(key: ValueKey(seed), seed: seed),
                  ),
                ),
              if (textShade != Colors.transparent && shadeWidth > 0)
                Positioned(
                  left: shadeLeft,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.transparent, textShade, textShade],
                          stops: [0, (32 / shadeWidth).clamp(0.0, 1.0), 1],
                        ),
                      ),
                    ),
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
