import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../application/trial_classroom_effects.dart';

/// Refined, real-world-ballistics particle fireworks for Snow Speaks.
/// Features graceful comet ascent, 3D spherical burst projection, exponential
/// air-drag + gravity weeping arcs, curved multi-segment ember trails, and
/// gentle incandescent cooling shimmer. Strictly behind 3D Leo & UI controls.
class LessonFireworks extends StatefulWidget {
  const LessonFireworks({super.key, required this.seed, this.cold = false});
  final int seed;
  final bool cold;
  static const coldColors = [Color(0xFFF4F8FF), Color(0xFFCFEFE7)];

  @override
  State<LessonFireworks> createState() => _LessonFireworksState();
}

class _LessonFireworksState extends State<LessonFireworks>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);
  late final math.Random _rng = math.Random(widget.seed);
  late final List<_LaunchPlan> _plans;
  final List<_Rocket> _rockets = [];
  final List<_FireworkSpark> _sparks = [];
  final List<_FlashGlow> _flashes = [];
  final List<_DustEmber> _embers = [];

  Size _size = Size.zero;
  Duration? _lastTick;
  double _elapsed = 0;
  bool _initialized = false;
  bool _finished = false;

  double get _totalDuration => widget.cold
      ? math.max(4.8, TrialClassroomEffects.coldDuration.inMilliseconds / 1000.0)
      : 3.65;

  @override
  void initState() {
    super.initState();
    _plans = widget.cold ? _buildColdPlans() : _buildCelebrationPlans();
    _ticker = createTicker(_onTick);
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

  List<_LaunchPlan> _buildCelebrationPlans() {
    // 3 gracefully staggered refined bursts, avoiding heavy overlap over text.
    const palettes = [
      (Color(0xFFFFD89B), Color(0xFFFFA95E)), // Champagne gold -> warm amber
      (Color(0xFFA8F5E0), Color(0xFF7AD8F2)), // Mint ice -> sky silver
      (Color(0xFFE6C8FF), Color(0xFFFFB7CE)), // Soft lavender -> rose gold
    ];
    final anchors = [
      (0.22, 0.28, 0.04, 0.50, 0.96, true),
      (0.66, 0.24, 0.34, 0.54, 0.88, false),
      (0.41, 0.34, 0.68, 0.52, 0.84, true),
    ];
    return [
      for (var i = 0; i < anchors.length; i++)
        _LaunchPlan(
          launchAt: anchors[i].$3,
          ascentDuration: anchors[i].$4,
          targetXNorm: (anchors[i].$1 + (_rng.nextDouble() - 0.5) * 0.05)
              .clamp(0.12, 0.88),
          targetYNorm: (anchors[i].$2 + (_rng.nextDouble() - 0.5) * 0.04)
              .clamp(0.16, 0.44),
          scale: anchors[i].$5,
          willow: anchors[i].$6,
          primary: palettes[(widget.seed + i) % palettes.length].$1,
          secondary: palettes[(widget.seed + i) % palettes.length].$2,
          sparkCount: anchors[i].$6 ? 88 : 96,
        ),
    ];
  }

  List<_LaunchPlan> _buildColdPlans() {
    // 3 majestic slow-weeping silver-white stardust willow shells.
    const c0 = Color(0xFFF4F8FF);
    const c1 = Color(0xFFCFEFE7);
    final anchors = [
      (0.20, 0.27, 0.05, 0.58, 1.04),
      (0.54, 0.22, 0.48, 0.62, 1.10),
      (0.35, 0.33, 1.02, 0.58, 0.95),
    ];
    return [
      for (var i = 0; i < anchors.length; i++)
        _LaunchPlan(
          launchAt: anchors[i].$3,
          ascentDuration: anchors[i].$4,
          targetXNorm: (anchors[i].$1 + (_rng.nextDouble() - 0.5) * 0.04)
              .clamp(0.14, 0.86),
          targetYNorm: (anchors[i].$2 + (_rng.nextDouble() - 0.5) * 0.04)
              .clamp(0.16, 0.42),
          scale: anchors[i].$5,
          willow: true,
          primary: i.isEven ? c0 : c1,
          secondary: i.isEven ? c1 : c0,
          sparkCount: 104,
        ),
    ];
  }

  void _spawnRocket(_LaunchPlan plan) {
    final w = _size.width;
    final h = _size.height;
    final tx = w * plan.targetXNorm;
    final ty = h * plan.targetYNorm;
    final sx = (tx + (_rng.nextDouble() - 0.5) * w * 0.06).clamp(16.0, w - 16.0);
    final sy = h + 6.0;
    _rockets.add(
      _Rocket(
        plan: plan,
        startX: sx,
        startY: sy,
        targetX: tx,
        targetY: ty,
        x: sx,
        y: sy,
        duration: plan.ascentDuration,
      ),
    );
  }

  void _detonate(_Rocket rocket) {
    final plan = rocket.plan;
    final cx = rocket.targetX;
    final cy = rocket.targetY;
    final minDim = math.min(_size.width, _size.height);
    // Calibrate burst speed to viewport so trajectories feel spacious & unhurried.
    final baseSpeed = minDim * (plan.willow ? 0.48 : 0.54) * plan.scale;

    _flashes.add(
      _FlashGlow(
        x: cx,
        y: cy,
        maxRadius: minDim * 0.075 * plan.scale,
        color: plan.primary,
        duration: 0.22,
      ),
    );

    // 3D Fibonacci sphere distribution projected to 2D for authentic spherical depth.
    final count = plan.sparkCount;
    final goldenAngle = math.pi * (3.0 - math.sqrt(5.0));
    final rotY = _rng.nextDouble() * math.pi * 2;
    final rotX = (_rng.nextDouble() - 0.5) * 0.55;
    final cosY = math.cos(rotY), sinY = math.sin(rotY);
    final cosX = math.cos(rotX), sinX = math.sin(rotX);

    for (var i = 0; i < count; i++) {
      final y3 = 1.0 - (i / math.max(1, count - 1)) * 2.0;
      final rSlice = math.sqrt(math.max(0.0, 1.0 - y3 * y3));
      final theta = goldenAngle * i + (_rng.nextDouble() - 0.5) * 0.18;
      var x3 = math.cos(theta) * rSlice;
      var z3 = math.sin(theta) * rSlice;

      // Random 3D shell tilt so no two bursts share identical symmetry.
      final rx = x3 * cosY - z3 * sinY;
      final rz1 = x3 * sinY + z3 * cosY;
      final ry = y3 * cosX - rz1 * sinX;
      final rz = y3 * sinX + rz1 * cosX;

      final speedJitter = 0.84 + _rng.nextDouble() * 0.28;
      // Inner core shell (~22% of particles) blooms slightly tighter for 3D fullness.
      final inner = i % 5 == 0;
      final speed = baseSpeed * speedJitter * (inner ? 0.56 : 1.0);
      final depth = (rz + 1.0) * 0.5; // 0 (far) .. 1 (near)

      final drag = plan.willow
          ? (2.15 + _rng.nextDouble() * 0.45)
          : (2.45 + _rng.nextDouble() * 0.55);
      final gravity = plan.willow
          ? (62.0 + _rng.nextDouble() * 16.0)
          : (54.0 + _rng.nextDouble() * 14.0);
      final life = (widget.cold ? 2.55 : 2.15) + _rng.nextDouble() * 0.72;

      _sparks.add(
        _FireworkSpark(
          x: cx,
          y: cy,
          vx: rx * speed,
          vy: ry * speed,
          depth: depth,
          drag: drag,
          gravity: gravity,
          radius: (0.48 + depth * 0.62) * (inner ? 0.85 : 1.0), // Razor-sharp pinpoint stars (0.48 - 1.10 px)
          life: life,
          primary: inner ? plan.secondary : plan.primary,
          secondary: plan.secondary,
          willow: plan.willow,
          twinklePhase: _rng.nextDouble() * math.pi * 2,
          twinkleRate: 11.0 + _rng.nextDouble() * 10.0,
          glitter: _rng.nextDouble() < (widget.cold ? 0.55 : 0.36),
          maxTrail: plan.willow ? 11 : 8,
        ),
      );
    }
  }

  void _onTick(Duration timestamp) {
    if (_size.isEmpty) return;
    final prev = _lastTick;
    _lastTick = timestamp;
    if (prev == null) {
      _initialized = true;
      return;
    }
    final dt = ((timestamp - prev).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    if (dt <= 0) return;

    _elapsed += dt;

    // 1. Trigger scheduled rocket launches.
    for (final plan in _plans) {
      if (!plan.launched && _elapsed >= plan.launchAt) {
        plan.launched = true;
        _spawnRocket(plan);
      }
    }

    // 2. Step rising rockets (natural ease-out deceleration under gravity).
    for (var i = _rockets.length - 1; i >= 0; i--) {
      final r = _rockets[i];
      r.age += dt;
      final t = (r.age / r.duration).clamp(0.0, 1.0);
      // Realistic upward deceleration: fast launch, gentle slow apex.
      final easeY = 1.0 - math.pow(1.0 - t, 2.35).toDouble();
      final curveX = math.sin(t * math.pi) * (r.targetX - r.startX) * 0.25;
      r.x = r.startX + (r.targetX - r.startX) * t + curveX;
      r.y = r.startY + (r.targetY - r.startY) * easeY;
      r.trail.add(Offset(r.x, r.y));
      if (r.trail.length > 9) r.trail.removeAt(0);

      // Shed fine ascent embers.
      if (_rng.nextDouble() < 0.65) {
        _embers.add(
          _DustEmber(
            x: r.x + (_rng.nextDouble() - 0.5) * 2.0,
            y: r.y + (_rng.nextDouble() - 0.5) * 2.0,
            vx: (_rng.nextDouble() - 0.5) * 14.0,
            vy: 18.0 + _rng.nextDouble() * 24.0,
            life: 0.30 + _rng.nextDouble() * 0.22,
            color: r.plan.primary,
          ),
        );
      }

      if (t >= 1.0) {
        _detonate(r);
        _rockets.removeAt(i);
      }
    }

    // 3. Step burst sparks with exponential air drag + gravity weeping arc.
    for (var i = _sparks.length - 1; i >= 0; i--) {
      final s = _sparks[i];
      s.age += dt;
      if (s.age >= s.life) {
        _sparks.removeAt(i);
        continue;
      }
      s.trail.add(Offset(s.x, s.y));
      if (s.trail.length > s.maxTrail) s.trail.removeAt(0);

      final dragFactor = math.exp(-s.drag * dt);
      s.vx *= dragFactor;
      s.vy = s.vy * dragFactor + s.gravity * dt;
      // Gentle atmospheric drift near end of fall.
      final drift = math.sin(_elapsed * 1.8 + s.twinklePhase) * 3.5;
      s.x += (s.vx + drift) * dt;
      s.y += s.vy * dt;
    }

    // 4. Step ascent embers & burst flashes.
    for (var i = _embers.length - 1; i >= 0; i--) {
      final e = _embers[i];
      e.age += dt;
      if (e.age >= e.life) {
        _embers.removeAt(i);
        continue;
      }
      e.vy += 45.0 * dt;
      e.x += e.vx * dt;
      e.y += e.vy * dt;
    }

    for (var i = _flashes.length - 1; i >= 0; i--) {
      final f = _flashes[i];
      f.age += dt;
      if (f.age >= f.duration) _flashes.removeAt(i);
    }

    _repaint.value++;

    final allLaunched = _plans.every((p) => p.launched);
    if (allLaunched &&
        _rockets.isEmpty &&
        _sparks.isEmpty &&
        _embers.isEmpty &&
        _flashes.isEmpty &&
        _elapsed >= _totalDuration * 0.7) {
      _finished = true;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return const SizedBox.shrink();
    }
    return ExcludeSemantics(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _size = constraints.biggest;
            if (!_initialized && !_finished && !_ticker.isActive) {
              _lastTick = null;
              _ticker.start();
            }
            return RepaintBoundary(
              child: CustomPaint(
                size: _size,
                painter: _FireworkPainter(
                  repaint: _repaint,
                  rockets: _rockets,
                  sparks: _sparks,
                  flashes: _flashes,
                  embers: _embers,
                  cold: widget.cold,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LaunchPlan {
  _LaunchPlan({
    required this.launchAt,
    required this.ascentDuration,
    required this.targetXNorm,
    required this.targetYNorm,
    required this.scale,
    required this.willow,
    required this.primary,
    required this.secondary,
    required this.sparkCount,
  });
  final double launchAt, ascentDuration, targetXNorm, targetYNorm, scale;
  final bool willow;
  final Color primary, secondary;
  final int sparkCount;
  bool launched = false;
}

class _Rocket {
  _Rocket({
    required this.plan,
    required this.startX,
    required this.startY,
    required this.targetX,
    required this.targetY,
    required this.x,
    required this.y,
    required this.duration,
  });
  final _LaunchPlan plan;
  final double startX, startY, targetX, targetY, duration;
  double x, y, age = 0;
  final List<Offset> trail = [];
}

class _FireworkSpark {
  _FireworkSpark({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.depth,
    required this.drag,
    required this.gravity,
    required this.radius,
    required this.life,
    required this.primary,
    required this.secondary,
    required this.willow,
    required this.twinklePhase,
    required this.twinkleRate,
    required this.glitter,
    required this.maxTrail,
  });
  double x, y, vx, vy, age = 0;
  final double depth, drag, gravity, radius, life, twinklePhase, twinkleRate;
  final Color primary, secondary;
  final bool willow, glitter;
  final int maxTrail;
  final List<Offset> trail = [];
}

class _FlashGlow {
  _FlashGlow({
    required this.x,
    required this.y,
    required this.maxRadius,
    required this.color,
    required this.duration,
  });
  final double x, y, maxRadius, duration;
  final Color color;
  double age = 0;
}

class _DustEmber {
  _DustEmber({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.life,
    required this.color,
  });
  double x, y, vx, vy, age = 0;
  final double life;
  final Color color;
}

class _FireworkPainter extends CustomPainter {
  _FireworkPainter({
    required Listenable repaint,
    required this.rockets,
    required this.sparks,
    required this.flashes,
    required this.embers,
    required this.cold,
  }) : super(repaint: repaint);

  final List<_Rocket> rockets;
  final List<_FireworkSpark> sparks;
  final List<_FlashGlow> flashes;
  final List<_DustEmber> embers;
  final bool cold;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // 1. Subtle burst ignition bloom (soft, quick, never blocks text).
    final flashPaint = Paint()..style = PaintingStyle.fill;
    for (final f in flashes) {
      final t = (f.age / f.duration).clamp(0.0, 1.0);
      final ease = 1.0 - (1.0 - t) * (1.0 - t);
      final r = f.maxRadius * (0.25 + 0.75 * ease);
      final a = (1.0 - t) * (1.0 - t) * (cold ? 0.14 : 0.18);
      flashPaint.shader = ui.Gradient.radial(
        Offset(f.x, f.y),
        r,
        [
          Colors.white.withValues(alpha: a * 1.15),
          f.color.withValues(alpha: a * 0.65),
          f.color.withValues(alpha: 0),
        ],
        const [0.0, 0.42, 1.0],
      );
      canvas.drawCircle(Offset(f.x, f.y), r, flashPaint);
    }

    // 2. Ascent comet trails & embers.
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dotPaint = Paint()..style = PaintingStyle.fill;

    for (final e in embers) {
      final t = (e.age / e.life).clamp(0.0, 1.0);
      final a = (1.0 - t) * (1.0 - t) * 0.65;
      dotPaint.color = e.color.withValues(alpha: a);
      canvas.drawCircle(Offset(e.x, e.y), 0.75 + (1.0 - t) * 0.45, dotPaint);
    }

    for (final r in rockets) {
      if (r.trail.length >= 2) {
        for (var i = 1; i < r.trail.length; i++) {
          final frac = i / r.trail.length;
          linePaint
            ..strokeWidth = 0.6 + frac * 1.35
            ..color = Color.lerp(
              r.plan.primary,
              Colors.white,
              frac * 0.7,
            )!.withValues(alpha: frac * 0.72);
          canvas.drawLine(r.trail[i - 1], r.trail[i], linePaint);
        }
      }
      dotPaint.color = Colors.white.withValues(alpha: 0.92);
      canvas.drawCircle(Offset(r.x, r.y), 1.65, dotPaint);
    }

    // 3. Real-ballistics burst sparks with curved ember trails & cooling glow.
    final glowPaint = Paint()..style = PaintingStyle.fill;
    for (final s in sparks) {
      final t = (s.age / s.life).clamp(0.0, 1.0);
      // Graceful fade curve: stays crisp through apex, dissolves silkily.
      var alpha = t < 0.12
          ? (t / 0.12)
          : math.pow(1.0 - ((t - 0.12) / 0.88), 1.55).toDouble();
      // Depth attenuation (farther back particles are softer).
      alpha *= (0.48 + 0.52 * s.depth);

      // Gentle stroboscopic shimmer in the final 45% of flight.
      if (s.glitter && t > 0.48) {
        final pulse =
            0.55 + 0.45 * math.sin(s.age * s.twinkleRate + s.twinklePhase);
        alpha *= pulse;
      }
      if (alpha <= 0.015) continue;

      // Thermal color cooling: white-hot -> primary tint -> warm/cool ember.
      final headColor = t < 0.20
          ? Color.lerp(Colors.white, s.primary, t / 0.20)!
          : Color.lerp(s.primary, s.secondary, ((t - 0.20) / 0.80).clamp(0, 1))!;

      // Curved multi-segment tapering trail.
      if (s.trail.isNotEmpty) {
        final len = s.trail.length;
        for (var i = 0; i < len; i++) {
          final p0 = s.trail[i];
          final p1 = i + 1 < len ? s.trail[i + 1] : Offset(s.x, s.y);
          final frac = (i + 1) / (len + 1);
          final segAlpha = alpha * frac * frac * (s.willow ? 0.78 : 0.62);
          if (segAlpha <= 0.01) continue;
          linePaint
            ..strokeWidth = (0.30 + frac * s.radius * 0.85)
            ..color = headColor.withValues(alpha: segAlpha);
          canvas.drawLine(p0, p1, linePaint);
        }
      }

      // Ultra-tight subtle corona + razor-sharp pinpoint incandescent core (zero blurry cotton-ball halo).
      final coronaR = s.radius * 1.65;
      glowPaint.shader = ui.Gradient.radial(
        Offset(s.x, s.y),
        coronaR,
        [
          headColor.withValues(alpha: alpha * 0.34),
          headColor.withValues(alpha: 0),
        ],
        const [0.0, 1.0],
      );
      canvas.drawCircle(Offset(s.x, s.y), coronaR, glowPaint);

      dotPaint.color = Color.lerp(
        Colors.white,
        headColor,
        (t * 0.65).clamp(0.0, 1.0),
      )!.withValues(alpha: math.min(0.98, alpha * 1.05));
      canvas.drawCircle(Offset(s.x, s.y), s.radius, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_FireworkPainter oldDelegate) => false;
}
