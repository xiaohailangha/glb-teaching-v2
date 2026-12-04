import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

enum WeatherAtmosphereMode { none, snow, rain }

/// Snow Speaks ambient background weather Easter Egg (snow / calm rain).
/// Mount inside AvatarView's Stack AFTER the grey studio backdrop and BEFORE
/// SceneView (same layer as LessonFireworks), so weather renders strictly
/// behind 3D Leo and behind all teaching text & UI controls.
class WeatherAtmosphere extends StatefulWidget {
  const WeatherAtmosphere({
    super.key,
    required this.mode,
    this.paused = false,
    this.tiltX = 0.0,
    this.voiceLevel = 0.0,
    this.gustPulse = 0,
  });

  final WeatherAtmosphereMode mode;
  final bool paused;

  /// Normalized horizontal device tilt in [-1.0, 1.0] for Snow Globe drift.
  final double tiltX, voiceLevel;
  final int gustPulse;

  @override
  State<WeatherAtmosphere> createState() => _WeatherAtmosphereState();
}

class _WeatherAtmosphereState extends State<WeatherAtmosphere>
    with SingleTickerProviderStateMixin {
  // ---- Snow constants (V29 sculpted organic snowdrifts + V28 balanced flakes, calibrated for iPhone 844x310) ----
  static const int _heightBins = 144;
  static const double _maxSnowPx = 28.0;
  static const double _bounceProb = 0.48;
  static const double _sprayProb = 0.85;
  static const double _snowGravity = 260.0;
  static const double _gustGravity = 84.0;
  static const double _depositAmount = 0.55;

  // ---- Calm healing rain constants (1:1 approved v2) ----
  static const int _dropCount = 44;
  static const double _waterlinePx = 7.0;
  static const double _windRatio = 0.08;
  static const double _rainGravity = 230.0;

  final _rng = math.Random(20261204);
  final _gustRandom = math.Random(32);
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);

  // Snow state
  final Float32List _snowHeights = Float32List(_heightBins);
  final Float32List _snowCeiling = Float32List(_heightBins);
  final Float32List _backSnowHeights = Float32List(_heightBins);
  final List<_SnowFlake> _flakes = [];
  final List<_SnowSpark> _snowSparks = [];
  final List<_SnowPuff> _snowPuffs = [];

  // Rain state
  final List<_RainDrop> _drops = [];
  final List<_RainSplash> _rainSplashes = [];
  final List<_RainRipple> _rainRipples = [];

  Size _size = Size.zero;
  Duration? _lastTick;
  double _elapsed = 0, _voiceWind = 0, _nextVoiceGustAt = 0;
  bool _gustPending = false;

  bool get _active =>
      widget.mode != WeatherAtmosphereMode.none &&
      !widget.paused &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void initState() {
    super.initState();
    _initSnowbank();
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant WeatherAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _voiceWind = 0;
      _nextVoiceGustAt = 0;
      _gustPending = false;
      if (widget.mode == WeatherAtmosphereMode.snow) {
        _initSnowbank();
        _flakes.clear();
        _snowSparks.clear();
        _snowPuffs.clear();
      } else if (widget.mode == WeatherAtmosphereMode.rain) {
        _drops.clear();
        _rainSplashes.clear();
        _rainRipples.clear();
      }
    }
    if (widget.mode == WeatherAtmosphereMode.snow &&
        _active &&
        widget.gustPulse > oldWidget.gustPulse) {
      _gustPending = true;
    }
    _syncTicker();
  }

  void _syncTicker() {
    if (_active) {
      if (!_ticker.isActive) {
        _lastTick = null;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
  }

  // ==================== SNOW ENGINE ====================
  int get _targetFlakeCount =>
      ((_size.width * _size.height) / 4400).round().clamp(58, 96);

  void _initSnowbank() {
    for (var i = 0; i < _heightBins; i++) {
      final u = i / (_heightBins - 1);
      final edgeTaper =
          math.sin(math.min(1.0, u * 16.0) * math.pi * 0.5) *
          math.sin(math.min(1.0, (1.0 - u) * 16.0) * math.pi * 0.5);
      // Organic asymmetric rolling hills + micro-bumps so ground never looks flat
      final mounds =
          9.0 +
          math.sin(u * math.pi * 3.1 + 0.35) * 4.8 +
          math.sin(u * math.pi * 7.4 + 1.45) * 3.4 +
          math.cos(u * math.pi * 13.7 + 0.8) * 1.9 +
          math.sin(u * math.pi * 23.0 + 2.2) * 0.95;
      final base = math.max(2.2, mounds * (0.28 + 0.72 * edgeTaper));
      _snowHeights[i] = base;
      // Per-bin organic ceiling preserves sculpted hills even after heavy snowfall
      _snowCeiling[i] = math.min(
        _maxSnowPx,
        base + 7.5 + math.sin(u * math.pi * 5.3 + 0.9) * 3.2,
      );
      // Soft distant background snow ridge for 3D depth
      final backMounds =
          12.5 +
          math.sin(u * math.pi * 2.6 + 2.1) * 5.5 +
          math.cos(u * math.pi * 6.2 + 0.4) * 3.6 +
          math.sin(u * math.pi * 11.5 + 1.7) * 1.6;
      _backSnowHeights[i] = math.max(
        3.0,
        backMounds * (0.35 + 0.65 * edgeTaper),
      );
    }
  }

  _SnowFlake _createFlake({required bool randomY}) {
    final z = 0.22 + math.pow(_rng.nextDouble(), 1.2).toDouble() * 0.78;
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    return _SnowFlake(
      x: _rng.nextDouble() * w,
      y: randomY ? _rng.nextDouble() * (h - 22) : -6 - _rng.nextDouble() * 45,
      z: z,
      r: 0.74 + z * 1.24, // Balanced V28 snow: 1.01 ~ 1.98 px core (compromise between V26 and V27)
      vy: 22 + z * 38,
      swayAmp: 6 + (1 - z) * 9 + _rng.nextDouble() * 6,
      swayFreq: 0.48 + _rng.nextDouble() * 0.65,
      swayPhase: _rng.nextDouble() * math.pi * 2,
      alpha: 0.30 + z * 0.62,
    );
  }

  double _snowHeightAt(double x) {
    final w = math.max(1.0, _size.width);
    final t = (x / w).clamp(0.0, 1.0) * (_heightBins - 1);
    final i0 = t.floor();
    final i1 = math.min(_heightBins - 1, i0 + 1);
    final frac = t - i0;
    return _snowHeights[i0] * (1 - frac) + _snowHeights[i1] * frac;
  }

  void _depositSnow(double x, double r) {
    final w = math.max(1.0, _size.width);
    final center = (x / w) * (_heightBins - 1);
    const spread = 1.9;
    final amount = _depositAmount * (0.55 + r * 0.3);
    final minI = math.max(1, (center - spread * 2).floor());
    final maxI = math.min(_heightBins - 2, (center + spread * 2).ceil());
    for (var i = minI; i <= maxI; i++) {
      final d = (i - center) / spread;
      final weight = math.exp(-0.5 * d * d);
      _snowHeights[i] = math.min(
        _snowCeiling[i],
        _snowHeights[i] + amount * weight,
      );
    }
    for (var pass = 0; pass < 2; pass++) {
      for (
        var i = math.max(1, minI - 2);
        i <= math.min(_heightBins - 2, maxI + 2);
        i++
      ) {
        final diffL = _snowHeights[i] - _snowHeights[i - 1];
        if (diffL > 1.8) {
          final shift = (diffL - 1.8) * 0.35;
          _snowHeights[i] -= shift;
          _snowHeights[i - 1] += shift;
        }
        final diffR = _snowHeights[i] - _snowHeights[i + 1];
        if (diffR > 1.8) {
          final shift = (diffR - 1.8) * 0.35;
          _snowHeights[i] -= shift;
          _snowHeights[i + 1] += shift;
        }
      }
    }
  }

  void _spawnSnowImpact(double x, double y, double r, double alpha) {
    _snowPuffs.add(
      _SnowPuff(
        x: x,
        y: y,
        r: r * 1.15,
        alpha: math.min(0.92, alpha * 1.05),
        duration: 0.24 + _rng.nextDouble() * 0.12,
      ),
    );
    if (_rng.nextDouble() < _sprayProb) {
      final count = 3 + _rng.nextInt(2);
      for (var k = 0; k < count; k++) {
        final dir = (k.isEven ? 1.0 : -1.0) * (0.45 + _rng.nextDouble() * 0.85);
        _snowSparks.add(
          _SnowSpark(
            x: x + dir * 1.2,
            y: y - 0.8,
            vx: dir * (24 + _rng.nextDouble() * 44),
            vy: -(38 + _rng.nextDouble() * 54),
            r: 0.65 + _rng.nextDouble() * 0.75,
            alpha: math.min(0.92, alpha * 0.92),
            life: 0.34 + _rng.nextDouble() * 0.20,
          ),
        );
      }
    }
  }

  void _liftSnowGust({bool fromVoice = false}) {
    final r = _gustRandom;
    final count = fromVoice ? 6 + r.nextInt(3) : 14 + r.nextInt(5);
    final center = fromVoice
        ? .21 + r.nextDouble() * .49
        : .30 + (r.nextDouble() - .5) * .12;
    for (var i = 0; i < count; i++) {
      final spread = (r.nextDouble() - .5) * .34;
      final x = _size.width * (center + spread);
      final life = .65 + r.nextDouble() * .40;
      _snowSparks.add(
        _SnowSpark(
          x: x,
          y: _size.height - _snowHeightAt(x) - .8,
          vx: (fromVoice ? 38 : 13) + r.nextDouble() * 26 + spread * 68,
          vy: -_gustGravity * life * .60,
          r: .54 + r.nextDouble() * .72,
          alpha: .25 + r.nextDouble() * .29,
          life: life,
          gust: true,
          fromVoice: fromVoice,
        ),
      );
    }
  }

  void _stepSnow(double dt) {
    if (_gustPending) {
      _gustPending = false;
      _liftSnowGust();
    }
    final voice = widget.voiceLevel.clamp(0.0, 1.0);
    final targetWind = voice > .05 ? math.pow(voice, .75).toDouble() : 0.0;
    _voiceWind += (targetWind - _voiceWind) * (1 - math.exp(-dt * 14));
    if (_voiceWind < .001) _voiceWind = 0;
    if (targetWind > 0 && _voiceWind > .42 && _elapsed >= _nextVoiceGustAt) {
      _nextVoiceGustAt = _elapsed + .18;
      _liftSnowGust(fromVoice: true);
    }
    final target = _targetFlakeCount;
    if (_flakes.length < target) {
      for (var i = _flakes.length; i < target; i++) {
        _flakes.add(_createFlake(randomY: true));
      }
    } else if (_flakes.length > target) {
      _flakes.removeRange(target, _flakes.length);
    }
    final w = _size.width;
    final h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    for (var i = 0; i < _flakes.length; i++) {
      final f = _flakes[i];
      if (!f.bouncing) {
        f.y += f.vy * dt;
        f.x +=
            (math.sin(_elapsed * f.swayFreq + f.swayPhase) * f.swayAmp +
                tilt * (26 + f.z * 28)) *
            dt;
        if (_voiceWind > 0) {
          final swirl = math.sin(_elapsed * 2.6 + f.y * .025 + f.swayPhase);
          f.x += _voiceWind * (110 + f.z * 145 + swirl * 12) * dt;
          f.y += _voiceWind * (-22 + swirl * 4) * dt;
        }
      } else {
        f.vy += _snowGravity * dt;
        f.y += f.vy * dt;
        f.x += (f.vx + tilt * 18) * dt;
      }
      if (f.x < -10) f.x = w + 10;
      if (f.x > w + 10) f.x = -10;

      final surfaceY = h - _snowHeightAt(f.x);
      if (f.y + f.r * 0.5 >= surfaceY) {
        if (!f.bounced && f.z > 0.40 && _rng.nextDouble() < _bounceProb) {
          f.bounced = true;
          f.bouncing = true;
          f.y = surfaceY - f.r * 0.5 - 0.5;
          f.vy = -(72 + _rng.nextDouble() * 44) * (0.75 + f.z * 0.35);
          f.vx = (_rng.nextDouble() - 0.5) * 68;
          _spawnSnowImpact(f.x, surfaceY, f.r, f.alpha);
        } else {
          _spawnSnowImpact(f.x, surfaceY, f.r, f.alpha);
          _depositSnow(f.x, f.r);
          _flakes[i] = _createFlake(randomY: false);
        }
      }
    }

    for (var i = _snowSparks.length - 1; i >= 0; i--) {
      final s = _snowSparks[i];
      s.age += dt;
      if (s.age >= s.life) {
        _snowSparks.removeAt(i);
        continue;
      }
      s.vy += (s.gust ? _gustGravity : _snowGravity) * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      if (s.y >= h - _snowHeightAt(s.x) && s.vy > 0) _snowSparks.removeAt(i);
    }

    for (var i = _snowPuffs.length - 1; i >= 0; i--) {
      final p = _snowPuffs[i];
      p.age += dt;
      if (p.age >= p.duration) _snowPuffs.removeAt(i);
    }
  }

  // ==================== CALM RAIN ENGINE ====================
  _RainDrop _createDrop({required bool randomY}) {
    final z = 0.25 + math.pow(_rng.nextDouble(), 1.2).toDouble() * 0.75;
    final vy = 165 + z * 155;
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    return _RainDrop(
      x: _rng.nextDouble() * (w + 100) - 50,
      y: randomY ? _rng.nextDouble() * h : -25 - _rng.nextDouble() * 160,
      z: z,
      vy: vy,
      vx: vy * _windRatio,
      len: 10 + z * 14,
      width: 0.65 + z * 0.65,
      alpha: 0.14 + z * 0.30,
    );
  }

  void _spawnRainImpact(double x, double y, double z, double alpha) {
    final ringCount = z > 0.65 ? 2 : 1;
    for (var r = 0; r < ringCount; r++) {
      _rainRipples.add(
        _RainRipple(
          x: x,
          y: y + (_rng.nextDouble() - 0.5) * 2.0,
          maxRx: (16 + z * 22) * (r == 0 ? 1.0 : 0.68),
          delay: r * 0.14,
          duration: 0.68 + z * 0.28,
          alpha: math.min(0.68, alpha * (r == 0 ? 1.35 : 0.9)),
        ),
      );
    }
    final count = z > 0.52 ? 3 : 2;
    for (var k = 0; k < count; k++) {
      final side = (k.isEven ? 1.0 : -1.0) * (0.4 + _rng.nextDouble() * 0.85);
      _rainSplashes.add(
        _RainSplash(
          x: x + side * 1.5,
          y: y - 0.5,
          vx: side * (22 + _rng.nextDouble() * 38),
          vy: -(52 + _rng.nextDouble() * 44) * (0.7 + z * 0.35),
          r: 0.75 + z * 0.65,
          alpha: math.min(0.82, alpha * 1.45),
          life: 0.42 + _rng.nextDouble() * 0.22,
        ),
      );
    }
  }

  void _stepRain(double dt) {
    if (_drops.isEmpty) {
      for (var i = 0; i < _dropCount; i++) {
        _drops.add(_createDrop(randomY: true));
      }
    }
    final h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    final wind = _windRatio + tilt * 0.22;
    for (var i = 0; i < _drops.length; i++) {
      final d = _drops[i];
      d.vx = d.vy * wind;
      d.x += d.vx * dt;
      d.y += d.vy * dt;
      final surfaceY = h - _waterlinePx * (0.25 + (1 - d.z) * 0.65);
      if (d.y >= surfaceY) {
        _spawnRainImpact(d.x, surfaceY, d.z, d.alpha);
        _drops[i] = _createDrop(randomY: false);
      }
    }

    for (var i = _rainRipples.length - 1; i >= 0; i--) {
      final rp = _rainRipples[i];
      rp.age += dt;
      if (rp.age - rp.delay >= rp.duration) _rainRipples.removeAt(i);
    }

    for (var i = _rainSplashes.length - 1; i >= 0; i--) {
      final s = _rainSplashes[i];
      s.age += dt;
      if (s.age >= s.life) {
        _rainSplashes.removeAt(i);
        continue;
      }
      s.vy += _rainGravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      if (s.y >= h - 1 && s.vy > 0) _rainSplashes.removeAt(i);
    }
  }

  void _onTick(Duration timestamp) {
    if (_size.isEmpty) return;
    final prev = _lastTick;
    _lastTick = timestamp;
    if (prev == null) return;
    final dt = ((timestamp - prev).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    if (dt <= 0) return;

    _elapsed += dt;
    if (widget.mode == WeatherAtmosphereMode.snow) {
      _stepSnow(dt);
    } else if (widget.mode == WeatherAtmosphereMode.rain) {
      _stepRain(dt);
    }
    _repaint.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == WeatherAtmosphereMode.none ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = constraints.biggest;
          return RepaintBoundary(
            child: CustomPaint(
              size: _size,
              painter: _WeatherPainter(
                repaint: _repaint,
                mode: widget.mode,
                elapsed: () => _elapsed,
                flakes: _flakes,
                snowSparks: _snowSparks,
                snowPuffs: _snowPuffs,
                snowHeights: _snowHeights,
                backSnowHeights: _backSnowHeights,
                maxSnowPx: _maxSnowPx,
                drops: _drops,
                rainSplashes: _rainSplashes,
                rainRipples: _rainRipples,
                waterlinePx: _waterlinePx,
                windRatio: _windRatio + widget.tiltX.clamp(-1.0, 1.0) * 0.22,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SnowFlake {
  _SnowFlake({
    required this.x,
    required this.y,
    required this.z,
    required this.r,
    required this.vy,
    required this.swayAmp,
    required this.swayFreq,
    required this.swayPhase,
    required this.alpha,
  });
  double x, y, z, r, vy, vx = 0;
  final double swayAmp, swayFreq, swayPhase, alpha;
  bool bounced = false, bouncing = false;
}

class _SnowSpark {
  _SnowSpark({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.r,
    required this.alpha,
    required this.life,
    this.gust = false,
    this.fromVoice = false,
  });
  double x, y, vx, vy, age = 0;
  final double r, alpha, life;
  final bool gust, fromVoice;
}

class _SnowPuff {
  _SnowPuff({
    required this.x,
    required this.y,
    required this.r,
    required this.alpha,
    required this.duration,
  });
  final double x, y, r, alpha, duration;
  double age = 0;
}

class _RainDrop {
  _RainDrop({
    required this.x,
    required this.y,
    required this.z,
    required this.vy,
    required this.vx,
    required this.len,
    required this.width,
    required this.alpha,
  });
  double x, y;
  double vx;
  final double z, vy, len, width, alpha;
}

class _RainSplash {
  _RainSplash({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.r,
    required this.alpha,
    required this.life,
  });
  double x, y, vx, vy, age = 0;
  final double r, alpha, life;
}

class _RainRipple {
  _RainRipple({
    required this.x,
    required this.y,
    required this.maxRx,
    required this.delay,
    required this.duration,
    required this.alpha,
  });
  final double x, y, maxRx, delay, duration, alpha;
  double age = 0;
}

class _WeatherPainter extends CustomPainter {
  _WeatherPainter({
    required Listenable repaint,
    required this.mode,
    required this.elapsed,
    required this.flakes,
    required this.snowSparks,
    required this.snowPuffs,
    required this.snowHeights,
    required this.backSnowHeights,
    required this.maxSnowPx,
    required this.drops,
    required this.rainSplashes,
    required this.rainRipples,
    required this.waterlinePx,
    required this.windRatio,
  }) : super(repaint: repaint);

  final WeatherAtmosphereMode mode;
  final double Function() elapsed;
  final List<_SnowFlake> flakes;
  final List<_SnowSpark> snowSparks;
  final List<_SnowPuff> snowPuffs;
  final Float32List snowHeights;
  final Float32List backSnowHeights;
  final double maxSnowPx;
  final List<_RainDrop> drops;
  final List<_RainSplash> rainSplashes;
  final List<_RainRipple> rainRipples;
  final double waterlinePx;
  final double windRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (mode == WeatherAtmosphereMode.snow) {
      _paintSnow(canvas, size);
    } else if (mode == WeatherAtmosphereMode.rain) {
      _paintRain(canvas, size);
    }
  }

  void _paintSnow(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final flakePaint = Paint()..style = PaintingStyle.fill;
    for (final f in flakes) {
      final radius = f.r * 1.48;
      flakePaint.shader = ui.Gradient.radial(
        Offset(f.x, f.y),
        radius,
        [
          Color.fromRGBO(255, 255, 255, f.alpha),
          Color.fromRGBO(238, 248, 255, f.alpha * 0.78),
          const Color.fromRGBO(238, 248, 255, 0),
        ],
        const [0.0, 0.65, 1.0],
      );
      canvas.drawCircle(Offset(f.x, f.y), radius, flakePaint);
    }

    final step = w / (snowHeights.length - 1);
    // Distant translucent snow ridge behind the foreground bumpy snowdrifts
    final backPath = Path()
      ..moveTo(0, h)
      ..lineTo(0, h - backSnowHeights[0]);
    for (var i = 0; i < backSnowHeights.length - 1; i++) {
      final x0 = i * step, y0 = h - backSnowHeights[i];
      final x1 = (i + 1) * step, y1 = h - backSnowHeights[i + 1];
      final mx = (x0 + x1) * 0.5, my = (y0 + y1) * 0.5;
      backPath.quadraticBezierTo(x0, y0, mx, my);
    }
    backPath
      ..lineTo(w, h - backSnowHeights.last)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      backPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h - maxSnowPx),
          Offset(0, h),
          const [
            Color.fromRGBO(218, 234, 248, 0.54),
            Color.fromRGBO(176, 200, 222, 0.42),
            Color.fromRGBO(142, 168, 194, 0.34),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    final fillPath = Path()
      ..moveTo(0, h)
      ..lineTo(0, h - snowHeights[0]);
    final crestPath = Path()..moveTo(0, h - snowHeights[0]);
    for (var i = 0; i < snowHeights.length - 1; i++) {
      final x0 = i * step, y0 = h - snowHeights[i];
      final x1 = (i + 1) * step, y1 = h - snowHeights[i + 1];
      final mx = (x0 + x1) * 0.5, my = (y0 + y1) * 0.5;
      fillPath.quadraticBezierTo(x0, y0, mx, my);
      crestPath.quadraticBezierTo(x0, y0, mx, my);
    }
    fillPath
      ..lineTo(w, h - snowHeights.last)
      ..lineTo(w, h)
      ..close();
    crestPath.lineTo(w, h - snowHeights.last);

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h - maxSnowPx),
          Offset(0, h),
          const [
            Color.fromRGBO(250, 253, 255, 0.96),
            Color.fromRGBO(220, 235, 248, 0.93),
            Color.fromRGBO(168, 194, 218, 0.88),
          ],
          const [0.0, 0.48, 1.0],
        ),
    );
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color.fromRGBO(255, 255, 255, 0.96),
    );

    final puffPaint = Paint()..style = PaintingStyle.fill;
    for (final p in snowPuffs) {
      final t = (p.age / p.duration).clamp(0.0, 1.0);
      final ease = 1.0 - (1.0 - t) * (1.0 - t);
      final rx = p.r * (1.4 + ease * 4.2);
      final ry = p.r * (0.9 - ease * 0.55);
      final a = p.alpha * (1.0 - t) * (1.0 - t);
      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.scale(1.0, math.max(0.18, ry / rx));
      puffPaint.shader = ui.Gradient.radial(
        Offset.zero,
        rx,
        [
          Color.fromRGBO(255, 255, 255, a),
          Color.fromRGBO(225, 244, 255, a * 0.55),
          const Color.fromRGBO(225, 244, 255, 0),
        ],
        const [0.0, 0.65, 1.0],
      );
      canvas.drawCircle(Offset.zero, rx, puffPaint);
      canvas.restore();
    }

    final sparkPaint = Paint()..style = PaintingStyle.fill;
    for (final s in snowSparks) {
      final fade = (1.0 - s.age / s.life).clamp(0.0, 1.0);
      sparkPaint.color = Color.fromRGBO(255, 255, 255, s.alpha * fade);
      canvas.drawCircle(Offset(s.x, s.y), s.r, sparkPaint);
    }
  }

  void _paintRain(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final topY = h - waterlinePx;

    // 1. Soft wet sheen along bottom edge
    canvas.drawRect(
      Rect.fromLTWH(0, topY, w, waterlinePx),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, topY),
          Offset(0, h),
          const [
            Color.fromRGBO(204, 228, 240, 0.03),
            Color.fromRGBO(212, 234, 244, 0.18),
            Color.fromRGBO(176, 206, 224, 0.30),
            Color.fromRGBO(145, 180, 202, 0.40),
          ],
          const [0.0, 0.32, 0.75, 1.0],
        ),
    );

    final tNow = elapsed();
    final rimPath = Path()..moveTo(0, topY + 1.5);
    const segs = 48;
    for (var i = 1; i <= segs; i++) {
      final x = (i / segs) * w;
      final shimmer =
          math.sin(i * 0.55 + tNow * 1.4) * 0.45 +
          math.cos(i * 1.1 - tNow * 0.9) * 0.30;
      rimPath.lineTo(x, topY + 1.5 + shimmer);
    }
    canvas.drawPath(
      rimPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color.fromRGBO(232, 246, 255, 0.38),
    );

    // 2. Calm slanted rain streaks
    final dropPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final d in drops) {
      final tailX = d.x - d.len * windRatio;
      final tailY = d.y - d.len;
      dropPaint
        ..strokeWidth = d.width
        ..shader = ui.Gradient.linear(
          Offset(tailX, tailY),
          Offset(d.x, d.y),
          [
            const Color.fromRGBO(210, 234, 250, 0),
            Color.fromRGBO(225, 242, 255, d.alpha * 0.7),
            Color.fromRGBO(248, 253, 255, d.alpha),
          ],
          const [0.0, 0.65, 1.0],
        );
      canvas.drawLine(Offset(tailX, tailY), Offset(d.x, d.y), dropPaint);
    }

    // 3. Slow meditative water ripples
    final ripplePaint = Paint()..style = PaintingStyle.stroke;
    for (final rp in rainRipples) {
      if (rp.age < rp.delay) continue;
      final t = ((rp.age - rp.delay) / rp.duration).clamp(0.0, 1.0);
      final ease = 1.0 - math.pow(1.0 - t, 2.2).toDouble();
      final rx = 2.0 + ease * rp.maxRx;
      final ry = math.max(1.0, rx * 0.22);
      final a = rp.alpha * (1.0 - t) * (1.0 - t);
      ripplePaint
        ..strokeWidth = math.max(0.6, 1.35 * (1.0 - t * 0.5))
        ..color = Color.fromRGBO(235, 248, 255, a);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(rp.x, rp.y),
          width: rx * 2,
          height: ry * 2,
        ),
        ripplePaint,
      );
    }

    // 4. Gentle bouncing water droplets
    final splashPaint = Paint()..style = PaintingStyle.fill;
    for (final s in rainSplashes) {
      final fade = (1.0 - s.age / s.life).clamp(0.0, 1.0);
      splashPaint.color = Color.fromRGBO(242, 250, 255, s.alpha * fade);
      canvas.drawCircle(Offset(s.x, s.y), s.r, splashPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WeatherPainter oldDelegate) =>
      oldDelegate.mode != mode;
}
