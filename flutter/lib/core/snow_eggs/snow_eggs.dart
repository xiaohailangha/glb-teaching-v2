// Snow Speaks easter eggs — Dart port of snow-speaks-easter-eggs-v42.html.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'src/engine_base.dart';
import 'src/modes/autumn.dart';
import 'src/modes/bloom.dart';
import 'src/modes/door.dart';
import 'src/modes/firework.dart';
import 'src/modes/fish.dart';
import 'src/modes/lantern.dart';
import 'src/modes/meteor.dart';
import 'src/modes/ocean.dart';
import 'src/modes/puppy.dart';
import 'src/modes/rain.dart';

export 'door_stage.dart' show DoorLoginStage, DoorLoginStep;
export 'fireworks_stage.dart' show LessonFireworks;
export 'gallery_page.dart'
    show
        SnowEggStageBackdrop,
        SnowEggsGalleryPage,
        isRomanticEggAtmosphere,
        kSnowEggsNightGradient;
export 'src/canvas2d.dart' show Canvas2DFonts;
export 'src/modes/door.dart' show DomEl;
export 'weather_atmosphere_stage.dart' show WeatherAtmosphere, WeatherAtmosphereMode;

/// Ported modes so far. Grows as each MODE section passes the pixel gate.
const kPortedModes = {
  'ocean',
  'rain',
  'meteor',
  'firework',
  'blossom',
  'lantern',
  'bloom',
  'fish',
  'puppy',
  'door',
};

class SnowEggsEngine extends EggEngineBase
    with OceanMode, RainMode, MeteorMode, FireworkMode, AutumnMode, LanternMode, BloomMode, FishMode, PuppyMode, DoorMode {
  /// Load-time top-level statements run in prototype source order.
  SnowEggsEngine({Map<String, int>? seedPlan, bool seedInject = false}) {
    this.seedPlan = seedPlan;
    this.seedInject = seedInject;
    initStaticsOcean();
    initStaticsRain();
    initStaticsMeteor();
    initStaticsFirework();
    initStaticsAutumn();
    initStaticsLantern();
    initStaticsBloom();
    initStaticsFish();
    initStaticsDoor();
  }

  // let last = performance.now(), elapsed = 0;
  double last = 0, elapsed = 0;

  /// resetModeState(), prototype lines 3998-4016, same order.
  void resetModeState() {
    cp('R3999');
    modeTime = 0;
    cp('R4000');
    resetOceanForModeState();
    cp('R4001');
    cp('R4002');
    resetRainForModeState();
    cp('R4003');
    resetMeteorForModeState();
    cp('R4004');
    resetFireworkForModeState();
    cp('R4005');
    resetAutumnForModeState();
    cp('R4006');
    resetBloomForModeState();
    cp('R4007');
    resetFishForModeState();
    cp('R4008');
    resetPuppy();
    cp('R4009');
    resetDoorForModeState();
    cp('R4016');
  }

  /// Mode keys exactly as the prototype ('blossom' = 落叶).
  static const modes = {'ocean', 'rain', 'meteor', 'firework', 'blossom', 'bloom', 'fish', 'puppy', 'door', 'lantern'};

  void play(String next) {
    if (next == 'autumn') next = 'blossom';
    mode = next;
    _fireworkOnce = false;
    prepareStageFor(next);
    resetModeState();
  }

  bool _fireworkOnce = false;

  /// Launches a single celebration firework volley (1 hero + 2 companions) and
  /// stops automatically once all embers fade.
  void playFireworkBurst({int? seed}) {
    if (seed != null) {
      // Mix caller seed into positive 32-bit non-zero LCG state.
      debugSeed = ((seed * 1664525 + 1013904223) & 0xFFFFFFFF) == 0 ? 20261207 : ((seed * 1664525 + 1013904223) & 0xFFFFFFFF);
    }
    mode = 'firework';
    _fireworkOnce = true;
    prepareStageFor('firework');
    resetModeState();
  }

  bool get isFireworkBurstIdle =>
      mode == 'firework' &&
      _fireworkOnce &&
      modeTime > 1.2 &&
      fwRockets.isEmpty &&
      fwSparks.isEmpty &&
      fwFlashes.isEmpty &&
      fwGlitter.isEmpty;

  void resize(double w, double h) {
    W = w;
    H = h;
  }

  /// loop() dispatch, prototype lines 4025-4034 (unknown modes fall to lantern).
  @override
  void dispatch(double elapsed, double dt) {
    if (mode == 'ocean') {
      drawOceanMode(elapsed, dt);
    } else if (mode == 'rain') {
      drawRainUmbrellaMode(elapsed, dt);
    } else if (mode == 'meteor') {
      drawMeteorSeaMode(elapsed, dt);
    } else if (mode == 'firework') {
      drawFireworkMode(elapsed, dt);
    } else if (mode == 'blossom') {
      drawBlossomMode(elapsed, dt);
    } else if (mode == 'bloom') {
      drawBloomMode(elapsed, dt);
    } else if (mode == 'fish') {
      drawFishMode(elapsed, dt);
    } else if (mode == 'puppy') {
      drawPuppyMode(elapsed, dt);
    } else if (mode == 'door') {
      drawDoorMode(elapsed, dt);
    } else if (mode != 'off') {
      drawLanternMode(elapsed, dt);
    }
  }

  /// One requestAnimationFrame tick at [nowMs] (frame clock, milliseconds).
  void frame(ui.Canvas canvas, double nowMs) {
    ctx.bind(canvas, W, H);
    try {
      timers.advanceTo(nowMs);
      final dt = math.min(0.05, (nowMs - last) / 1000);
      last = nowMs;
      elapsed += dt;
      modeTime += dt;
      ctx.globalCompositeOperation = 'source-over';
      // Every frame records into a fresh empty ui.PictureRecorder; emitting
      // BlendMode.clear here would punch a transparent hole through parent
      // Flutter gradients down to the white HTML/Scaffold root surface.
      dispatch(elapsed, dt);
      if (mode == 'firework' && _fireworkOnce && fwAutoTimer > 3.0) {
        fwAutoTimer = double.infinity;
      }
    } finally {
      ctx.unbind();
    }
  }
}

