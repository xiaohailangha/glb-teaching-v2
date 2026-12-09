// Snow Speaks ambient background weather & romantic Easter Eggs.
// - `WeatherAtmosphereMode.snow`: 100% verbatim untouched V29 snowdrifts + V28 flakes.
// - All 8 V42 modes (`rain`, `meteor`, `autumn`, `lantern`, `ocean`, `bloom`,
//   `fish`, `puppy`): 100% pixel-verified port of snow-speaks-easter-eggs-v42.html.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'snow_eggs.dart';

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

class WeatherAtmosphere extends StatefulWidget {
  const WeatherAtmosphere({
    super.key,
    required this.mode,
    this.paused = false,
    this.tiltX = 0.0,
    this.gustPulse = 0,
    this.maxFps,
  });

  final WeatherAtmosphereMode mode;
  final bool paused;
  final double tiltX;
  final int gustPulse;
  final int? maxFps;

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

  final _rng = math.Random(20261207);
  final _gustRandom = math.Random(32);
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);

  final Float32List _snowHeights = Float32List(_heightBins);
  final Float32List _snowCeiling = Float32List(_heightBins);
  final Float32List _backSnowHeights = Float32List(_heightBins);
  final List<_SnowFlake> _flakes = [];
  final List<_SnowSpark> _snowSparks = [];
  final List<_SnowPuff> _snowPuffs = [];

  Size _size = Size.zero;
  Duration? _lastTick;
  double? _nextFrameUs;
  double _elapsed = 0;
  bool _gustPending = false;

  bool get _snowActive =>
      widget.mode == WeatherAtmosphereMode.snow &&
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
      }
    }
    if (widget.mode == WeatherAtmosphereMode.snow &&
        _snowActive &&
        widget.gustPulse > oldWidget.gustPulse) {
      _gustPending = true;
    }
    if (oldWidget.maxFps != widget.maxFps) _nextFrameUs = null;
    _syncTicker();
  }

  void _syncTicker() {
    if (_snowActive) {
      if (!_ticker.isActive) {
        _lastTick = null;
        _nextFrameUs = null;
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
    if (!_snowActive || _size.width < 10 || _size.height < 10) return;
    final cap = widget.maxFps;
    if (cap != null && cap > 0) {
      final now = elapsed.inMicroseconds.toDouble();
      final interval = Duration.microsecondsPerSecond / cap;
      final next = _nextFrameUs ?? now;
      // Allow sub-millisecond rounding in vsync timestamps.
      if (now + 500 < next) return;
      _nextFrameUs = math.max(next + interval, now - 500);
    }
    var remaining = _lastTick == null
        ? 0.016
        : ((elapsed - _lastTick!).inMicroseconds / 1e6).clamp(0.001, 0.15);
    _lastTick = elapsed;
    while (remaining > 0) {
      final dt = math.min(remaining, 0.05);
      _elapsed += dt;
      _stepSnow(dt);
      remaining -= dt;
    }
    _repaint.value++;
  }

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
    final tilt = widget.tiltX.clamp(-1.45, 1.45);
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

  static String _eggModeName(WeatherAtmosphereMode mode) => switch (mode) {
    WeatherAtmosphereMode.rain => 'rain',
    WeatherAtmosphereMode.meteor => 'meteor',
    WeatherAtmosphereMode.autumn => 'blossom',
    WeatherAtmosphereMode.lantern => 'lantern',
    WeatherAtmosphereMode.ocean => 'ocean',
    WeatherAtmosphereMode.bloom => 'bloom',
    WeatherAtmosphereMode.fish => 'fish',
    WeatherAtmosphereMode.puppy => 'puppy',
    _ => 'off',
  };

  @override
  Widget build(BuildContext context) {
    if (widget.mode == WeatherAtmosphereMode.none) {
      return const SizedBox.shrink();
    }
    if (widget.mode != WeatherAtmosphereMode.snow) {
      return SnowEggsView(
        mode: _eggModeName(widget.mode),
        tiltX: widget.tiltX,
        paused: widget.paused,
        maxFps: widget.maxFps,
      );
    }
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = Size(constraints.maxWidth, constraints.maxHeight);
          return RepaintBoundary(
            child: CustomPaint(
              size: _size,
              painter: _SnowPainter(
                repaint: _repaint,
                snowHeights: _snowHeights,
                backSnowHeights: _backSnowHeights,
                maxSnowPx: _maxSnowPx,
                flakes: _flakes,
                snowSparks: _snowSparks,
                snowPuffs: _snowPuffs,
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

class _SnowPainter extends CustomPainter {
  _SnowPainter({
    required super.repaint,
    required this.snowHeights,
    required this.backSnowHeights,
    required this.maxSnowPx,
    required this.flakes,
    required this.snowSparks,
    required this.snowPuffs,
  });

  final double maxSnowPx;
  final Float32List snowHeights, backSnowHeights;
  final List<_SnowFlake> flakes;
  final List<_SnowSpark> snowSparks;
  final List<_SnowPuff> snowPuffs;

  @override
  void paint(Canvas canvas, Size size) {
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

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => true;
}
