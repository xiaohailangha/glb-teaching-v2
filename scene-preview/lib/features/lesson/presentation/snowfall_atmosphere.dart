import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Snow Speaks ambient classroom snowfall with sculpted rolling snowbank,
/// visible snowflake bounce arcs, outward snow-dust scatter, and soft puffs.
class SnowfallAtmosphere extends StatefulWidget {
  const SnowfallAtmosphere({
    super.key,
    this.enabled = true,
    this.paused = false,
  });

  final bool enabled;
  final bool paused;

  @override
  State<SnowfallAtmosphere> createState() => _SnowfallAtmosphereState();
}

class _SnowfallAtmosphereState extends State<SnowfallAtmosphere>
    with SingleTickerProviderStateMixin {
  static const int _flakeCount = 96;
  static const int _heightBins = 144;
  static const double _maxSnowPx = 16.5;
  static const double _bounceProb = 0.48;
  static const double _sprayProb = 0.85;
  static const double _gravity = 270.0;
  static const double _depositAmount = 0.72;

  final _rng = math.Random(20261204);
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);

  final Float32List _snowHeights = Float32List(_heightBins);
  final List<_SnowFlake> _flakes = [];
  final List<_SnowSpark> _sparks = [];
  final List<_SnowPuff> _puffs = [];

  Size _size = Size.zero;
  Duration? _lastTick;
  double _elapsed = 0;

  bool get _active =>
      widget.enabled &&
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
  void didUpdateWidget(covariant SnowfallAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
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

  void _initSnowbank() {
    for (var i = 0; i < _heightBins; i++) {
      final u = i / (_heightBins - 1);
      final edgeTaper =
          math.sin(math.min(1.0, u * 18.0) * math.pi * 0.5) *
          math.sin(math.min(1.0, (1.0 - u) * 18.0) * math.pi * 0.5);
      final drift =
          5.8 +
          math.sin(u * math.pi * 9.0 + 0.5) * 2.2 +
          math.sin(u * math.pi * 21.0 + 1.9) * 1.45 +
          math.cos(u * math.pi * 37.0 + 0.7) * 0.85 +
          math.sin(u * math.pi * 5.0) * 1.1;
      _snowHeights[i] = math.max(1.2, drift * edgeTaper);
    }
  }

  _SnowFlake _createFlake({required bool randomY}) {
    final z = 0.25 + math.pow(_rng.nextDouble(), 1.15).toDouble() * 0.75;
    final w = math.max(1.0, _size.width);
    final h = math.max(40.0, _size.height);
    return _SnowFlake(
      x: _rng.nextDouble() * w,
      y: randomY ? _rng.nextDouble() * (h - 28) : -8 - _rng.nextDouble() * 50,
      z: z,
      r: 0.95 + z * 1.75,
      vy: 28 + z * 48,
      swayAmp: 7 + (1 - z) * 10 + _rng.nextDouble() * 7,
      swayFreq: 0.5 + _rng.nextDouble() * 0.7,
      swayPhase: _rng.nextDouble() * math.pi * 2,
      alpha: 0.35 + z * 0.62,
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
      _snowHeights[i] = math.min(_maxSnowPx, _snowHeights[i] + amount * weight);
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

  void _spawnImpact(double x, double y, double r, double alpha) {
    _puffs.add(
      _SnowPuff(
        x: x,
        y: y,
        r: r * 1.15,
        alpha: math.min(0.95, alpha * 1.05),
        duration: 0.26 + _rng.nextDouble() * 0.12,
      ),
    );
    if (_rng.nextDouble() < _sprayProb) {
      final count = 3 + _rng.nextInt(3);
      for (var k = 0; k < count; k++) {
        final dir = (k.isEven ? 1.0 : -1.0) * (0.45 + _rng.nextDouble() * 0.9);
        _sparks.add(
          _SnowSpark(
            x: x + dir * 1.5,
            y: y - 1.0,
            vx: dir * (28 + _rng.nextDouble() * 52),
            vy: -(42 + _rng.nextDouble() * 64),
            r: 0.75 + _rng.nextDouble() * 0.95,
            alpha: math.min(0.95, alpha * 0.95),
            life: 0.36 + _rng.nextDouble() * 0.24,
          ),
        );
      }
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
    if (_flakes.isEmpty) {
      for (var i = 0; i < _flakeCount; i++) {
        _flakes.add(_createFlake(randomY: true));
      }
    }

    final w = _size.width;
    final h = _size.height;
    for (var i = 0; i < _flakes.length; i++) {
      final f = _flakes[i];
      if (!f.bouncing) {
        f.y += f.vy * dt;
        f.x += math.sin(_elapsed * f.swayFreq + f.swayPhase) * f.swayAmp * dt;
      } else {
        f.vy += _gravity * dt;
        f.y += f.vy * dt;
        f.x += f.vx * dt;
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
          _spawnImpact(f.x, surfaceY, f.r, f.alpha);
        } else {
          _spawnImpact(f.x, surfaceY, f.r, f.alpha);
          _depositSnow(f.x, f.r);
          _flakes[i] = _createFlake(randomY: false);
        }
      }
    }

    for (var i = _sparks.length - 1; i >= 0; i--) {
      final s = _sparks[i];
      s.age += dt;
      if (s.age >= s.life) {
        _sparks.removeAt(i);
        continue;
      }
      s.vy += _gravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      if (s.y >= h - _snowHeightAt(s.x) && s.vy > 0) {
        _sparks.removeAt(i);
      }
    }

    for (var i = _puffs.length - 1; i >= 0; i--) {
      final p = _puffs[i];
      p.age += dt;
      if (p.age >= p.duration) _puffs.removeAt(i);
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
    if (!widget.enabled ||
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
              painter: _SnowfallPainter(
                repaint: _repaint,
                flakes: _flakes,
                sparks: _sparks,
                puffs: _puffs,
                heights: _snowHeights,
                maxSnowPx: _maxSnowPx,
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

  double x, y, z, r, vy;
  double vx = 0;
  final double swayAmp, swayFreq, swayPhase, alpha;
  bool bounced = false;
  bool bouncing = false;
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
  });

  double x, y, vx, vy;
  final double r, alpha, life;
  double age = 0;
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

class _SnowfallPainter extends CustomPainter {
  _SnowfallPainter({
    required Listenable repaint,
    required this.flakes,
    required this.sparks,
    required this.puffs,
    required this.heights,
    required this.maxSnowPx,
  }) : super(repaint: repaint);

  final List<_SnowFlake> flakes;
  final List<_SnowSpark> sparks;
  final List<_SnowPuff> puffs;
  final Float32List heights;
  final double maxSnowPx;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;

    final flakePaint = Paint()..style = PaintingStyle.fill;
    for (final f in flakes) {
      final radius = f.r * 1.55;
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

    final step = w / (heights.length - 1);
    final fillPath = Path()
      ..moveTo(0, h)
      ..lineTo(0, h - heights[0]);
    final crestPath = Path()..moveTo(0, h - heights[0]);

    for (var i = 0; i < heights.length - 1; i++) {
      final x0 = i * step;
      final y0 = h - heights[i];
      final x1 = (i + 1) * step;
      final y1 = h - heights[i + 1];
      final mx = (x0 + x1) * 0.5;
      final my = (y0 + y1) * 0.5;
      fillPath.quadraticBezierTo(x0, y0, mx, my);
      crestPath.quadraticBezierTo(x0, y0, mx, my);
    }
    fillPath
      ..lineTo(w, h - heights.last)
      ..lineTo(w, h)
      ..close();
    crestPath.lineTo(w, h - heights.last);

    final fillPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, h - maxSnowPx),
        Offset(0, h),
        const [
          Color.fromRGBO(248, 252, 255, 0.96),
          Color.fromRGBO(222, 236, 248, 0.92),
          Color.fromRGBO(176, 200, 220, 0.86),
        ],
        const [0.0, 0.42, 1.0],
      );
    canvas.drawPath(fillPath, fillPaint);

    final crestPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color.fromRGBO(255, 255, 255, 0.95);
    canvas.drawPath(crestPath, crestPaint);

    final puffPaint = Paint()..style = PaintingStyle.fill;
    for (final p in puffs) {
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
    for (final s in sparks) {
      final fade = (1.0 - s.age / s.life).clamp(0.0, 1.0);
      sparkPaint.color = Color.fromRGBO(255, 255, 255, s.alpha * fade);
      canvas.drawCircle(Offset(s.x, s.y), s.r, sparkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowfallPainter oldDelegate) => false;
}