/// Transparent full-size layer that plays one easter egg.
class SnowEggsView extends StatefulWidget {
  const SnowEggsView({
    super.key,
    required this.mode,
    this.tiltX = 0,
    this.paused = false,
    this.maxFps,
  });
  final String mode;
  final double tiltX;
  final bool paused;
  final int? maxFps;

  @override
  State<SnowEggsView> createState() => _SnowEggsViewState();
}

class _SnowEggsViewState extends State<SnowEggsView> with SingleTickerProviderStateMixin {
  final engine = SnowEggsEngine();
  late final Ticker _ticker = createTicker(_tick);
  final _repaint = ValueNotifier<int>(0);
  double _clock = 0; // ms, advanced only while running
  double _frameBudgetMs = 0;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    engine.play(widget.mode);
    engine.tiltX = widget.tiltX;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(SnowEggsView old) {
    super.didUpdateWidget(old);
    engine.tiltX = widget.tiltX;
    if (old.mode != widget.mode) engine.play(widget.mode);
    _syncTicker();
  }

  void _syncTicker() {
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldRun = !widget.paused && !disabled && widget.mode != 'off';
    if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    } else if (shouldRun && !_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _tick(Duration t) {
    final prev = _lastTick;
    _lastTick = t;
    if (prev != null) {
      final deltaMs = (t - prev).inMicroseconds / 1000;
      _clock += deltaMs;
      final cap = widget.maxFps;
      if (cap != null && cap > 0) {
        final intervalMs = 1000.0 / cap;
        _frameBudgetMs += deltaMs;
        if (_frameBudgetMs < intervalMs - 1.0) return;
        _frameBudgetMs = _frameBudgetMs % intervalMs;
      }
    }
    _repaint.value++;
  }

  late final _EggPainter _painter = _EggPainter(engine, _repaint, () => _clock);

  @override
  void dispose() {
    _ticker.dispose();
    _painter.disposePicture();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(painter: _painter, size: Size.infinite),
        ),
      );
}

