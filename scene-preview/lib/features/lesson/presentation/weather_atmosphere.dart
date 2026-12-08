import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

enum WeatherAtmosphereMode {
  none,
  snow,
  rain,
  meteor,
  sakura,
  autumn,
  lantern,
  ocean,
  jellyfish,
}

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
    this.gustPulse = 0,
  });

  final WeatherAtmosphereMode mode;
  final bool paused;

  /// Normalized horizontal device tilt in [-1.0, 1.0] for Snow Globe drift.
  final double tiltX;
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

  // Meteor shower state (same museum-grade particle craft as snow)
  final List<_BgStar> _bgStars = [];
  final List<_ShowerMeteor> _meteors = [];
  final List<_MeteorCrumb> _meteorCrumbs = [];
  double _nextMeteorAt = 0.25;

  // Sakura & Autumn leaf state
  final List<_DriftLeaf> _leaves = [];
  final List<_RestedLeaf> _restedLeaves = [];

  // Sky Lantern state
  final List<_SkyLantern> _lanterns = [];

  // Moonlit Ocean state
  final List<_OceanFoam> _oceanFoams = [];
  double _tidePhase = 0;

  // Deep-sea Micro-Jellyfish state
  final List<_Jellyfish> _jellies = [];
  final List<_SeaBubble> _seaBubbles = [];

  Size _size = Size.zero;
  Duration? _lastTick;
  double _elapsed = 0;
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
      } else if (widget.mode == WeatherAtmosphereMode.meteor) {
        _bgStars.clear();
        _meteors.clear();
        _meteorCrumbs.clear();
        _nextMeteorAt = _elapsed + 0.18;
      } else if (widget.mode == WeatherAtmosphereMode.sakura ||
          widget.mode == WeatherAtmosphereMode.autumn) {
        _leaves.clear();
        _restedLeaves.clear();
      } else if (widget.mode == WeatherAtmosphereMode.lantern) {
        _bgStars.clear();
        _lanterns.clear();
      } else if (widget.mode == WeatherAtmosphereMode.ocean) {
        _bgStars.clear();
        _oceanFoams.clear();
        _tidePhase = 0;
      } else if (widget.mode == WeatherAtmosphereMode.jellyfish) {
        _jellies.clear();
        _seaBubbles.clear();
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

  void _liftSnowGust() {
    final r = _gustRandom;
    final count = 14 + r.nextInt(5);
    final center = .30 + (r.nextDouble() - .5) * .12;
    for (var i = 0; i < count; i++) {
      final spread = (r.nextDouble() - .5) * .34;
      final x = _size.width * (center + spread);
      final life = .65 + r.nextDouble() * .40;
      _snowSparks.add(
        _SnowSpark(
          x: x,
          y: _size.height - _snowHeightAt(x) - .8,
          vx: 13 + r.nextDouble() * 26 + spread * 68,
          vy: -_gustGravity * life * .60,
          r: .54 + r.nextDouble() * .72,
          alpha: .25 + r.nextDouble() * .29,
          life: life,
          gust: true,
        ),
      );
    }
  }

  void _stepSnow(double dt) {
    if (_gustPending) {
      _gustPending = false;
      _liftSnowGust();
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

  // ==================== METEOR SHOWER ENGINE ====================
  void _initStars() {
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    for (var i = 0; i < 28; i++) {
      final tint = i % 5 == 0
          ? const Color(0xFFFFE9C8)
          : i % 3 == 0
          ? const Color(0xFFCDEEFF)
          : const Color(0xFFF4F8FF);
      _bgStars.add(
        _BgStar(
          x: (0.04 + _rng.nextDouble() * 0.92) * w,
          y: (0.04 + math.pow(_rng.nextDouble(), 1.35).toDouble() * 0.68) * h,
          r: 0.38 + _rng.nextDouble() * 0.50,
          baseAlpha: 0.18 + _rng.nextDouble() * 0.34,
          twinkleFreq: 0.7 + _rng.nextDouble() * 1.4,
          twinklePhase: _rng.nextDouble() * math.pi * 2,
          color: tint,
        ),
      );
    }
  }

  void _spawnShowerMeteor({required bool hero}) {
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    // Natural radiant-point perspective from upper-right sky
    final startX = w * (0.28 + _rng.nextDouble() * 0.80);
    final startY = h * (-0.06 + _rng.nextDouble() * 0.36);
    final angle =
        (hero ? 0.42 : 0.38) +
        (_rng.nextDouble() - 0.5) * 0.12 -
        tilt * 0.14;
    final speed = (hero ? 240.0 : 180.0) + _rng.nextDouble() * 135.0;
    final tint = _rng.nextDouble() < 0.25
        ? const Color(0xFFFFE5BC) // Warm champagne stardust
        : _rng.nextDouble() < 0.60
        ? const Color(0xFFCFF2FF) // Crisp ice-blue meteor
        : const Color(0xFFF6FAFF); // Pure silver-white
    _meteors.add(
      _ShowerMeteor(
        x: startX,
        y: startY,
        vx: -math.cos(angle) * speed,
        vy: math.sin(angle) * speed,
        tailLen: (hero ? 95.0 : 58.0) + _rng.nextDouble() * 62.0,
        radius: (hero ? 0.85 : 0.58) + _rng.nextDouble() * 0.34,
        life: (hero ? 1.05 : 0.78) + _rng.nextDouble() * 0.55,
        color: tint,
      ),
    );
  }

  void _stepMeteor(double dt) {
    if (_bgStars.isEmpty) _initStars();
    if (_elapsed >= _nextMeteorAt) {
      final burst = _rng.nextDouble() < 0.26 ? (2 + _rng.nextInt(2)) : 1;
      for (var k = 0; k < burst; k++) {
        _spawnShowerMeteor(hero: k == 0 && _rng.nextDouble() < 0.55);
      }
      _nextMeteorAt = _elapsed + 0.75 + _rng.nextDouble() * 1.45;
    }

    for (var i = _meteors.length - 1; i >= 0; i--) {
      final m = _meteors[i];
      m.age += dt;
      if (m.age >= m.life) {
        _meteors.removeAt(i);
        continue;
      }
      m.x += m.vx * dt;
      m.y += m.vy * dt;
      final t = (m.age / m.life).clamp(0.0, 1.0);
      if (t > 0.12 && t < 0.85 && _rng.nextDouble() < 0.42) {
        _meteorCrumbs.add(
          _MeteorCrumb(
            x: m.x + (_rng.nextDouble() - 0.5) * 2.2,
            y: m.y + (_rng.nextDouble() - 0.5) * 2.2,
            vx: m.vx * 0.06 + (_rng.nextDouble() - 0.5) * 10.0,
            vy: m.vy * 0.06 + 6.0 + _rng.nextDouble() * 10.0,
            r: 0.36 + _rng.nextDouble() * 0.32,
            life: 0.42 + _rng.nextDouble() * 0.42,
            phase: _rng.nextDouble() * math.pi * 2,
            color: m.color,
          ),
        );
      }
    }

    for (var i = _meteorCrumbs.length - 1; i >= 0; i--) {
      final c = _meteorCrumbs[i];
      c.age += dt;
      if (c.age >= c.life) {
        _meteorCrumbs.removeAt(i);
        continue;
      }
      c.x += c.vx * dt;
      c.y += c.vy * dt;
    }
  }

  // ==================== SAKURA & AUTUMN LEAF ENGINE ====================
  _DriftLeaf _createLeaf({required bool randomY, required bool autumn}) {
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    final z = 0.28 + _rng.nextDouble() * 0.72;
    final palette = autumn
        ? const [
            Color(0xFFD99559), // Warm caramel
            Color(0xFFC87D4B), // Amber maple
            Color(0xFFE5B870), // Pale dried gold
            Color(0xFFB86B43), // Deep cinnamon
          ]
        : const [
            Color(0xFFFFE6EE), // Soft petal white-pink
            Color(0xFFFFD4E2), // Delicate sakura pink
            Color(0xFFFFF2F6), // Translucent blossom white
          ];
    return _DriftLeaf(
      x: _rng.nextDouble() * w,
      y: randomY ? _rng.nextDouble() * (h - 14) : -12 - _rng.nextDouble() * 48,
      z: z,
      size: (autumn ? 4.2 : 3.2) + z * (autumn ? 3.4 : 2.3),
      vy: (autumn ? 19.0 : 16.0) + z * (autumn ? 20.0 : 18.0),
      windX: (autumn ? 10.0 : 14.0) + _rng.nextDouble() * 14.0,
      swayAmp: (autumn ? 26.0 : 18.0) + _rng.nextDouble() * 16.0,
      swayFreq: (autumn ? 1.1 : 1.45) + _rng.nextDouble() * 0.85,
      phase: _rng.nextDouble() * math.pi * 2,
      rot: _rng.nextDouble() * math.pi * 2,
      rotSpeed: (_rng.nextDouble() - 0.5) * 2.4,
      flipPhase: _rng.nextDouble() * math.pi * 2,
      flipSpeed: 1.8 + _rng.nextDouble() * 2.2,
      alpha: 0.42 + z * 0.48,
      color: palette[_rng.nextInt(palette.length)],
      autumn: autumn,
    );
  }

  void _stepLeaves(double dt, {required bool autumn}) {
    final target = autumn ? 22 : 34;
    while (_leaves.length < target) {
      _leaves.add(_createLeaf(randomY: true, autumn: autumn));
    }
    final w = _size.width, h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    for (var i = 0; i < _leaves.length; i++) {
      final l = _leaves[i];
      final sway = math.sin(_elapsed * l.swayFreq + l.phase);
      l.x += (l.windX + sway * l.swayAmp + tilt * (28 + l.z * 26)) * dt;
      l.y += (l.vy + math.cos(_elapsed * l.swayFreq + l.phase) * 5.0) * dt;
      l.rot += (l.rotSpeed + sway * 0.8) * dt;
      l.flipPhase += l.flipSpeed * dt;
      if (l.x > w + 16) l.x = -14;
      if (l.x < -16) l.x = w + 14;
      if (l.y >= h - 4.0) {
        if (_restedLeaves.length < 26) {
          _restedLeaves.add(
            _RestedLeaf(
              x: l.x,
              y: h - 2.2 - _rng.nextDouble() * 3.5,
              vx: (l.windX * 0.55 + tilt * 14.0),
              size: l.size * 0.92,
              rot: l.rot,
              alpha: l.alpha * 0.88,
              life: 5.5 + _rng.nextDouble() * 4.5,
              color: l.color,
              autumn: autumn,
            ),
          );
        }
        _leaves[i] = _createLeaf(randomY: false, autumn: autumn);
      }
    }
    for (var i = _restedLeaves.length - 1; i >= 0; i--) {
      final r = _restedLeaves[i];
      r.age += dt;
      if (r.age >= r.life) {
        _restedLeaves.removeAt(i);
        continue;
      }
      r.vx *= math.exp(-3.2 * dt);
      r.x += r.vx * dt;
    }
  }

  // ==================== SKY LANTERNS ENGINE ====================
  _SkyLantern _createLantern({required bool randomY}) {
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    final z = 0.22 + math.pow(_rng.nextDouble(), 1.35).toDouble() * 0.78;
    return _SkyLantern(
      x: (0.06 + _rng.nextDouble() * 0.88) * w,
      y: randomY ? (0.12 + _rng.nextDouble() * 0.92) * h : h + 14 + _rng.nextDouble() * 36,
      z: z,
      width: 4.4 + z * 6.4,
      height: 5.8 + z * 8.4,
      vy: -(9.5 + z * 13.5),
      swayAmp: 5.0 + (1.0 - z) * 6.0,
      swayFreq: 0.42 + _rng.nextDouble() * 0.45,
      phase: _rng.nextDouble() * math.pi * 2,
      flickerFreq: 6.0 + _rng.nextDouble() * 5.0,
    );
  }

  void _stepLanterns(double dt) {
    if (_bgStars.isEmpty) _initStars();
    const target = 11;
    while (_lanterns.length < target) {
      _lanterns.add(_createLantern(randomY: true));
    }
    final w = _size.width;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    for (var i = 0; i < _lanterns.length; i++) {
      final l = _lanterns[i];
      l.y += l.vy * dt;
      l.x +=
          (math.sin(_elapsed * l.swayFreq + l.phase) * l.swayAmp +
              tilt * (14 + l.z * 12)) *
          dt;
      if (l.x < -16) l.x = w + 14;
      if (l.x > w + 16) l.x = -14;
      if (l.y < -20) {
        _lanterns[i] = _createLantern(randomY: false);
      }
    }
  }

  // ==================== MOONLIT OCEAN TIDE ENGINE ====================
  void _stepOcean(double dt) {
    if (_bgStars.isEmpty) _initStars();
    _tidePhase += dt * 0.62;
    final w = _size.width, h = _size.height;
    final surge = 0.5 + 0.5 * math.sin(_tidePhase);
    // Spawn delicate pinpoint sea-foam sparkles along wave crest
    if (_oceanFoams.length < 28 && _rng.nextDouble() < 0.35 + surge * 0.30) {
      final x = _rng.nextDouble() * w;
      final waveH = 10.0 + surge * 11.5 + math.sin(x * 0.02 + _tidePhase) * 2.2;
      _oceanFoams.add(
        _OceanFoam(
          x: x,
          y: h - waveH + (_rng.nextDouble() - 0.5) * 3.0,
          vx: (_rng.nextDouble() - 0.5) * 6.0,
          vy: (0.4 - surge) * 5.5,
          r: 0.42 + _rng.nextDouble() * 0.55,
          life: 1.1 + _rng.nextDouble() * 1.1,
        ),
      );
    }
    for (var i = _oceanFoams.length - 1; i >= 0; i--) {
      final f = _oceanFoams[i];
      f.age += dt;
      if (f.age >= f.life) {
        _oceanFoams.removeAt(i);
        continue;
      }
      f.x += f.vx * dt;
      f.y += f.vy * dt;
    }
  }

  // ==================== DEEP-SEA MICRO-JELLYFISH ENGINE ====================
  _Jellyfish _createJelly({required bool randomY}) {
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    final z = 0.35 + _rng.nextDouble() * 0.65;
    return _Jellyfish(
      x: (0.10 + _rng.nextDouble() * 0.80) * w,
      y: randomY ? (0.18 + _rng.nextDouble() * 0.72) * h : h + 28,
      z: z,
      bellR: 7.5 + z * 6.5,
      pulseFreq: 1.15 + _rng.nextDouble() * 0.45,
      phase: _rng.nextDouble() * math.pi * 2,
      driftX: (_rng.nextDouble() - 0.5) * 7.5,
      alpha: 0.32 + z * 0.36,
    );
  }

  void _stepJellyfish(double dt) {
    const jellyCount = 4;
    while (_jellies.length < jellyCount) {
      _jellies.add(_createJelly(randomY: true));
    }
    final w = _size.width, h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    for (var i = 0; i < _jellies.length; i++) {
      final j = _jellies[i];
      final pulse = 0.5 + 0.5 * math.sin(_elapsed * j.pulseFreq + j.phase);
      // Propulsive stroke on contraction, gentle hover on relaxation
      final rise = -(5.5 + pulse * 11.5) * (0.65 + j.z * 0.45);
      j.y += rise * dt;
      j.x += (j.driftX + math.sin(_elapsed * 0.5 + j.phase) * 4.5 + tilt * 14.0) * dt;
      if (j.x < -20) j.x = w + 18;
      if (j.x > w + 20) j.x = -18;
      if (j.y < -36) _jellies[i] = _createJelly(randomY: false);
    }
    if (_seaBubbles.length < 16 && _rng.nextDouble() < 0.20) {
      _seaBubbles.add(
        _SeaBubble(
          x: _rng.nextDouble() * w,
          y: h + 4,
          vy: -(14.0 + _rng.nextDouble() * 18.0),
          r: 0.55 + _rng.nextDouble() * 1.15,
          phase: _rng.nextDouble() * math.pi * 2,
          alpha: 0.22 + _rng.nextDouble() * 0.30,
        ),
      );
    }
    for (var i = _seaBubbles.length - 1; i >= 0; i--) {
      final b = _seaBubbles[i];
      b.y += b.vy * dt;
      b.x += (math.sin(_elapsed * 2.2 + b.phase) * 5.0 + tilt * 10.0) * dt;
      if (b.y < -8) _seaBubbles.removeAt(i);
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
    switch (widget.mode) {
      case WeatherAtmosphereMode.none:
        break;
      case WeatherAtmosphereMode.snow:
        _stepSnow(dt);
      case WeatherAtmosphereMode.rain:
        _stepRain(dt);
      case WeatherAtmosphereMode.meteor:
        _stepMeteor(dt);
      case WeatherAtmosphereMode.sakura:
        _stepLeaves(dt, autumn: false);
      case WeatherAtmosphereMode.autumn:
        _stepLeaves(dt, autumn: true);
      case WeatherAtmosphereMode.lantern:
        _stepLanterns(dt);
      case WeatherAtmosphereMode.ocean:
        _stepOcean(dt);
      case WeatherAtmosphereMode.jellyfish:
        _stepJellyfish(dt);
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
                bgStars: _bgStars,
                meteors: _meteors,
                meteorCrumbs: _meteorCrumbs,
                leaves: _leaves,
                restedLeaves: _restedLeaves,
                lanterns: _lanterns,
                oceanFoams: _oceanFoams,
                tidePhase: () => _tidePhase,
                jellies: _jellies,
                seaBubbles: _seaBubbles,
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
  });
  double x, y, vx, vy, age = 0;
  final double r, alpha, life;
  final bool gust;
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

class _BgStar {
  _BgStar({
    required this.x,
    required this.y,
    required this.r,
    required this.baseAlpha,
    required this.twinkleFreq,
    required this.twinklePhase,
    required this.color,
  });
  final double x, y, r, baseAlpha, twinkleFreq, twinklePhase;
  final Color color;
}

class _ShowerMeteor {
  _ShowerMeteor({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.tailLen,
    required this.radius,
    required this.life,
    required this.color,
  });
  double x, y, age = 0;
  final double vx, vy, tailLen, radius, life;
  final Color color;
}

class _MeteorCrumb {
  _MeteorCrumb({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.r,
    required this.life,
    required this.phase,
    required this.color,
  });
  double x, y, age = 0;
  final double vx, vy, r, life, phase;
  final Color color;
}

class _DriftLeaf {
  _DriftLeaf({
    required this.x,
    required this.y,
    required this.z,
    required this.size,
    required this.vy,
    required this.windX,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.rot,
    required this.rotSpeed,
    required this.flipPhase,
    required this.flipSpeed,
    required this.alpha,
    required this.color,
    required this.autumn,
  });
  double x, y, rot, flipPhase;
  final double z, size, vy, windX, swayAmp, swayFreq, phase, rotSpeed, flipSpeed, alpha;
  final Color color;
  final bool autumn;
}

class _RestedLeaf {
  _RestedLeaf({
    required this.x,
    required this.y,
    required this.vx,
    required this.size,
    required this.rot,
    required this.alpha,
    required this.life,
    required this.color,
    required this.autumn,
  });
  double x, y, vx, age = 0;
  final double size, rot, alpha, life;
  final Color color;
  final bool autumn;
}

class _SkyLantern {
  _SkyLantern({
    required this.x,
    required this.y,
    required this.z,
    required this.width,
    required this.height,
    required this.vy,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.flickerFreq,
  });
  double x, y;
  final double z, width, height, vy, swayAmp, swayFreq, phase, flickerFreq;
}

class _OceanFoam {
  _OceanFoam({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.r,
    required this.life,
  });
  double x, y, age = 0;
  final double vx, vy, r, life;
}

class _Jellyfish {
  _Jellyfish({
    required this.x,
    required this.y,
    required this.z,
    required this.bellR,
    required this.pulseFreq,
    required this.phase,
    required this.driftX,
    required this.alpha,
  });
  double x, y;
  final double z, bellR, pulseFreq, phase, driftX, alpha;
}

class _SeaBubble {
  _SeaBubble({
    required this.x,
    required this.y,
    required this.vy,
    required this.r,
    required this.phase,
    required this.alpha,
  });
  double x, y;
  final double vy, r, phase, alpha;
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
    required this.bgStars,
    required this.meteors,
    required this.meteorCrumbs,
    required this.leaves,
    required this.restedLeaves,
    required this.lanterns,
    required this.oceanFoams,
    required this.tidePhase,
    required this.jellies,
    required this.seaBubbles,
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
  final List<_BgStar> bgStars;
  final List<_ShowerMeteor> meteors;
  final List<_MeteorCrumb> meteorCrumbs;
  final List<_DriftLeaf> leaves;
  final List<_RestedLeaf> restedLeaves;
  final List<_SkyLantern> lanterns;
  final List<_OceanFoam> oceanFoams;
  final double Function() tidePhase;
  final List<_Jellyfish> jellies;
  final List<_SeaBubble> seaBubbles;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    switch (mode) {
      case WeatherAtmosphereMode.none:
        break;
      case WeatherAtmosphereMode.snow:
        _paintSnow(canvas, size);
      case WeatherAtmosphereMode.rain:
        _paintRain(canvas, size);
      case WeatherAtmosphereMode.meteor:
        _paintMeteor(canvas, size);
      case WeatherAtmosphereMode.sakura:
      case WeatherAtmosphereMode.autumn:
        _paintLeaves(canvas, size);
      case WeatherAtmosphereMode.lantern:
        _paintLanterns(canvas, size);
      case WeatherAtmosphereMode.ocean:
        _paintOcean(canvas, size);
      case WeatherAtmosphereMode.jellyfish:
        _paintJellyfish(canvas, size);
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

  void _paintMeteor(Canvas canvas, Size size) {
    final tNow = elapsed();
    final dotPaint = Paint()..style = PaintingStyle.fill;

    // 1. Delicate pinpoint background starfield (zero muddy blur)
    for (final star in bgStars) {
      final pulse =
          0.62 + 0.38 * math.sin(tNow * star.twinkleFreq + star.twinklePhase);
      dotPaint.color = star.color.withValues(alpha: star.baseAlpha * pulse);
      canvas.drawCircle(Offset(star.x, star.y), star.r, dotPaint);
    }

    // 2. Trailing micro-stardust crumbs
    for (final c in meteorCrumbs) {
      final t = (c.age / c.life).clamp(0.0, 1.0);
      final twinkle = 0.60 + 0.40 * math.sin(c.age * 16.0 + c.phase);
      final a = (1.0 - t) * (1.0 - t) * 0.72 * twinkle;
      if (a <= 0.01) continue;
      dotPaint.color = c.color.withValues(alpha: a);
      canvas.drawCircle(Offset(c.x, c.y), c.r * (1.0 - t * 0.35), dotPaint);
    }

    // 3. Razor-sharp shooting meteors with silky tapered trails
    final trailPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final coronaPaint = Paint()..style = PaintingStyle.fill;

    for (final m in meteors) {
      final t = (m.age / m.life).clamp(0.0, 1.0);
      final alpha =
          (t / 0.14).clamp(0.0, 1.0) *
          math.pow(1.0 - ((t - 0.14) / 0.86).clamp(0.0, 1.0), 1.35).toDouble();
      if (alpha <= 0.015) continue;

      final speed = math.sqrt(m.vx * m.vx + m.vy * m.vy);
      if (speed <= 0.001) continue;
      final ux = m.vx / speed, uy = m.vy / speed;
      final curTail = m.tailLen * (0.45 + 0.55 * math.sin(t * math.pi));
      final head = Offset(m.x, m.y);
      final tail = Offset(m.x - ux * curTail, m.y - uy * curTail);

      trailPaint
        ..strokeWidth = 0.45 + m.radius * 0.72
        ..shader = ui.Gradient.linear(
          head,
          tail,
          [
            Colors.white.withValues(alpha: alpha * 0.90),
            m.color.withValues(alpha: alpha * 0.45),
            m.color.withValues(alpha: 0),
          ],
          const [0.0, 0.36, 1.0],
        );
      canvas.drawLine(head, tail, trailPaint);

      // Ultra-tight subtle corona + pinpoint white-hot core
      final coronaR = m.radius * 1.85;
      coronaPaint.shader = ui.Gradient.radial(
        head,
        coronaR,
        [m.color.withValues(alpha: alpha * 0.38), m.color.withValues(alpha: 0)],
        const [0.0, 1.0],
      );
      canvas.drawCircle(head, coronaR, coronaPaint);

      dotPaint.color = Colors.white.withValues(alpha: math.min(0.98, alpha));
      canvas.drawCircle(head, m.radius, dotPaint);
    }
  }

  void _drawPetalOrLeaf(
    Canvas canvas,
    double size,
    Color color,
    double alpha, {
    required bool autumn,
  }) {
    final fill = Paint()
      ..style = PaintingStyle.fill
      ..color = color.withValues(alpha: alpha);
    final path = Path();
    if (!autumn) {
      // Delicate notched sakura petal silhouette
      path
        ..moveTo(0, -size)
        ..cubicTo(size * 0.72, -size * 0.65, size * 0.78, size * 0.45, 0, size * 0.88)
        ..cubicTo(-size * 0.78, size * 0.45, -size * 0.72, -size * 0.65, 0, -size)
        ..close();
    } else {
      // Tapered autumn leaf silhouette with central vein
      path
        ..moveTo(0, -size * 1.15)
        ..quadraticBezierTo(size * 0.85, -size * 0.15, 0, size * 1.05)
        ..quadraticBezierTo(-size * 0.85, -size * 0.15, 0, -size * 1.15)
        ..close();
    }
    canvas.drawPath(path, fill);
    if (autumn) {
      canvas.drawLine(
        Offset(0, -size * 0.8),
        Offset(0, size * 0.85),
        Paint()
          ..strokeWidth = 0.55
          ..color = const Color(0xFFFFE5B8).withValues(alpha: alpha * 0.45),
      );
    }
  }

  void _paintLeaves(Canvas canvas, Size size) {
    for (final r in restedLeaves) {
      final t = (r.age / r.life).clamp(0.0, 1.0);
      final fade = t > 0.72 ? (1.0 - (t - 0.72) / 0.28) : 1.0;
      canvas.save();
      canvas.translate(r.x, r.y);
      canvas.rotate(r.rot);
      canvas.scale(1.0, 0.42);
      _drawPetalOrLeaf(canvas, r.size, r.color, r.alpha * fade, autumn: r.autumn);
      canvas.restore();
    }
    for (final l in leaves) {
      final flip = 0.28 + 0.72 * math.sin(l.flipPhase).abs();
      canvas.save();
      canvas.translate(l.x, l.y);
      canvas.rotate(l.rot);
      canvas.scale(1.0, flip);
      _drawPetalOrLeaf(canvas, l.size, l.color, l.alpha, autumn: l.autumn);
      canvas.restore();
    }
  }

  void _paintLanterns(Canvas canvas, Size size) {
    final tNow = elapsed();
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (final star in bgStars) {
      final pulse =
          0.62 + 0.38 * math.sin(tNow * star.twinkleFreq + star.twinklePhase);
      dotPaint.color = star.color.withValues(alpha: star.baseAlpha * 0.75 * pulse);
      canvas.drawCircle(Offset(star.x, star.y), star.r, dotPaint);
    }

    final h = size.height;
    for (final l in lanterns) {
      // Shrink slightly & fade gently as lantern ascends into the far sky
      final heightNorm = (l.y / math.max(1.0, h)).clamp(0.0, 1.0);
      final scale = 0.52 + 0.48 * heightNorm;
      final fade = (heightNorm / 0.14).clamp(0.0, 1.0) * (0.45 + 0.55 * l.z);
      final w = l.width * scale, lh = l.height * scale;
      final flicker = 0.86 + 0.14 * math.sin(tNow * l.flickerFreq + l.phase);

      // Tight warm amber candle aura (never muddy)
      final auraR = lh * 1.45;
      canvas.drawCircle(
        Offset(l.x, l.y),
        auraR,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(l.x, l.y),
            auraR,
            [
              Color.fromRGBO(255, 194, 112, 0.28 * fade * flicker),
              const Color.fromRGBO(255, 160, 72, 0),
            ],
            const [0.0, 1.0],
          ),
      );

      // Tapered paper lantern silhouette
      final body = Path()
        ..moveTo(l.x - w * 0.42, l.y - lh * 0.5)
        ..quadraticBezierTo(l.x, l.y - lh * 0.62, l.x + w * 0.42, l.y - lh * 0.5)
        ..lineTo(l.x + w * 0.30, l.y + lh * 0.46)
        ..lineTo(l.x - w * 0.30, l.y + lh * 0.46)
        ..close();
      canvas.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(l.x, l.y - lh * 0.55),
            Offset(l.x, l.y + lh * 0.48),
            [
              Color.fromRGBO(255, 164, 82, 0.72 * fade),
              Color.fromRGBO(255, 224, 152, 0.90 * fade * flicker),
            ],
          ),
      );

      // Pinpoint flame core at bottom center
      dotPaint.color = Color.fromRGBO(255, 250, 232, 0.95 * fade * flicker);
      canvas.drawCircle(Offset(l.x, l.y + lh * 0.28), math.max(0.65, w * 0.14), dotPaint);
    }
  }

  void _paintOcean(Canvas canvas, Size size) {
    final tNow = elapsed();
    final w = size.width, h = size.height;
    final phase = tidePhase();
    final surge = 0.5 + 0.5 * math.sin(phase);

    // Subtle upper night stars
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (final star in bgStars) {
      final pulse =
          0.65 + 0.35 * math.sin(tNow * star.twinkleFreq + star.twinklePhase);
      dotPaint.color = star.color.withValues(alpha: star.baseAlpha * 0.62 * pulse);
      canvas.drawCircle(Offset(star.x, star.y), star.r, dotPaint);
    }

    // Two gentle overlapping translucent moonlit waves along bottom edge
    for (var layer = 0; layer < 2; layer++) {
      final amp = layer == 0 ? (12.0 + surge * 11.0) : (8.5 + (1 - surge) * 8.0);
      final freq = layer == 0 ? 0.014 : 0.021;
      final shift = layer == 0 ? phase : -phase * 0.8 + 1.4;
      final wavePath = Path()..moveTo(0, h);
      final crestPath = Path();
      const segs = 64;
      for (var i = 0; i <= segs; i++) {
        final x = (i / segs) * w;
        final y =
            h -
            amp -
            math.sin(x * freq + shift) * (layer == 0 ? 2.6 : 1.9) -
            math.cos(x * freq * 2.1 - shift * 0.7) * 1.1;
        wavePath.lineTo(x, y);
        if (i == 0) {
          crestPath.moveTo(x, y);
        } else {
          crestPath.lineTo(x, y);
        }
      }
      wavePath
        ..lineTo(w, h)
        ..close();

      canvas.drawPath(
        wavePath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, h - 26),
            Offset(0, h),
            layer == 0
                ? const [
                    Color.fromRGBO(186, 224, 240, 0.24),
                    Color.fromRGBO(124, 168, 196, 0.36),
                  ]
                : const [
                    Color.fromRGBO(216, 242, 250, 0.30),
                    Color.fromRGBO(146, 190, 214, 0.44),
                  ],
          ),
      );
      canvas.drawPath(
        crestPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = layer == 0 ? 0.9 : 1.15
          ..color = Color.fromRGBO(236, 250, 255, layer == 0 ? 0.36 : 0.62),
      );
    }

    // Moonlit silver shimmer lines dancing on the water surface
    final shimmerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 10; i++) {
      final y = h - 3.5 - i * 1.65;
      final cx = w * (0.48 + math.sin(tNow * 0.9 + i * 1.1) * 0.18);
      final halfLen = (6.0 + (10 - i) * 1.8) * (0.6 + 0.4 * math.sin(tNow * 2.1 + i));
      final a = (0.14 + 0.24 * math.sin(tNow * 1.8 + i * 0.9).abs()) * (1 - i / 12);
      shimmerPaint
        ..strokeWidth = 0.75
        ..color = Color.fromRGBO(242, 252, 255, a);
      canvas.drawLine(Offset(cx - halfLen, y), Offset(cx + halfLen, y), shimmerPaint);
    }

    // Pinpoint foam droplets
    for (final f in oceanFoams) {
      final t = (f.age / f.life).clamp(0.0, 1.0);
      final a = (1.0 - t) * (1.0 - t) * 0.68;
      dotPaint.color = Color.fromRGBO(244, 252, 255, a);
      canvas.drawCircle(Offset(f.x, f.y), f.r, dotPaint);
    }
  }

  void _paintJellyfish(Canvas canvas, Size size) {
    final tNow = elapsed();
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Fine rising sea bubbles
    for (final b in seaBubbles) {
      strokePaint
        ..strokeWidth = 0.65
        ..color = Color.fromRGBO(222, 246, 255, b.alpha);
      canvas.drawCircle(Offset(b.x, b.y), b.r, strokePaint);
    }

    // Delicate translucent hair-line micro-jellyfish
    for (final j in jellies) {
      final pulse = math.sin(tNow * j.pulseFreq + j.phase);
      final rx = j.bellR * (1.0 - pulse * 0.18);
      final ry = j.bellR * (0.76 + pulse * 0.16);
      final bell = Path()
        ..moveTo(j.x - rx, j.y)
        ..cubicTo(
          j.x - rx,
          j.y - ry * 1.35,
          j.x + rx,
          j.y - ry * 1.35,
          j.x + rx,
          j.y,
        )
        ..quadraticBezierTo(j.x, j.y + ry * 0.22, j.x - rx, j.y);

      canvas.drawPath(
        bell,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(j.x, j.y - ry * 0.4),
            rx * 1.2,
            [
              Color.fromRGBO(236, 252, 255, j.alpha * 0.55),
              Color.fromRGBO(178, 232, 246, j.alpha * 0.14),
            ],
          ),
      );
      strokePaint
        ..strokeWidth = 0.85
        ..color = Color.fromRGBO(240, 252, 255, j.alpha * 0.92);
      canvas.drawPath(bell, strokePaint);

      // 4 flowing hair-thin tentacles
      for (var k = 0; k < 4; k++) {
        final offset = (k - 1.5) * (rx * 0.42);
        final len = j.bellR * (1.75 + (k == 1 || k == 2 ? 0.55 : 0.0));
        final sway1 = math.sin(tNow * 2.2 + j.phase + k * 0.8) * (rx * 0.32);
        final sway2 = math.cos(tNow * 1.9 + j.phase + k * 1.1) * (rx * 0.42);
        final tentacle = Path()
          ..moveTo(j.x + offset, j.y + ry * 0.05)
          ..cubicTo(
            j.x + offset + sway1,
            j.y + len * 0.42,
            j.x + offset - sway2,
            j.y + len * 0.75,
            j.x + offset + sway1 * 0.6,
            j.y + len,
          );
        strokePaint
          ..strokeWidth = 0.55
          ..color = Color.fromRGBO(226, 248, 255, j.alpha * 0.58);
        canvas.drawPath(tentacle, strokePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WeatherPainter oldDelegate) =>
      oldDelegate.mode != mode;
}
