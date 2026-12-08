import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// V42 Snow Speaks ambient Easter Egg atmosphere modes.
/// Removed legacy `sakura` and `jellyfish`; added `bloom`, `fish`, and `puppy`.
enum WeatherAtmosphereMode {
  none,
  snow,
  rain,
  meteor,
  autumn,
  lantern,
  ocean,
  bloom,
  fish,
  puppy,
}

/// Snow Speaks ambient background weather & romantic Easter Eggs.
/// Mount inside AvatarView's Stack AFTER the studio backdrop and BEFORE
/// SceneView (same layer as LessonFireworks), so atmospheres render strictly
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

  /// Normalized horizontal device tilt in [-1.0, 1.0].
  final double tiltX;
  final int gustPulse;

  @override
  State<WeatherAtmosphere> createState() => _WeatherAtmosphereState();
}

class _WeatherAtmosphereState extends State<WeatherAtmosphere>
    with SingleTickerProviderStateMixin {
  // ---- Snow constants (VERBATIM UNTOUCHED V29 snowdrifts + V28 balanced flakes) ----
  static const int _heightBins = 144;
  static const double _maxSnowPx = 28.0;
  static const double _bounceProb = 0.48;
  static const double _sprayProb = 0.85;
  static const double _snowGravity = 260.0;
  static const double _gustGravity = 84.0;
  static const double _depositAmount = 0.55;

  // ---- Ocean 3D particle grid constants ----
  static const int _oceanCols = 56;
  static const int _oceanRows = 26;

  final _rng = math.Random(20261207);
  final _gustRandom = math.Random(32);
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);

  // 1. Snow state (VERBATIM UNTOUCHED)
  final Float32List _snowHeights = Float32List(_heightBins);
  final Float32List _snowCeiling = Float32List(_heightBins);
  final Float32List _backSnowHeights = Float32List(_heightBins);
  final List<_SnowFlake> _flakes = [];
  final List<_SnowSpark> _snowSparks = [];
  final List<_SnowPuff> _snowPuffs = [];

  // 2. Rain state ("雨没停，夜却亮了")
  final List<_RainStreak> _rainStreaks = [];
  final List<_RainImpactSpark> _rainSparks = [];
  final List<_GroundStar> _groundStars = [];

  // 3. Meteor shower state (IAU Scorpius + Pisces + Milky Way + Bolide)
  final List<_MilkyStar> _milkyStars = [];
  final List<_TwinklePhase> _scorpiusPhases = [];
  final List<_TwinklePhase> _piscesPhases = [];
  final List<_Meteor> _meteors = [];
  final List<_MeteorEmber> _meteorEmbers = [];
  double _nextMeteorIn = 0.20;
  int _meteorCount = 0;

  // 4. Autumn state (3 cantilever branches + perched leaves + 3D curved tumbling leaves)
  final List<_AutumnBranch> _branches = [];
  final List<_CurvedLeaf> _leaves = [];
  double _leafSpawnAcc = 0;

  // 5. Sky Lantern state (26 sculpted paper lanterns + rising golden thermal embers)
  final List<_SkyLantern> _lanterns = [];
  final List<_LanternEmber> _lanternEmbers = [];

  // 6. Ocean state (1,456 3D Gerstner starlight particles + 3D white sailboat)
  final List<_OceanNode> _oceanNodes = [];
  final List<_OceanSkyStar> _oceanSkyStars = [];
  final List<_BoatWake> _boatWake = [];
  double _boatWakeAcc = 0;

  // 7. Bloom state (TeamLab-style living calligraphy vines + notched silk blossoms)
  final List<_LivingVine> _vines = [];
  final List<_ShedPetal> _shedPetals = [];
  double _nextVineIn = 0.08;
  int _vineCounter = 0;

  // 8. Fish state (dynamic pods 1..7, 8-segment spine S-wave, enter & exit off-screen)
  final List<_FishEntity> _fish = [];
  final List<_FishBubble> _fishBubbles = [];
  double _nextFishWaveIn = 0.25;

  // 9. Puppy state (Teddy + Cockapoo + Husky top-down plush curls + paw prints + tiny text)
  final List<_PuppyEntity> _puppies = [];
  final List<_PawPrint> _pawPrints = [];
  final List<_BarkWord> _barkWords = [];
  double _nextPuppyIn = 0.15;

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
    _initOceanStatic();
    _initMeteorStatic();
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
      _resetForMode(widget.mode);
    }
    if (widget.mode == WeatherAtmosphereMode.snow &&
        _active &&
        widget.gustPulse > oldWidget.gustPulse) {
      _gustPending = true;
    }
    _syncTicker();
  }

  void _resetForMode(WeatherAtmosphereMode mode) {
    switch (mode) {
      case WeatherAtmosphereMode.snow:
        _initSnowbank();
        _flakes.clear();
        _snowSparks.clear();
        _snowPuffs.clear();
      case WeatherAtmosphereMode.rain:
        _rainStreaks.clear();
        _rainSparks.clear();
        _groundStars.clear();
      case WeatherAtmosphereMode.meteor:
        _meteors.clear();
        _meteorEmbers.clear();
        _nextMeteorIn = 0.18;
        _meteorCount = 0;
      case WeatherAtmosphereMode.autumn:
        _initAutumnBranches();
        _leaves.clear();
        _leafSpawnAcc = 0;
      case WeatherAtmosphereMode.lantern:
        _lanterns.clear();
        _lanternEmbers.clear();
      case WeatherAtmosphereMode.ocean:
        _boatWake.clear();
        _boatWakeAcc = 0;
      case WeatherAtmosphereMode.bloom:
        _vines.clear();
        _shedPetals.clear();
        _nextVineIn = 0.06;
        _vineCounter = 0;
      case WeatherAtmosphereMode.fish:
        _fish.clear();
        _fishBubbles.clear();
        _nextFishWaveIn = 0.20;
      case WeatherAtmosphereMode.puppy:
        _puppies.clear();
        _pawPrints.clear();
        _barkWords.clear();
        _nextPuppyIn = 0.12;
      case WeatherAtmosphereMode.none:
        break;
    }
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

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (!_active || _size.width < 10 || _size.height < 10) return;
    final dt = _lastTick == null
        ? 0.016
        : ((elapsed - _lastTick!).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    _elapsed += dt;

    switch (widget.mode) {
      case WeatherAtmosphereMode.snow:
        _stepSnow(dt);
      case WeatherAtmosphereMode.rain:
        _stepRain(dt);
      case WeatherAtmosphereMode.meteor:
        _stepMeteor(dt);
      case WeatherAtmosphereMode.autumn:
        _stepAutumn(dt);
      case WeatherAtmosphereMode.lantern:
        _stepLanterns(dt);
      case WeatherAtmosphereMode.ocean:
        _stepOcean(dt);
      case WeatherAtmosphereMode.bloom:
        _stepBloom(dt);
      case WeatherAtmosphereMode.fish:
        _stepFish(dt);
      case WeatherAtmosphereMode.puppy:
        _stepPuppy(dt);
      case WeatherAtmosphereMode.none:
        return;
    }
    _repaint.value++;
  }

  // ==================== 1. SNOW ENGINE (VERBATIM UNTOUCHED) ====================
  int get _targetFlakeCount =>
      ((_size.width * _size.height) / 4400).round().clamp(58, 96);

  void _initSnowbank() {
    for (var i = 0; i < _heightBins; i++) {
      final u = i / (_heightBins - 1);
      final edgeTaper =
          math.sin(math.min(1.0, u * 16.0) * math.pi * 0.5) *
          math.sin(math.min(1.0, (1.0 - u) * 16.0) * math.pi * 0.5);
      final mounds =
          9.0 +
          math.sin(u * math.pi * 3.1 + 0.35) * 4.8 +
          math.sin(u * math.pi * 7.4 + 1.45) * 3.4 +
          math.cos(u * math.pi * 13.7 + 0.8) * 1.9 +
          math.sin(u * math.pi * 23.0 + 2.2) * 0.95;
      final base = math.max(2.2, mounds * (0.28 + 0.72 * edgeTaper));
      _snowHeights[i] = base;
      _snowCeiling[i] = math.min(
        _maxSnowPx,
        base + 7.5 + math.sin(u * math.pi * 5.3 + 0.9) * 3.2,
      );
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
      r: 0.74 + z * 1.24,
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

  // ==================== 2. RAIN ENGINE ("雨没停，夜却亮了") ====================
  _RainStreak _makeRainStreak({required bool randomY}) {
    final z = 0.25 + _rng.nextDouble() * 0.75;
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    return _RainStreak(
      x: _rng.nextDouble() * (w + 160) - 80,
      y: randomY ? _rng.nextDouble() * h : -24 - _rng.nextDouble() * 140,
      z: z,
      vy: 95 + z * 75, // poetic slow-motion silver rain (95..170 px/s)
      len: 12 + z * 18,
      alpha: 0.14 + z * 0.28,
      landBand: 4 + _rng.nextDouble() * 14,
    );
  }

  void _stepRain(double dt) {
    final w = _size.width, h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    const targetDrops = 54;
    while (_rainStreaks.length < targetDrops) {
      _rainStreaks.add(_makeRainStreak(randomY: true));
    }

    for (var i = 0; i < _rainStreaks.length; i++) {
      final d = _rainStreaks[i];
      final windVx = d.vy * (0.14 + tilt * 0.28);
      d.x += windVx * dt;
      d.y += d.vy * dt;
      final landY = h - d.landBand;
      if (d.y >= landY) {
        // 3-spark warm golden collision burst at exact impact point
        for (var k = 0; k < 3; k++) {
          final dir = (k - 1) * (0.55 + _rng.nextDouble() * 0.7);
          _rainSparks.add(
            _RainImpactSpark(
              x: d.x,
              y: landY,
              vx: dir * (18 + _rng.nextDouble() * 28),
              vy: -(24 + _rng.nextDouble() * 34),
              r: 0.65 + _rng.nextDouble() * 0.75,
              life: 0.34 + _rng.nextDouble() * 0.22,
            ),
          );
        }
        // ~42% of drops crystallize into warm golden ground stars / crescent moons
        if (_rng.nextDouble() < 0.42 && d.x > 16 && d.x < w - 16) {
          if (_groundStars.length >= 36) _groundStars.removeAt(0);
          _groundStars.add(
            _GroundStar(
              x: d.x,
              y: landY,
              r: 2.2 + _rng.nextDouble() * 2.5,
              moon: _rng.nextDouble() < 0.28,
              rot: (_rng.nextDouble() - 0.5) * 0.9,
              phase: _rng.nextDouble() * math.pi * 2,
              life: 2.8 + _rng.nextDouble() * 2.2,
            ),
          );
        }
        _rainStreaks[i] = _makeRainStreak(randomY: false);
      }
    }

    for (var i = _rainSparks.length - 1; i >= 0; i--) {
      final s = _rainSparks[i];
      s.age += dt;
      if (s.age >= s.life) {
        _rainSparks.removeAt(i);
        continue;
      }
      s.vy += 125 * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
    }

    for (var i = _groundStars.length - 1; i >= 0; i--) {
      _groundStars[i].age += dt;
      if (_groundStars[i].age >= _groundStars[i].life) {
        _groundStars.removeAt(i);
      }
    }
  }

  // ==================== 3. METEOR ENGINE (IAU Scorpius + Pisces) ====================
  void _initMeteorStatic() {
    _milkyStars.clear();
    for (var i = 0; i < 145; i++) {
      final u = _rng.nextDouble();
      final bandY = 0.78 - u * 0.58 + (_rng.nextDouble() - 0.5) * 0.34;
      _milkyStars.add(
        _MilkyStar(
          u: u,
          v: bandY.clamp(0.03, 0.94),
          r: 0.35 + _rng.nextDouble() * 0.72,
          phase: _rng.nextDouble() * math.pi * 2,
          period: 3.5 + _rng.nextDouble() * 2.5,
          warm: _rng.nextDouble() < 0.25,
        ),
      );
    }
    _scorpiusPhases.clear();
    for (var i = 0; i < 14; i++) {
      _scorpiusPhases.add(
        _TwinklePhase(_rng.nextDouble() * math.pi * 2, 3.6 + _rng.nextDouble() * 2.4),
      );
    }
    _piscesPhases.clear();
    for (var i = 0; i < 16; i++) {
      _piscesPhases.add(
        _TwinklePhase(_rng.nextDouble() * math.pi * 2, 3.6 + _rng.nextDouble() * 2.4),
      );
    }
  }

  void _stepMeteor(double dt) {
    final w = _size.width, h = _size.height;
    _nextMeteorIn -= dt;
    if (_nextMeteorIn <= 0) {
      _meteorCount++;
      final bolide = _meteorCount % 7 == 0;
      _nextMeteorIn = bolide ? (1.2 + _rng.nextDouble() * 1.1) : (0.55 + _rng.nextDouble() * 0.95);
      final ang = 0.52 + (_rng.nextDouble() - 0.5) * 0.14;
      final spd = bolide ? (430 + _rng.nextDouble() * 90) : (320 + _rng.nextDouble() * 180);
      _meteors.add(
        _Meteor(
          x: w * (0.14 + _rng.nextDouble() * 0.78),
          y: h * (0.02 + _rng.nextDouble() * 0.26),
          vx: -math.cos(ang) * spd,
          vy: math.sin(ang) * spd,
          len: bolide ? 128 : (54 + _rng.nextDouble() * 52),
          width: bolide ? 2.1 : (0.9 + _rng.nextDouble() * 0.7),
          life: bolide ? 1.15 : (0.55 + _rng.nextDouble() * 0.45),
          bolide: bolide,
        ),
      );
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
      if (m.bolide && _rng.nextDouble() < 0.75) {
        _meteorEmbers.add(
          _MeteorEmber(
            x: m.x,
            y: m.y,
            vx: m.vx * 0.08 + (_rng.nextDouble() - 0.5) * 26,
            vy: m.vy * 0.08 + (_rng.nextDouble() - 0.5) * 26,
            r: 0.7 + _rng.nextDouble() * 1.1,
            life: 0.45 + _rng.nextDouble() * 0.35,
          ),
        );
      }
    }

    for (var i = _meteorEmbers.length - 1; i >= 0; i--) {
      final e = _meteorEmbers[i];
      e.age += dt;
      if (e.age >= e.life) {
        _meteorEmbers.removeAt(i);
        continue;
      }
      e.x += e.vx * dt;
      e.y += e.vy * dt;
    }
  }

  // ==================== 4. AUTUMN ENGINE (3 Branches + 3D Curved Tumbling Leaves) ====================
  void _initAutumnBranches() {
    _branches.clear();
    final specs = [
      (0.0, 0.14, 0.10, 0.24, 0.21, 0.28, 0.30, 0.23, 9),
      (0.0, 0.28, 0.09, 0.36, 0.18, 0.42, 0.25, 0.39, 9),
      (0.05, 0.0, 0.11, 0.10, 0.17, 0.15, 0.23, 0.12, 8),
    ];
    for (var idx = 0; idx < specs.length; idx++) {
      final s = specs[idx];
      final perched = <_PerchedLeaf>[];
      for (var k = 0; k < s.$9; k++) {
        final t = 0.24 + (k / s.$9) * 0.72;
        perched.add(
          _PerchedLeaf(
            t: t,
            side: k.isEven ? 1 : -1,
            size: 5.5 + _rng.nextDouble() * 3.8,
            colorIdx: _rng.nextInt(5),
            regrowT: 1.0,
          ),
        );
      }
      _branches.add(
        _AutumnBranch(
          x0: s.$1, y0: s.$2, x1: s.$3, y1: s.$4,
          x2: s.$5, y2: s.$6, x3: s.$7, y3: s.$8,
          phase: idx * 1.4,
          perched: perched,
        ),
      );
    }
  }

  _CurvedLeaf _makeCurvedLeaf({double? x, double? y, int? colorIdx}) {
    final h = math.max(40.0, _size.height);
    final layerRoll = _rng.nextDouble();
    final double size;
    final double depth;
    if (layerRoll < 0.42) {
      size = 2.2 + _rng.nextDouble() * 2.0;
      depth = 0.35;
    } else if (layerRoll < 0.86) {
      size = 4.8 + _rng.nextDouble() * 3.2;
      depth = 0.72;
    } else {
      size = 8.2 + _rng.nextDouble() * 3.0;
      depth = 1.0;
    }
    return _CurvedLeaf(
      x: x ?? (-18 - _rng.nextDouble() * 60),
      y: y ?? (_rng.nextDouble() * h * 0.78 - 20),
      vx: 38 + depth * 56 + _rng.nextDouble() * 26,
      vy: 14 + depth * 18 + _rng.nextDouble() * 14,
      size: size,
      depth: depth,
      colorIdx: colorIdx ?? _rng.nextInt(5),
      roll: _rng.nextDouble() * math.pi * 2,
      pitch: _rng.nextDouble() * math.pi * 2,
      yaw: _rng.nextDouble() * math.pi * 2,
      vRoll: (_rng.nextDouble() - 0.5) * 3.8,
      vPitch: (_rng.nextDouble() - 0.5) * 4.2,
      vYaw: (_rng.nextDouble() - 0.5) * 3.2,
      curl: 0.22 + _rng.nextDouble() * 0.26,
      phase: _rng.nextDouble() * math.pi * 2,
      life: 14.0,
    );
  }

  void _stepAutumn(double dt) {
    final w = _size.width, h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    if (_branches.isEmpty) _initAutumnBranches();

    // Update cantilever spring branches + organic detach/regrow
    for (final b in _branches) {
      final windTarget = 0.08 + tilt * 0.06 + math.sin(_elapsed * 1.3 + b.phase) * 0.05;
      b.swayVel += ((windTarget - b.sway) * 16.0 - b.swayVel * 4.2) * dt;
      b.sway += b.swayVel * dt;
      for (final pl in b.perched) {
        if (pl.regrowT < 1.0) {
          pl.regrowT = math.min(1.0, pl.regrowT + dt * 0.14);
        } else if (_rng.nextDouble() < dt * 0.18 && _leaves.length < 185) {
          pl.regrowT = 0.0;
          final pt = b.pointAt(pl.t, w, h);
          _leaves.add(_makeCurvedLeaf(x: pt.dx, y: pt.dy, colorIdx: pl.colorIdx));
        }
      }
    }

    // Continuous gap-free left-to-right autumn stream (cap 185)
    _leafSpawnAcc += dt * 16.0;
    while (_leafSpawnAcc >= 1.0 && _leaves.length < 185) {
      _leafSpawnAcc -= 1.0;
      _leaves.add(_makeCurvedLeaf());
    }

    for (var i = _leaves.length - 1; i >= 0; i--) {
      final lf = _leaves[i];
      lf.age += dt;
      final breezeX = 48 + lf.depth * 42 + tilt * 24 + math.sin(_elapsed * 1.4 + lf.phase) * 16;
      final flutterY = math.sin(_elapsed * 2.8 + lf.phase) * 16;
      lf.vx += (breezeX - lf.vx) * 1.4 * dt;
      lf.vy += (20 * lf.depth + flutterY - lf.vy) * 1.6 * dt;
      lf.x += lf.vx * dt;
      lf.y += lf.vy * dt;
      lf.roll += lf.vRoll * dt;
      lf.pitch += lf.vPitch * dt;
      lf.yaw += lf.vYaw * dt;
      if (lf.x > w + 40 || lf.y > h + 30 || lf.age > lf.life) {
        _leaves.removeAt(i);
      }
    }
  }

  // ==================== 5. LANTERN ENGINE (26 Sculpted Paper Lanterns) ====================
  _SkyLantern _makeLantern({required bool randomY}) {
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    final z = 0.25 + math.pow(_rng.nextDouble(), 1.15).toDouble() * 0.75;
    return _SkyLantern(
      x: _rng.nextDouble() * w,
      y: randomY ? _rng.nextDouble() * (h + 40) : h + 26 + _rng.nextDouble() * 80,
      z: z,
      vy: -(12 + z * 18),
      swayAmp: 6 + (1 - z) * 7,
      swayFreq: 0.45 + _rng.nextDouble() * 0.45,
      phase: _rng.nextDouble() * math.pi * 2,
      flickerPhase: _rng.nextDouble() * math.pi * 2,
    );
  }

  void _stepLanterns(double dt) {
    final w = _size.width;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    while (_lanterns.length < 26) {
      _lanterns.add(_makeLantern(randomY: true));
    }

    for (var i = 0; i < _lanterns.length; i++) {
      final l = _lanterns[i];
      // Anti-gravity buoyant drift (-tilt)
      l.x += (math.sin(_elapsed * l.swayFreq + l.phase) * l.swayAmp - tilt * (18 + l.z * 22)) * dt;
      l.y += l.vy * dt;
      if (_rng.nextDouble() < dt * 1.4 && _lanternEmbers.length < 64) {
        _lanternEmbers.add(
          _LanternEmber(
            x: l.x + (_rng.nextDouble() - 0.5) * 6,
            y: l.y + 8 * l.z,
            vx: -tilt * 10 + (_rng.nextDouble() - 0.5) * 8,
            vy: -(16 + _rng.nextDouble() * 18),
            r: 0.6 + _rng.nextDouble() * 0.8,
            life: 1.4 + _rng.nextDouble() * 1.2,
          ),
        );
      }
      if (l.y < -48) {
        _lanterns[i] = _makeLantern(randomY: false);
      }
      if (l.x < -30) l.x = w + 30;
      if (l.x > w + 30) l.x = -30;
    }

    for (var i = _lanternEmbers.length - 1; i >= 0; i--) {
      final e = _lanternEmbers[i];
      e.age += dt;
      if (e.age >= e.life) {
        _lanternEmbers.removeAt(i);
        continue;
      }
      e.x += e.vx * dt;
      e.y += e.vy * dt;
    }
  }

  // ==================== 6. OCEAN ENGINE (1,456 3D Starlight Particles + Sailboat) ====================
  void _initOceanStatic() {
    _oceanSkyStars.clear();
    for (var i = 0; i < 34; i++) {
      _oceanSkyStars.add(
        _OceanSkyStar(
          u: 0.03 + _rng.nextDouble() * 0.94,
          v: 0.04 + _rng.nextDouble() * 0.38,
          r: 0.35 + _rng.nextDouble() * 0.48,
          a: 0.14 + _rng.nextDouble() * 0.32,
          f: 0.55 + _rng.nextDouble() * 1.1,
          p: _rng.nextDouble() * math.pi * 2,
        ),
      );
    }
    _oceanNodes.clear();
    for (var r = 0; r < _oceanRows; r++) {
      final rowNorm = r / (_oceanRows - 1);
      for (var c = 0; c < _oceanCols; c++) {
        final colNorm = (c + 0.5) / _oceanCols;
        _oceanNodes.add(
          _OceanNode(
            u0: colNorm + (_rng.nextDouble() - 0.5) * 0.011,
            rowNorm: (rowNorm + (_rng.nextDouble() - 0.5) * 0.012).clamp(0.0, 1.0),
            jitterR: 0.80 + _rng.nextDouble() * 0.36,
            twPhase: _rng.nextDouble() * math.pi * 2,
            twFreq: 1.1 + _rng.nextDouble() * 1.9,
          ),
        );
      }
    }
  }

  void _stepOcean(double dt) {
    final w = _size.width, h = _size.height;
    final boatX = w * 0.52 + math.sin(_elapsed * 0.35) * w * 0.08 + widget.tiltX * 26;
    final boatY = h * 0.66 + math.sin(_elapsed * 1.45) * 4.5;
    _boatWakeAcc += dt * 16;
    while (_boatWakeAcc >= 1) {
      _boatWakeAcc -= 1;
      _boatWake.add(
        _BoatWake(
          x: boatX - 10 + (_rng.nextDouble() - 0.5) * 6,
          y: boatY + 4 + (_rng.nextDouble() - 0.5) * 3,
          vx: -18 - _rng.nextDouble() * 16,
          vy: (_rng.nextDouble() - 0.5) * 4,
          r: 0.6 + _rng.nextDouble() * 0.85,
          life: 1.2 + _rng.nextDouble() * 0.8,
        ),
      );
    }
    for (var i = _boatWake.length - 1; i >= 0; i--) {
      final wk = _boatWake[i];
      wk.age += dt;
      if (wk.age >= wk.life) {
        _boatWake.removeAt(i);
        continue;
      }
      wk.x += wk.vx * dt;
      wk.y += wk.vy * dt;
    }
  }

  // ==================== 7. BLOOM ENGINE (Living Calligraphy Vines + Notched Silk Blossoms) ====================
  void _stepBloom(double dt) {
    final w = _size.width, h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    _nextVineIn -= dt;
    if (_nextVineIn <= 0 && _vines.length < 5) {
      _vineCounter++;
      _nextVineIn = 2.4 + _rng.nextDouble() * 1.8;
      final fromLeft = _vineCounter.isOdd;
      final baseX = fromLeft ? -8.0 : (w + 8.0);
      final baseY = h * (0.62 + _rng.nextDouble() * 0.34);
      final dir = fromLeft ? 1.0 : -1.0;
      _vines.add(
        _LivingVine(
          x0: baseX,
          y0: baseY,
          x1: baseX + dir * w * (0.14 + _rng.nextDouble() * 0.08),
          y1: baseY - h * (0.26 + _rng.nextDouble() * 0.12),
          x2: baseX + dir * w * (0.24 + _rng.nextDouble() * 0.12),
          y2: baseY - h * (0.08 + _rng.nextDouble() * 0.18),
          x3: baseX + dir * w * (0.34 + _rng.nextDouble() * 0.14),
          y3: baseY - h * (0.32 + _rng.nextDouble() * 0.20),
          hueIdx: _vineCounter % 3,
          life: 11.5 + _rng.nextDouble() * 3.0,
        ),
      );
    }

    for (var i = _vines.length - 1; i >= 0; i--) {
      final v = _vines[i];
      v.age += dt;
      final swayTarget = tilt * 14 + math.sin(_elapsed * 1.2 + i) * 7;
      v.swayVel += ((swayTarget - v.sway) * 14 - v.swayVel * 4.0) * dt;
      v.sway += v.swayVel * dt;
      if (v.age > 5.8 && !v.shedded) {
        v.shedded = true;
        final tip = v.pointAt(1.0);
        for (var k = 0; k < 10; k++) {
          _shedPetals.add(
            _ShedPetal(
              x: tip.dx + (_rng.nextDouble() - 0.5) * 16,
              y: tip.dy + (_rng.nextDouble() - 0.5) * 16,
              vx: 14 + tilt * 22 + (_rng.nextDouble() - 0.5) * 18,
              vy: 8 + _rng.nextDouble() * 14,
              r: 4.5 + _rng.nextDouble() * 3.5,
              rot: _rng.nextDouble() * math.pi * 2,
              vRot: (_rng.nextDouble() - 0.5) * 3.0,
              hueIdx: v.hueIdx,
              life: 4.2 + _rng.nextDouble() * 2.2,
            ),
          );
        }
      }
      if (v.age >= v.life) _vines.removeAt(i);
    }

    for (var i = _shedPetals.length - 1; i >= 0; i--) {
      final p = _shedPetals[i];
      p.age += dt;
      if (p.age >= p.life) {
        _shedPetals.removeAt(i);
        continue;
      }
      p.x += (p.vx + math.sin(_elapsed * 2.2 + i) * 10) * dt;
      p.y += p.vy * dt;
      p.rot += p.vRot * dt;
    }
  }

  // ==================== 8. FISH ENGINE (Dynamic Organic Pods, 8-Segment Spine) ====================
  void _stepFish(double dt) {
    final w = _size.width, h = _size.height;
    final tilt = widget.tiltX.clamp(-1.0, 1.0);
    _nextFishWaveIn -= dt;
    if (_nextFishWaveIn <= 0 && _fish.length < 11) {
      _nextFishWaveIn = 2.2 + _rng.nextDouble() * 2.8;
      final podCount = 1 + _rng.nextInt(5); // 1..5 per wave
      final fromLeft = _rng.nextBool();
      final baseY = h * (0.20 + _rng.nextDouble() * 0.62);
      for (var k = 0; k < podCount; k++) {
        _fish.add(
          _FishEntity(
            x: fromLeft ? (-32 - k * 24 - _rng.nextDouble() * 22) : (w + 32 + k * 24 + _rng.nextDouble() * 22),
            y: baseY + (_rng.nextDouble() - 0.5) * 58,
            heading: fromLeft ? 0.0 : math.pi,
            speed: 38 + _rng.nextDouble() * 24,
            scale: 0.72 + _rng.nextDouble() * 0.48,
            phase: _rng.nextDouble() * math.pi * 2,
            gold: _rng.nextDouble() < 0.35,
          ),
        );
      }
    }

    for (var i = _fish.length - 1; i >= 0; i--) {
      final f = _fish[i];
      f.age += dt;
      // Subtle current guidance (<15% tilt) + smooth S-turn wander
      final wander = math.sin(_elapsed * 0.9 + f.phase) * 0.25;
      final curVx = math.cos(f.heading) * f.speed + tilt * 6.0;
      final curVy = math.sin(f.heading) * f.speed + wander * 16.0;
      f.heading = math.atan2(curVy, curVx);
      f.x += curVx * dt;
      f.y += curVy * dt;
      if (_rng.nextDouble() < dt * 0.9 && _fishBubbles.length < 36) {
        _fishBubbles.add(
          _FishBubble(
            x: f.x + math.cos(f.heading) * 10,
            y: f.y + math.sin(f.heading) * 10,
            vx: -tilt * 14, // anti-gravity tilted micro-bubbles!
            vy: -(22 + _rng.nextDouble() * 18),
            r: 0.9 + _rng.nextDouble() * 1.4,
            life: 2.2 + _rng.nextDouble() * 1.4,
          ),
        );
      }
      if (f.age > 2.0 && (f.x < -75 || f.x > w + 75 || f.y < -60 || f.y > h + 60)) {
        _fish.removeAt(i);
      }
    }

    for (var i = _fishBubbles.length - 1; i >= 0; i--) {
      final b = _fishBubbles[i];
      b.age += dt;
      if (b.age >= b.life) {
        _fishBubbles.removeAt(i);
        continue;
      }
      b.x += (b.vx + math.sin(_elapsed * 3.0 + i) * 5) * dt;
      b.y += b.vy * dt;
    }
  }

  // ==================== 9. PUPPY ENGINE (Teddy + Cockapoo + Husky Top-Down) ====================
  void _stepPuppy(double dt) {
    final w = _size.width, h = _size.height;
    _nextPuppyIn -= dt;
    if (_nextPuppyIn <= 0 && _puppies.length < 3) {
      _nextPuppyIn = 1.6 + _rng.nextDouble() * 1.6;
      final existingBreeds = _puppies.map((e) => e.breed).toSet();
      final breed = !existingBreeds.contains(0)
          ? 0 // Red-brown Teddy (泰迪)
          : !existingBreeds.contains(1)
          ? 1 // Cream Cockapoo (可卡布)
          : 2; // Silver-grey Husky (哈士奇)
      final fromLeft = _rng.nextBool();
      _puppies.add(
        _PuppyEntity(
          breed: breed,
          x: fromLeft ? -40 : w + 40,
          y: h * (0.24 + _rng.nextDouble() * 0.56),
          heading: fromLeft ? 0.0 : math.pi,
          targetX: w * (0.22 + _rng.nextDouble() * 0.56),
          targetY: h * (0.24 + _rng.nextDouble() * 0.54),
          scale: breed == 2 ? 1.12 : (breed == 1 ? 0.96 : 0.90),
        ),
      );
    }

    for (var i = _puppies.length - 1; i >= 0; i--) {
      final p = _puppies[i];
      p.age += dt;
      if (p.pauseTimer > 0) {
        p.pauseTimer -= dt;
        p.shakeT += dt;
        if (p.pauseTimer <= 0) {
          if (p.age > 14.0) {
            p.targetX = p.x < w * 0.5 ? -80 : w + 80;
            p.targetY = h * (0.25 + _rng.nextDouble() * 0.5);
          } else {
            p.targetX = w * (0.14 + _rng.nextDouble() * 0.72);
            p.targetY = h * (0.20 + _rng.nextDouble() * 0.62);
          }
        }
      } else {
        final dx = p.targetX - p.x, dy = p.targetY - p.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 18 && p.targetX > 0 && p.targetX < w) {
          p.pauseTimer = 1.4 + _rng.nextDouble() * 1.1;
          p.shakeT = 0;
          // Pop tiny refined 7.5-8.5px floating bark text (NO hearts!)
          final words = p.breed == 2
              ? const ['嗷呜~', '吼~', 'awoo~', '汪']
              : const ['汪', '汪~', 'woof'];
          _barkWords.add(
            _BarkWord(
              text: words[_rng.nextInt(words.length)],
              x: p.x + math.cos(p.heading) * 16 * p.scale,
              y: p.y + math.sin(p.heading) * 16 * p.scale - 6,
              vx: (_rng.nextDouble() - 0.5) * 10,
              vy: -(16 + _rng.nextDouble() * 10),
              size: 7.5 + _rng.nextDouble() * 1.0,
              life: 1.55 + _rng.nextDouble() * 0.45,
            ),
          );
        } else {
          final desired = math.atan2(dy, dx);
          var diff = desired - p.heading;
          while (diff > math.pi) diff -= math.pi * 2;
          while (diff < -math.pi) diff += math.pi * 2;
          p.heading += diff * math.min(1.0, dt * 7.5);
          final spd = p.breed == 2 ? 56.0 : 46.0;
          p.x += math.cos(p.heading) * spd * dt;
          p.y += math.sin(p.heading) * spd * dt;
          p.strideT += dt * 7.5;
          p.pawTimer -= dt;
          if (p.pawTimer <= 0 && p.x > 12 && p.x < w - 12 && p.y > 12 && p.y < h - 12) {
            p.pawTimer = 0.28;
            p.pawStep++;
            final lat = (p.pawStep.isEven ? 1.0 : -1.0) * 5.2 * p.scale;
            _pawPrints.add(
              _PawPrint(
                x: p.x - math.cos(p.heading) * 7 * p.scale - math.sin(p.heading) * lat,
                y: p.y - math.sin(p.heading) * 7 * p.scale + math.cos(p.heading) * lat,
                heading: p.heading,
                life: 3.2,
              ),
            );
          }
        }
      }
      if (p.age > 3.0 && (p.x < -76 || p.x > w + 76 || p.y < -76 || p.y > h + 76)) {
        _puppies.removeAt(i);
      }
    }

    for (var i = _pawPrints.length - 1; i >= 0; i--) {
      _pawPrints[i].age += dt;
      if (_pawPrints[i].age >= _pawPrints[i].life) _pawPrints.removeAt(i);
    }
    for (var i = _barkWords.length - 1; i >= 0; i--) {
      final b = _barkWords[i];
      b.age += dt;
      if (b.age >= b.life) {
        _barkWords.removeAt(i);
        continue;
      }
      b.x += b.vx * dt;
      b.y += b.vy * dt;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == WeatherAtmosphereMode.none) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = Size(constraints.maxWidth, constraints.maxHeight);
          return RepaintBoundary(
            child: CustomPaint(
              size: _size,
              painter: _WeatherPainter(
                repaint: _repaint,
                mode: widget.mode,
                elapsed: _elapsed,
                tiltX: widget.tiltX,
                snowHeights: _snowHeights,
                backSnowHeights: _backSnowHeights,
                maxSnowPx: _maxSnowPx,
                flakes: _flakes,
                snowSparks: _snowSparks,
                snowPuffs: _snowPuffs,
                rainStreaks: _rainStreaks,
                rainSparks: _rainSparks,
                groundStars: _groundStars,
                milkyStars: _milkyStars,
                scorpiusPhases: _scorpiusPhases,
                piscesPhases: _piscesPhases,
                meteors: _meteors,
                meteorEmbers: _meteorEmbers,
                branches: _branches,
                leaves: _leaves,
                lanterns: _lanterns,
                lanternEmbers: _lanternEmbers,
                oceanNodes: _oceanNodes,
                oceanSkyStars: _oceanSkyStars,
                boatWake: _boatWake,
                vines: _vines,
                shedPetals: _shedPetals,
                fish: _fish,
                fishBubbles: _fishBubbles,
                puppies: _puppies,
                pawPrints: _pawPrints,
                barkWords: _barkWords,
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// DATA MODELS
// ============================================================================

class _SnowFlake {
  _SnowFlake({
    required this.x, required this.y, required this.z, required this.r,
    required this.vy, required this.swayAmp, required this.swayFreq,
    required this.swayPhase, required this.alpha,
  });
  double x, y, z, r, vy, vx = 0;
  final double swayAmp, swayFreq, swayPhase, alpha;
  bool bounced = false, bouncing = false;
}

class _SnowSpark {
  _SnowSpark({
    required this.x, required this.y, required this.vx, required this.vy,
    required this.r, required this.alpha, required this.life, this.gust = false,
  });
  double x, y, vx, vy, age = 0;
  final double r, alpha, life;
  final bool gust;
}

class _SnowPuff {
  _SnowPuff({required this.x, required this.y, required this.r, required this.alpha, required this.duration});
  final double x, y, r, alpha, duration;
  double age = 0;
}

class _RainStreak {
  _RainStreak({required this.x, required this.y, required this.z, required this.vy, required this.len, required this.alpha, required this.landBand});
  double x, y;
  final double z, vy, len, alpha, landBand;
}

class _RainImpactSpark {
  _RainImpactSpark({required this.x, required this.y, required this.vx, required this.vy, required this.r, required this.life});
  double x, y, vx, vy, age = 0;
  final double r, life;
}

class _GroundStar {
  _GroundStar({required this.x, required this.y, required this.r, required this.moon, required this.rot, required this.phase, required this.life});
  final double x, y, r, rot, phase, life;
  final bool moon;
  double age = 0;
}

class _MilkyStar {
  _MilkyStar({required this.u, required this.v, required this.r, required this.phase, required this.period, required this.warm});
  final double u, v, r, phase, period;
  final bool warm;
}

class _TwinklePhase {
  _TwinklePhase(this.phase, this.period);
  final double phase, period;
}

class _Meteor {
  _Meteor({required this.x, required this.y, required this.vx, required this.vy, required this.len, required this.width, required this.life, required this.bolide});
  double x, y, age = 0;
  final double vx, vy, len, width, life;
  final bool bolide;
}

class _MeteorEmber {
  _MeteorEmber({required this.x, required this.y, required this.vx, required this.vy, required this.r, required this.life});
  double x, y, age = 0;
  final double vx, vy, r, life;
}

class _PerchedLeaf {
  _PerchedLeaf({required this.t, required this.side, required this.size, required this.colorIdx, required this.regrowT});
  final double t, size;
  final int side, colorIdx;
  double regrowT;
}

class _AutumnBranch {
  _AutumnBranch({
    required this.x0, required this.y0, required this.x1, required this.y1,
    required this.x2, required this.y2, required this.x3, required this.y3,
    required this.phase, required this.perched,
  });
  final double x0, y0, x1, y1, x2, y2, x3, y3, phase;
  final List<_PerchedLeaf> perched;
  double sway = 0, swayVel = 0;

  Offset pointAt(double t, double w, double h) {
    final u = 1 - t;
    final bend = sway * t * t * 48;
    final x = u * u * u * (x0 * w) + 3 * u * u * t * (x1 * w) + 3 * u * t * t * (x2 * w) + t * t * t * (x3 * w + bend);
    final y = u * u * u * (y0 * h) + 3 * u * u * t * (y1 * h) + 3 * u * t * t * (y2 * h) + t * t * t * (y3 * h + bend.abs() * 0.35);
    return Offset(x, y);
  }
}

class _CurvedLeaf {
  _CurvedLeaf({
    required this.x, required this.y, required this.vx, required this.vy,
    required this.size, required this.depth, required this.colorIdx,
    required this.roll, required this.pitch, required this.yaw,
    required this.vRoll, required this.vPitch, required this.vYaw,
    required this.curl, required this.phase, required this.life,
  });
  double x, y, vx, vy, roll, pitch, yaw, age = 0;
  final double size, depth, vRoll, vPitch, vYaw, curl, phase, life;
  final int colorIdx;
}

class _SkyLantern {
  _SkyLantern({required this.x, required this.y, required this.z, required this.vy, required this.swayAmp, required this.swayFreq, required this.phase, required this.flickerPhase});
  double x, y;
  final double z, vy, swayAmp, swayFreq, phase, flickerPhase;
}

class _LanternEmber {
  _LanternEmber({required this.x, required this.y, required this.vx, required this.vy, required this.r, required this.life});
  double x, y, age = 0;
  final double vx, vy, r, life;
}

class _OceanSkyStar {
  _OceanSkyStar({required this.u, required this.v, required this.r, required this.a, required this.f, required this.p});
  final double u, v, r, a, f, p;
}

class _OceanNode {
  _OceanNode({required this.u0, required this.rowNorm, required this.jitterR, required this.twPhase, required this.twFreq});
  final double u0, rowNorm, jitterR, twPhase, twFreq;
}

class _BoatWake {
  _BoatWake({required this.x, required this.y, required this.vx, required this.vy, required this.r, required this.life});
  double x, y, age = 0;
  final double vx, vy, r, life;
}

class _LivingVine {
  _LivingVine({
    required this.x0, required this.y0, required this.x1, required this.y1,
    required this.x2, required this.y2, required this.x3, required this.y3,
    required this.hueIdx, required this.life,
  });
  final double x0, y0, x1, y1, x2, y2, x3, y3, life;
  final int hueIdx;
  double age = 0, sway = 0, swayVel = 0;
  bool shedded = false;

  Offset pointAt(double t) {
    final u = 1 - t;
    final bend = sway * t * t;
    final x = u * u * u * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t * (x3 + bend);
    final y = u * u * u * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * (y3 + bend.abs() * 0.25);
    return Offset(x, y);
  }
}

class _ShedPetal {
  _ShedPetal({required this.x, required this.y, required this.vx, required this.vy, required this.r, required this.rot, required this.vRot, required this.hueIdx, required this.life});
  double x, y, rot, age = 0;
  final double vx, vy, r, vRot, life;
  final int hueIdx;
}

class _FishEntity {
  _FishEntity({required this.x, required this.y, required this.heading, required this.speed, required this.scale, required this.phase, required this.gold});
  double x, y, heading, age = 0;
  final double speed, scale, phase;
  final bool gold;
}

class _FishBubble {
  _FishBubble({required this.x, required this.y, required this.vx, required this.vy, required this.r, required this.life});
  double x, y, age = 0;
  final double vx, vy, r, life;
}

class _PuppyEntity {
  _PuppyEntity({required this.breed, required this.x, required this.y, required this.heading, required this.targetX, required this.targetY, required this.scale});
  final int breed; // 0 = Teddy, 1 = Cockapoo, 2 = Husky
  final double scale;
  double x, y, heading, targetX, targetY, age = 0, strideT = 0, pauseTimer = 0, shakeT = 0, pawTimer = 0.1;
  int pawStep = 0;
}

class _PawPrint {
  _PawPrint({required this.x, required this.y, required this.heading, required this.life});
  final double x, y, heading, life;
  double age = 0;
}

class _BarkWord {
  _BarkWord({required this.text, required this.x, required this.y, required this.vx, required this.vy, required this.size, required this.life});
  final String text;
  double x, y, age = 0;
  final double vx, vy, size, life;
}

// ============================================================================
// CUSTOM PAINTER
// ============================================================================

class _WeatherPainter extends CustomPainter {
  _WeatherPainter({
    required super.repaint,
    required this.mode,
    required this.elapsed,
    required this.tiltX,
    required this.snowHeights,
    required this.backSnowHeights,
    required this.maxSnowPx,
    required this.flakes,
    required this.snowSparks,
    required this.snowPuffs,
    required this.rainStreaks,
    required this.rainSparks,
    required this.groundStars,
    required this.milkyStars,
    required this.scorpiusPhases,
    required this.piscesPhases,
    required this.meteors,
    required this.meteorEmbers,
    required this.branches,
    required this.leaves,
    required this.lanterns,
    required this.lanternEmbers,
    required this.oceanNodes,
    required this.oceanSkyStars,
    required this.boatWake,
    required this.vines,
    required this.shedPetals,
    required this.fish,
    required this.fishBubbles,
    required this.puppies,
    required this.pawPrints,
    required this.barkWords,
  });

  final WeatherAtmosphereMode mode;
  final double elapsed, tiltX, maxSnowPx;
  final Float32List snowHeights, backSnowHeights;
  final List<_SnowFlake> flakes;
  final List<_SnowSpark> snowSparks;
  final List<_SnowPuff> snowPuffs;
  final List<_RainStreak> rainStreaks;
  final List<_RainImpactSpark> rainSparks;
  final List<_GroundStar> groundStars;
  final List<_MilkyStar> milkyStars;
  final List<_TwinklePhase> scorpiusPhases, piscesPhases;
  final List<_Meteor> meteors;
  final List<_MeteorEmber> meteorEmbers;
  final List<_AutumnBranch> branches;
  final List<_CurvedLeaf> leaves;
  final List<_SkyLantern> lanterns;
  final List<_LanternEmber> lanternEmbers;
  final List<_OceanNode> oceanNodes;
  final List<_OceanSkyStar> oceanSkyStars;
  final List<_BoatWake> boatWake;
  final List<_LivingVine> vines;
  final List<_ShedPetal> shedPetals;
  final List<_FishEntity> fish;
  final List<_FishBubble> fishBubbles;
  final List<_PuppyEntity> puppies;
  final List<_PawPrint> pawPrints;
  final List<_BarkWord> barkWords;

  // Authentic IAU Scorpius (14 stars, Antares index 4)
  static const _scorpius = [
    (0.352, 0.145, 1.4, false), (0.345, 0.195, 1.5, false), (0.358, 0.252, 1.3, false),
    (0.398, 0.212, 1.3, false), (0.432, 0.228, 2.3, true),  (0.464, 0.258, 1.4, false),
    (0.492, 0.304, 1.5, false), (0.506, 0.356, 1.4, false), (0.514, 0.402, 1.5, false),
    (0.542, 0.438, 1.6, false), (0.568, 0.422, 1.4, false), (0.574, 0.376, 1.5, false),
    (0.556, 0.345, 1.8, false), (0.544, 0.352, 1.3, false),
  ];
  static const _scorpiusEdges = [
    (0, 3), (1, 3), (2, 3), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 13),
  ];

  // Authentic IAU Pisces (16 stars, Alpherg index 0, Circlet 10..15)
  static const _pisces = [
    (0.865, 0.835, 2.0, true),  (0.832, 0.785, 1.3, false), (0.808, 0.728, 1.3, false),
    (0.795, 0.662, 1.4, false), (0.788, 0.602, 1.5, false), (0.818, 0.568, 1.4, false),
    (0.858, 0.588, 1.3, false), (0.795, 0.822, 1.3, false), (0.735, 0.798, 1.4, false),
    (0.688, 0.768, 1.3, false), (0.652, 0.738, 1.5, false), (0.622, 0.712, 1.4, false),
    (0.614, 0.668, 1.5, false), (0.648, 0.642, 1.4, false), (0.682, 0.666, 1.4, false),
    (0.676, 0.710, 1.3, false),
  ];
  static const _piscesEdges = [
    (0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 6), (0, 7), (7, 8), (8, 9), (9, 10),
    (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (15, 10),
  ];

  static const _autumnTop = [
    Color(0xFFE07A2E), Color(0xFFD64B38), Color(0xFFEAB33E), Color(0xFFC9442D), Color(0xFFD88B34),
  ];
  static const _autumnBack = [
    Color(0xFFA8541B), Color(0xFF9C2E20), Color(0xFFB58220), Color(0xFF922A18), Color(0xFF9E611E),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    switch (mode) {
      case WeatherAtmosphereMode.snow:
        _paintSnow(canvas, size);
      case WeatherAtmosphereMode.rain:
        _paintRain(canvas, size);
      case WeatherAtmosphereMode.meteor:
        _paintMeteor(canvas, size);
      case WeatherAtmosphereMode.autumn:
        _paintAutumn(canvas, size);
      case WeatherAtmosphereMode.lantern:
        _paintLanterns(canvas, size);
      case WeatherAtmosphereMode.ocean:
        _paintOcean(canvas, size);
      case WeatherAtmosphereMode.bloom:
        _paintBloom(canvas, size);
      case WeatherAtmosphereMode.fish:
        _paintFish(canvas, size);
      case WeatherAtmosphereMode.puppy:
        _paintPuppy(canvas, size);
      case WeatherAtmosphereMode.none:
        break;
    }
  }

  // ==================== 1. PAINT SNOW (VERBATIM UNTOUCHED) ====================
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
    final backPath = Path()
      ..moveTo(0, h)
      ..lineTo(0, h - backSnowHeights[0]);
    for (var i = 0; i < backSnowHeights.length - 1; i++) {
      final x0 = i * step, y0 = h - backSnowHeights[i];
      final x1 = (i + 1) * step, y1 = h - backSnowHeights[i + 1];
      backPath.quadraticBezierTo(x0, y0, (x0 + x1) * 0.5, (y0 + y1) * 0.5);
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

  // ==================== 2. PAINT RAIN ("雨没停，夜却亮了") ====================
  void _paintRain(Canvas canvas, Size size) {
    final tilt = tiltX.clamp(-1.0, 1.0);
    final rainPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final d in rainStreaks) {
      final dx = d.len * (0.14 + tilt * 0.28);
      rainPaint
        ..strokeWidth = 0.55 + d.z * 0.45
        ..color = Color.fromRGBO(220, 238, 255, d.alpha);
      canvas.drawLine(Offset(d.x - dx, d.y - d.len), Offset(d.x, d.y), rainPaint);
    }

    final sparkPaint = Paint()..blendMode = BlendMode.plus;
    for (final s in rainSparks) {
      final fade = (1.0 - s.age / s.life).clamp(0.0, 1.0);
      sparkPaint.color = Color.fromRGBO(255, 224, 152, fade * 0.88);
      canvas.drawCircle(Offset(s.x, s.y), s.r, sparkPaint);
    }

    final starPaint = Paint()..blendMode = BlendMode.plus;
    for (final gs in groundStars) {
      final fadeIn = (gs.age / 0.35).clamp(0.0, 1.0);
      final fadeOut = ((gs.life - gs.age) / 0.85).clamp(0.0, 1.0);
      final breath = 0.65 + 0.35 * math.sin(elapsed * 2.2 + gs.phase);
      final a = fadeIn * fadeOut * breath * 0.86;
      if (a <= 0.01) continue;
      canvas.save();
      canvas.translate(gs.x, gs.y);
      canvas.rotate(gs.rot);
      starPaint.color = Color.fromRGBO(255, 224, 148, a);
      if (gs.moon) {
        final moonPath = Path()
          ..addOval(Rect.fromCircle(center: Offset.zero, radius: gs.r));
        final cut = Path()
          ..addOval(Rect.fromCircle(center: Offset(gs.r * 0.42, -gs.r * 0.16), radius: gs.r * 0.82));
        canvas.drawPath(Path.combine(PathOperation.difference, moonPath, cut), starPaint);
      } else {
        final p = Path();
        for (var k = 0; k < 10; k++) {
          final rad = k.isEven ? gs.r : gs.r * 0.42;
          final ang = k * math.pi / 5 - math.pi * 0.5;
          final px = math.cos(ang) * rad, py = math.sin(ang) * rad;
          if (k == 0) p.moveTo(px, py); else p.lineTo(px, py);
        }
        p.close();
        canvas.drawPath(p, starPaint);
      }
      canvas.restore();
    }
  }

  // ==================== 3. PAINT METEOR (Scorpius + Pisces + Milky Way) ====================
  void _paintMeteor(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final pxOff = tiltX * 14.0;
    final starPaint = Paint()..blendMode = BlendMode.plus;

    for (final s in milkyStars) {
      final tw = 0.18 + 0.82 * (0.5 + 0.5 * math.sin(elapsed * (math.pi * 2 / s.period) + s.phase));
      starPaint.color = s.warm
          ? Color.fromRGBO(255, 232, 198, tw * 0.58)
          : Color.fromRGBO(220, 236, 255, tw * 0.58);
      canvas.drawCircle(Offset(s.u * w + pxOff * 0.4, s.v * h), s.r, starPaint);
    }

    void drawConstellation(
      List<(double, double, double, bool)> stars,
      List<(int, int)> edges,
      List<_TwinklePhase> phases,
      Color heroColor,
    ) {
      final linePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.72
        ..color = const Color.fromRGBO(196, 222, 255, 0.22);
      for (final e in edges) {
        final a = stars[e.$1], b = stars[e.$2];
        canvas.drawLine(
          Offset(a.$1 * w + pxOff, a.$2 * h),
          Offset(b.$1 * w + pxOff, b.$2 * h),
          linePaint,
        );
      }
      for (var i = 0; i < stars.length; i++) {
        final st = stars[i];
        final ph = phases[i];
        final tw = 0.16 + 0.84 * (0.5 + 0.5 * math.sin(elapsed * (math.pi * 2 / ph.period) + ph.phase));
        final pos = Offset(st.$1 * w + pxOff, st.$2 * h);
        starPaint.color = (st.$4 ? heroColor : const Color(0xFFF2F7FF)).withValues(alpha: tw);
        canvas.drawCircle(pos, st.$3, starPaint);
      }
    }

    drawConstellation(_scorpius, _scorpiusEdges, scorpiusPhases, const Color(0xFFFFA97A));
    drawConstellation(_pisces, _piscesEdges, piscesPhases, const Color(0xFFFFE5B4));

    final metPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus;
    for (final m in meteors) {
      final fade = (1.0 - m.age / m.life).clamp(0.0, 1.0);
      final spd = math.sqrt(m.vx * m.vx + m.vy * m.vy);
      final tx = m.x - (m.vx / spd) * m.len;
      final ty = m.y - (m.vy / spd) * m.len;
      metPaint
        ..strokeWidth = m.width
        ..shader = ui.Gradient.linear(
          Offset(m.x, m.y),
          Offset(tx, ty),
          [
            (m.bolide ? const Color(0xFFFFF4D6) : const Color(0xFFF4FAFF)).withValues(alpha: fade * 0.95),
            (m.bolide ? const Color(0xFFFFC068) : const Color(0xFFA6D4FF)).withValues(alpha: fade * 0.35),
            const Color.fromRGBO(166, 212, 255, 0),
          ],
          const [0.0, 0.42, 1.0],
        );
      canvas.drawLine(Offset(m.x, m.y), Offset(tx, ty), metPaint);
    }

    for (final e in meteorEmbers) {
      final fade = (1.0 - e.age / e.life).clamp(0.0, 1.0);
      starPaint.color = Color.fromRGBO(255, 224, 152, fade * 0.85);
      canvas.drawCircle(Offset(e.x, e.y), e.r, starPaint);
    }
  }

  // ==================== 4. PAINT AUTUMN (Calligraphy Branches + 3D Curved Leaves) ====================
  void _drawCurvedLeaf(Canvas canvas, double x, double y, double r, double roll, double pitch, double curl, Color top, Color back, double alpha) {
    if (r < 0.8 || alpha <= 0.01) return;
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(roll);
    final cosP = math.cos(pitch);
    canvas.scale(1.0, math.max(0.20, cosP.abs()));
    final c = r * curl * math.sin(pitch);
    final p = Path()
      ..moveTo(-r, 0)
      ..quadraticBezierTo(0, -r * 0.72 + c, r, 0)
      ..quadraticBezierTo(0, r * 0.72 + c, -r, 0)
      ..close();
    canvas.drawPath(p, Paint()..color = (cosP >= 0 ? top : back).withValues(alpha: alpha));
    canvas.restore();
  }

  void _paintAutumn(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final branchPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color.fromRGBO(140, 88, 52, 0.72);

    for (final b in branches) {
      for (var seg = 0; seg < 12; seg++) {
        final t0 = seg / 12, t1 = (seg + 1) / 12;
        branchPaint.strokeWidth = (1 - t0) * 3.8 + 0.7;
        canvas.drawLine(b.pointAt(t0, w, h), b.pointAt(t1, w, h), branchPaint);
      }
      for (final pl in b.perched) {
        if (pl.regrowT <= 0.05) continue;
        final pt = b.pointAt(pl.t, w, h);
        _drawCurvedLeaf(
          canvas, pt.dx, pt.dy, pl.size * pl.regrowT,
          pl.side * 0.5 + b.sway * 1.4, 0.3, 0.2,
          _autumnTop[pl.colorIdx], _autumnBack[pl.colorIdx], 0.88 * pl.regrowT,
        );
      }
    }

    for (final lf in leaves) {
      _drawCurvedLeaf(
        canvas, lf.x, lf.y, lf.size, lf.roll, lf.pitch, lf.curl,
        _autumnTop[lf.colorIdx], _autumnBack[lf.colorIdx], 0.45 + lf.depth * 0.50,
      );
    }
  }

  // ==================== 5. PAINT LANTERNS (26 Sculpted Paper Lanterns) ====================
  void _paintLanterns(Canvas canvas, Size size) {
    final tilt = tiltX.clamp(-1.0, 1.0);
    final sorted = [...lanterns]..sort((a, b) => a.z.compareTo(b.z));
    for (final l in sorted) {
      final lh = 13.0 + l.z * 16.0;
      final lw = lh * 0.74;
      final flick = 0.88 + 0.12 * math.sin(elapsed * 5.2 + l.flickerPhase);
      canvas.save();
      canvas.translate(l.x, l.y);
      canvas.rotate(-tilt * 0.24); // gravity-aligned upright tilt
      // Tight 1.0x h warm glow (no oversized cotton-ball halo)
      canvas.drawCircle(
        Offset.zero,
        lh * 1.0,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset.zero,
            lh * 1.0,
            [
              Color.fromRGBO(255, 198, 108, 0.22 * flick * l.z),
              const Color.fromRGBO(255, 160, 64, 0),
            ],
          ),
      );
      final body = Path()
        ..moveTo(-lw * 0.34, lh * 0.46)
        ..quadraticBezierTo(-lw * 0.62, 0, -lw * 0.44, -lh * 0.46)
        ..quadraticBezierTo(0, -lh * 0.58, lw * 0.44, -lh * 0.46)
        ..quadraticBezierTo(lw * 0.62, 0, lw * 0.34, lh * 0.46)
        ..close();
      canvas.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, -lh * 0.5),
            Offset(0, lh * 0.5),
            [
              Color.fromRGBO(255, 166, 78, (0.45 + l.z * 0.42) * flick),
              Color.fromRGBO(255, 224, 146, (0.55 + l.z * 0.42) * flick),
            ],
          ),
      );
      canvas.drawCircle(
        Offset(0, lh * 0.24),
        lw * 0.16,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = Color.fromRGBO(255, 250, 220, 0.92 * flick),
      );
      canvas.restore();
    }

    final emberPaint = Paint()..blendMode = BlendMode.plus;
    for (final e in lanternEmbers) {
      final fade = (1.0 - e.age / e.life).clamp(0.0, 1.0);
      emberPaint.color = Color.fromRGBO(255, 214, 130, fade * 0.72);
      canvas.drawCircle(Offset(e.x, e.y), e.r, emberPaint);
    }
  }

  // ==================== 6. PAINT OCEAN (1,456 3D Moonlight Particles + Sailboat) ====================
  void _paintOcean(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final starPaint = Paint()..blendMode = BlendMode.plus;

    for (final s in oceanSkyStars) {
      final tw = 0.45 + 0.55 * math.sin(elapsed * s.f + s.p);
      starPaint.color = Color.fromRGBO(236, 245, 255, s.a * tw);
      canvas.drawCircle(Offset(s.u * w, s.v * h), s.r, starPaint);
    }

    final horizonY = h * 0.46;
    final boatRow = 0.58;
    var boatDrawn = false;

    for (final n in oceanNodes) {
      if (!boatDrawn && n.rowNorm >= boatRow) {
        boatDrawn = true;
        _paintSailboat(canvas, size);
      }
      final z = n.rowNorm;
      final persp = 0.35 + z * z * 1.45;
      final sx = (n.u0 - 0.5) * w * (1.0 + z * 0.45) + w * 0.5 + tiltX * z * 20;
      final wave =
          math.sin(n.u0 * 11.5 - elapsed * 1.5 + z * 5.2) * 5.2 * persp +
          math.cos(n.u0 * 19.0 + elapsed * 1.1 - z * 7.8) * 2.4 * persp;
      final sy = horizonY + math.pow(z, 1.55).toDouble() * (h - horizonY + 12) + wave;
      final crest = (( -wave / (6.5 * persp)) * 0.5 + 0.5).clamp(0.0, 1.0);
      final tw = 0.72 + 0.28 * math.sin(elapsed * n.twFreq + n.twPhase);
      final r = (0.38 + z * 0.95 + crest * 0.32) * n.jitterR;
      final a = (0.14 + z * 0.40 + crest * 0.38) * tw;
      starPaint.color = Color.fromRGBO(236, 246, 255, a.clamp(0.0, 0.95));
      canvas.drawCircle(Offset(sx, sy), r, starPaint);
    }
    if (!boatDrawn) _paintSailboat(canvas, size);
  }

  void _paintSailboat(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final bx = w * 0.52 + math.sin(elapsed * 0.35) * w * 0.08 + tiltX * 26;
    final by = h * 0.66 + math.sin(elapsed * 1.45) * 4.5;
    final wakePaint = Paint()..blendMode = BlendMode.plus;
    for (final wk in boatWake) {
      final fade = (1.0 - wk.age / wk.life).clamp(0.0, 1.0);
      wakePaint.color = Color.fromRGBO(240, 248, 255, fade * 0.55);
      canvas.drawCircle(Offset(wk.x, wk.y), wk.r, wakePaint);
    }
    canvas.save();
    canvas.translate(bx, by);
    canvas.rotate(math.sin(elapsed * 1.45 + 0.5) * 0.06);
    final hull = Path()
      ..moveTo(-14, 0)
      ..quadraticBezierTo(0, 6.5, 16, -0.5)
      ..lineTo(12, 4.5)
      ..lineTo(-11, 4.5)
      ..close();
    canvas.drawPath(hull, Paint()..color = const Color.fromRGBO(248, 252, 255, 0.92));
    final mainSail = Path()
      ..moveTo(0, -1)
      ..lineTo(0, -24)
      ..quadraticBezierTo(11, -13, 12, -2)
      ..close();
    canvas.drawPath(mainSail, Paint()..color = const Color.fromRGBO(255, 255, 255, 0.95));
    final jib = Path()
      ..moveTo(-1.5, -1)
      ..lineTo(-1.5, -18)
      ..quadraticBezierTo(-8, -9, -10, -2)
      ..close();
    canvas.drawPath(jib, Paint()..color = const Color.fromRGBO(230, 242, 255, 0.85));
    canvas.restore();
  }

  // ==================== 7. PAINT BLOOM (Calligraphy Vines + Notched Silk Blossoms) ====================
  void _drawNotchedPetal(Canvas canvas, double r, Color col) {
    final p = Path()
      ..moveTo(0, 0)
      ..cubicTo(-r * 0.52, -r * 0.38, -r * 0.44, -r * 0.96, -r * 0.12, -r)
      ..quadraticBezierTo(0, -r * 0.82, r * 0.12, -r)
      ..cubicTo(r * 0.44, -r * 0.96, r * 0.52, -r * 0.38, 0, 0)
      ..close();
    canvas.drawPath(p, Paint()..color = col);
  }

  void _paintBloom(Canvas canvas, Size size) {
    const hues = [Color(0xFFFFD6E0), Color(0xFFFFE4C4), Color(0xFFE6DCFF)];
    final vinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final v in vines) {
      final grow = (v.age / 2.2).clamp(0.0, 1.0);
      final fadeOut = ((v.life - v.age) / 1.8).clamp(0.0, 1.0);
      vinePaint.color = Color.fromRGBO(186, 212, 194, 0.52 * fadeOut);
      const steps = 16;
      for (var s = 0; s < steps; s++) {
        final t0 = (s / steps) * grow, t1 = ((s + 1) / steps) * grow;
        vinePaint.strokeWidth = (1 - t0) * 2.4 + 0.5;
        canvas.drawLine(v.pointAt(t0), v.pointAt(t1), vinePaint);
      }
      if (v.age > 1.6) {
        final open = ((v.age - 1.6) / 1.8).clamp(0.0, 1.0);
        final dissolve = v.age > 5.8 ? (1.0 - ((v.age - 5.8) / 1.4).clamp(0.0, 1.0)) : 1.0;
        final tip = v.pointAt(1.0);
        canvas.save();
        canvas.translate(tip.dx, tip.dy);
        for (var k = 0; k < 10; k++) {
          canvas.save();
          canvas.rotate(k * (math.pi * 2 / 10) + open * 0.4);
          final r = (k.isEven ? 14.0 : 10.5) * open;
          _drawNotchedPetal(canvas, r, hues[v.hueIdx].withValues(alpha: 0.72 * fadeOut * dissolve));
          canvas.restore();
        }
        canvas.drawCircle(
          Offset.zero,
          2.6 * open,
          Paint()..color = Color.fromRGBO(255, 224, 138, 0.9 * fadeOut * dissolve),
        );
        canvas.restore();
      }
    }

    for (final p in shedPetals) {
      final fade = (1.0 - p.age / p.life).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.rot);
      _drawNotchedPetal(canvas, p.r, hues[p.hueIdx].withValues(alpha: fade * 0.78));
      canvas.restore();
    }
  }

  // ==================== 8. PAINT FISH (8-Segment Spine S-Wave) ====================
  void _paintFish(Canvas canvas, Size size) {
    final bubblePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (final b in fishBubbles) {
      final fade = (1.0 - b.age / b.life).clamp(0.0, 1.0);
      bubblePaint.color = Color.fromRGBO(210, 238, 255, fade * 0.55);
      canvas.drawCircle(Offset(b.x, b.y), b.r, bubblePaint);
    }

    for (final f in fish) {
      final baseCol = f.gold ? const Color(0xFFFFD8A6) : const Color(0xFFCDEEFF);
      canvas.save();
      canvas.translate(f.x, f.y);
      canvas.rotate(f.heading);
      canvas.scale(f.scale);
      final tailWag = math.sin(elapsed * 7.5 + f.phase);
      // 8-segment spine ribbon + gossamer twin-lobe tail
      final body = Path()
        ..moveTo(12, 0)
        ..quadraticBezierTo(4, -5.2, -6, tailWag * 2.2 - 2.6)
        ..lineTo(-14, tailWag * 5.2)
        ..lineTo(-6, tailWag * 2.2 + 2.6)
        ..quadraticBezierTo(4, 5.2, 12, 0)
        ..close();
      canvas.drawPath(body, Paint()..color = baseCol.withValues(alpha: 0.78));
      final tail = Path()
        ..moveTo(-12, tailWag * 4.5)
        ..quadraticBezierTo(-18, tailWag * 7.5 - 6.5, -22, tailWag * 8.5 - 4.5)
        ..quadraticBezierTo(-17, tailWag * 6.0, -22, tailWag * 8.5 + 4.5)
        ..quadraticBezierTo(-18, tailWag * 7.5 + 6.5, -12, tailWag * 4.5)
        ..close();
      canvas.drawPath(tail, Paint()..color = baseCol.withValues(alpha: 0.42));
      canvas.restore();
    }
  }

  // ==================== 9. PAINT PUPPY (Teddy + Cockapoo + Husky Top-Down) ====================
  void _paintPuppy(Canvas canvas, Size size) {
    final pawPaint = Paint()..blendMode = BlendMode.plus;
    for (final pw in pawPrints) {
      final fade = (1.0 - pw.age / pw.life).clamp(0.0, 1.0);
      pawPaint.color = Color.fromRGBO(255, 224, 162, fade * 0.42);
      canvas.save();
      canvas.translate(pw.x, pw.y);
      canvas.rotate(pw.heading);
      canvas.drawCircle(Offset.zero, 2.0, pawPaint);
      canvas.drawCircle(const Offset(2.6, -1.5), 0.9, pawPaint);
      canvas.drawCircle(const Offset(3.1, 0), 0.9, pawPaint);
      canvas.drawCircle(const Offset(2.6, 1.5), 0.9, pawPaint);
      canvas.restore();
    }

    for (final p in puppies) {
      final isHusky = p.breed == 2;
      final isCockapoo = p.breed == 1;
      final mainCol = isHusky
          ? const Color(0xFF9EA8B6)
          : isCockapoo
          ? const Color(0xFFF0D9B5)
          : const Color(0xFFC47A4A);
      final accentCol = isHusky
          ? const Color(0xFFF2F6FA)
          : isCockapoo
          ? const Color(0xFFD8B88C)
          : const Color(0xFF9E5A30);
      final wag = math.sin((p.pauseTimer > 0 ? p.shakeT * 22 : p.strideT * 1.4)) * 0.42;
      final headShake = p.pauseTimer > 0 ? math.sin(p.shakeT * 24) * 0.22 : 0.0;

      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.heading);
      canvas.scale(p.scale);

      // Tail
      canvas.save();
      canvas.translate(-11, 0);
      canvas.rotate(wag);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(isHusky ? -5.5 : -3.5, 0), width: isHusky ? 11 : 6.5, height: isHusky ? 5.2 : 4.2),
        Paint()..color = isHusky ? accentCol : mainCol,
      );
      canvas.restore();

      // Cohesive chubby plush torso (zero worm squishing!)
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(-1.5, 0), width: 20, height: 14.5),
        Paint()..color = mainCol,
      );
      if (isHusky) {
        // White ruff / saddle accent
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(3.5, 0), width: 10, height: 13),
          Paint()..color = accentCol.withValues(alpha: 0.85),
        );
      }

      // Head + ears
      canvas.save();
      canvas.translate(10.5, 0);
      canvas.rotate(headShake);
      canvas.drawCircle(Offset.zero, 7.2, Paint()..color = mainCol);
      if (isHusky) {
        // White forehead blaze + pointed ears
        canvas.drawOval(Rect.fromCenter(center: const Offset(2.5, 0), width: 7.5, height: 5.5), Paint()..color = accentCol);
        final earL = Path()..moveTo(-2, -4)..lineTo(-6, -8.5)..lineTo(1, -5.5)..close();
        final earR = Path()..moveTo(-2, 4)..lineTo(-6, 8.5)..lineTo(1, 5.5)..close();
        canvas.drawPath(earL, Paint()..color = mainCol);
        canvas.drawPath(earR, Paint()..color = mainCol);
      } else {
        // Soft round drop ears (longer for Cockapoo!)
        final earW = isCockapoo ? 7.8 : 5.6;
        canvas.drawOval(Rect.fromCenter(center: const Offset(-1, -6.5), width: earW, height: 4.4), Paint()..color = accentCol);
        canvas.drawOval(Rect.fromCenter(center: const Offset(-1, 6.5), width: earW, height: 4.4), Paint()..color = accentCol);
      }
      // Tiny dark nose dot
      canvas.drawCircle(const Offset(6.8, 0), 1.4, Paint()..color = const Color(0xFF2B221E));
      canvas.restore();

      canvas.restore();
    }

    // Tiny refined 7.5-8.5px floating bark text (NO hearts!)
    for (final b in barkWords) {
      final fadeIn = (b.age / 0.22).clamp(0.0, 1.0);
      final fadeOut = ((b.life - b.age) / 0.55).clamp(0.0, 1.0);
      final tp = TextPainter(
        text: TextSpan(
          text: b.text,
          style: TextStyle(
            fontSize: b.size,
            fontWeight: FontWeight.w300,
            color: Color.fromRGBO(255, 244, 214, fadeIn * fadeOut * 0.82),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(b.x - tp.width * 0.5, b.y - tp.height * 0.5));
    }
  }

  @override
  bool shouldRepaint(covariant _WeatherPainter oldDelegate) => true;
}