/// One-shot celebration firework volley (1 hero + 2 companions from the
/// verbatim Kamuro willow engine); stops its Ticker automatically once idle.
class SnowEggsFireworkBurst extends StatefulWidget {
  const SnowEggsFireworkBurst({
    super.key,
    required this.seed,
    this.mobileLite = false,
    this.maxFps,
  });
  final int seed;
  final bool mobileLite;
  final int? maxFps;

  @override
  State<SnowEggsFireworkBurst> createState() => _SnowEggsFireworkBurstState();
}

class _SnowEggsFireworkBurstState extends State<SnowEggsFireworkBurst>
    with SingleTickerProviderStateMixin {
  final engine = SnowEggsEngine();
  late final Ticker _ticker = createTicker(_tick);
  final _repaint = ValueNotifier<int>(0);
  late final _EggPainter _painter = _EggPainter(engine, _repaint, () => _clock);
  double _clock = 0;
  double _frameBudgetMs = 0;
  Duration? _lastTick;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    engine.fireworkMobileLite = widget.mobileLite;
    engine.playFireworkBurst(seed: widget.seed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disabled) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_finished && !_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _tick(Duration t) {
    final prev = _lastTick;
    _lastTick = t;
    if (prev != null) {
      final deltaMs = (t - prev).inMicroseconds / 1000;
      _clock += deltaMs;
      final cap = widget.maxFps;
      if (cap != null && cap > 0) {
        final intervalMs = 1000.0 / cap;
        _frameBudgetMs += deltaMs;
        if (_frameBudgetMs < intervalMs - 1.0) return;
        _frameBudgetMs = _frameBudgetMs % intervalMs;
      }
    }
    if (engine.isFireworkBurstIdle) {
      _finished = true;
      _ticker.stop();
      setState(() {});
      return;
    }
    _repaint.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _painter.disposePicture();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _painter.disabled = disabled;
    if (_finished) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(painter: _painter, size: Size.infinite),
      ),
    );
  }
}

class _EggPainter extends CustomPainter {
  _EggPainter(this.engine, this.tick, this.clock) : super(repaint: tick);
  final SnowEggsEngine engine;
  final ValueNotifier<int> tick;
  final double Function() clock;
  bool disabled = false;
  int _painted = -1;
  ui.Picture? _last;

  // Read-only white-box inspection getters used by existing scene-preview tests.
  List<Object> get milkyStars => engine.milkyWayDust;
  List<Object> get meteors => engine.activeMeteors;
  List<Object> get rainStreaks => engine.rainStreaks;
  List<Object> get rockets => engine.fwRockets;
  List<Object> get sparks => engine.fwSparks;
  List<Object> get glitter => engine.fwGlitter;
  List<Object> get assembleShards => engine.dRibbons;

  void disposePicture() {
    _last?.dispose();
    _last = null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (disabled || size.width <= 0 || size.height <= 0) return;
    if (engine.W != size.width || engine.H != size.height) engine.resize(size.width, size.height);
    // Advance the simulation exactly once per tick (one rAF per frame). Extra
    // repaints (layout, parent rebuilds) replay the last frame unchanged.
    if (_painted != tick.value || _last == null) {
      _painted = tick.value;
      final rec = ui.PictureRecorder();
      engine.frame(ui.Canvas(rec), clock());
      _last?.dispose();
      _last = rec.endRecording();
    }
    canvas.drawPicture(_last!);
  }

  @override
  bool shouldRepaint(_EggPainter old) => false;
}
