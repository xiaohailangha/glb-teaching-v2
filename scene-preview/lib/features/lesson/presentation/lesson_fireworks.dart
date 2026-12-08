import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../application/trial_classroom_effects.dart';

/// V42 Haute Japanese Kamuro Willow Fireworks for Snow Speaks.
/// True blackbody cooling ramp (incandescent white -> champagne gold -> warm amber-bronze,
/// paired with platinum silver), generous 170-230px bloom diameter, hair-thin tapered
/// parabolic weeping willow arcs (0.72px -> 0.25px), inner pearl pistil, crackling
/// stardust embers, and ~14% random tip secondary Senrin-giku micro-bursts (45-64px).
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
  late final List<_ShellPlan> _plans;
  final List<_Rocket> _rockets = [];
  final List<_WillowSpark> _sparks = [];
  final List<_FlashBloom> _flashes = [];
  final List<_CracklingGlitter> _glitter = [];

  Size _size = Size.zero;
  Duration? _lastTick;
  double _elapsed = 0;
  bool _finished = false;

  double get _totalDuration => widget.cold
      ? math.max(5.0, TrialClassroomEffects.coldDuration.inMilliseconds / 1000.0)
      : 4.15;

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

  List<_ShellPlan> _buildCelebrationPlans() {
    final anchors = [
      (0.24, 0.28, 0.04, 0.50, 1.00, false),
      (0.72, 0.24, 0.36, 0.54, 0.94, true),
      (0.46, 0.32, 0.72, 0.52, 0.88, false),
    ];
    return [
      for (var i = 0; i < anchors.length; i++)
        _ShellPlan(
          launchAt: anchors[i].$3,
          ascentDur: anchors[i].$4,
          targetXNorm: (anchors[i].$1 + (_rng.nextDouble() - 0.5) * 0.06).clamp(0.14, 0.86),
          targetYNorm: (anchors[i].$2 + (_rng.nextDouble() - 0.5) * 0.05).clamp(0.16, 0.42),
          scale: anchors[i].$5,
          platinum: anchors[i].$6,
          sparkCount: 92,
        ),
    ];
  }

  List<_ShellPlan> _buildColdPlans() {
    final anchors = [
      (0.22, 0.27, 0.05, 0.56, 1.05),
      (0.56, 0.22, 0.48, 0.60, 1.10),
      (0.36, 0.33, 0.98, 0.56, 0.96),
    ];
    return [
      for (var i = 0; i < anchors.length; i++)
        _ShellPlan(
          launchAt: anchors[i].$3,
          ascentDur: anchors[i].$4,
          targetXNorm: (anchors[i].$1 + (_rng.nextDouble() - 0.5) * 0.05).clamp(0.14, 0.86),
          targetYNorm: (anchors[i].$2 + (_rng.nextDouble() - 0.5) * 0.04).clamp(0.16, 0.42),
          scale: anchors[i].$5,
          platinum: true,
          sparkCount: 104,
        ),
    ];
  }

  void _detonate(_Rocket r) {
    _flashes.add(_FlashBloom(x: r.x, y: r.y, maxR: 34 * r.scale, platinum: r.platinum));

    // Inner pearl pistil (delicate pinpoint core)
    for (var i = 0; i < 18; i++) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final spd = (42 + _rng.nextDouble() * 34) * r.scale;
      _sparks.add(
        _WillowSpark(
          x: r.x,
          y: r.y,
          vx: math.cos(ang) * spd,
          vy: math.sin(ang) * spd,
          drag: 3.1,
          gravity: 34,
          life: 0.72 + _rng.nextDouble() * 0.32,
          platinum: !r.platinum,
          secondaryEligible: false,
          widthStart: 0.62,
        ),
      );
    }

    // Main Kamuro weeping willow crown (generous 170-230px bloom: v0 210..262, drag 2.65)
    for (var i = 0; i < r.sparkCount; i++) {
      final theta = _rng.nextDouble() * math.pi * 2;
      final cosPhi = 2 * _rng.nextDouble() - 1;
      final sinPhi = math.sqrt(math.max(0.0, 1 - cosPhi * cosPhi));
      final v0 = (210 + _rng.nextDouble() * 52) * r.scale;
      _sparks.add(
        _WillowSpark(
          x: r.x,
          y: r.y,
          vx: math.cos(theta) * sinPhi * v0,
          vy: math.sin(theta) * sinPhi * v0,
          drag: 2.65,
          gravity: 48,
          life: 1.65 + _rng.nextDouble() * 0.85,
          platinum: r.platinum,
          // ~14% random tips trigger secondary Senrin-giku micro-burst!
          secondaryEligible: _rng.nextDouble() < 0.14,
          widthStart: 0.72,
        ),
      );
    }
  }

  void _spawnSenrinGiku(double x, double y, bool platinum) {
    // Secondary Senrin-giku micro-burst (45-64px diameter)
    for (var i = 0; i < 16; i++) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final spd = 62 + _rng.nextDouble() * 32;
      _sparks.add(
        _WillowSpark(
          x: x,
          y: y,
          vx: math.cos(ang) * spd,
          vy: math.sin(ang) * spd,
          drag: 3.3,
          gravity: 36,
          life: 0.58 + _rng.nextDouble() * 0.28,
          platinum: platinum,
          secondaryEligible: false,
          widthStart: 0.48,
        ),
      );
    }
  }

  void _onTick(Duration elapsed) {
    if (_size.width < 10 || _size.height < 10) return;
    final dt = _lastTick == null
        ? 0.016
        : ((elapsed - _lastTick!).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    _elapsed += dt;

    for (final plan in _plans) {
      if (!plan.launched && _elapsed >= plan.launchAt) {
        plan.launched = true;
        final tx = _size.width * plan.targetXNorm;
        final ty = _size.height * plan.targetYNorm;
        _rockets.add(
          _Rocket(
            startX: tx + (_rng.nextDouble() - 0.5) * 44,
            startY: _size.height + 12,
            targetX: tx,
            targetY: ty,
            duration: plan.ascentDur,
            scale: plan.scale,
            platinum: plan.platinum,
            sparkCount: plan.sparkCount,
          ),
        );
      }
    }

    for (var i = _rockets.length - 1; i >= 0; i--) {
      final r = _rockets[i];
      r.age += dt;
      final t = (r.age / r.duration).clamp(0.0, 1.0);
      final ease = 1.0 - math.pow(1.0 - t, 2.2).toDouble();
      r.x = r.startX + (r.targetX - r.startX) * ease;
      r.y = r.startY + (r.targetY - r.startY) * ease;
      r.trail.add(Offset(r.x, r.y));
      if (r.trail.length > 7) r.trail.removeAt(0);
      if (t >= 1.0) {
        _detonate(r);
        _rockets.removeAt(i);
      }
    }

    for (var i = _sparks.length - 1; i >= 0; i--) {
      final s = _sparks[i];
      s.age += dt;
      if (s.age >= s.life) {
        if (s.secondaryEligible) {
          _spawnSenrinGiku(s.x, s.y, s.platinum);
        }
        _sparks.removeAt(i);
        continue;
      }
      final damp = math.exp(-s.drag * dt);
      s.vx *= damp;
      s.vy = s.vy * damp + s.gravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      s.trail.add(Offset(s.x, s.y));
      if (s.trail.length > 9) s.trail.removeAt(0);

      if (s.age > s.life * 0.55 && _rng.nextDouble() < dt * 2.2 && _glitter.length < 90) {
        _glitter.add(
          _CracklingGlitter(
            x: s.x,
            y: s.y,
            r: 0.65 + _rng.nextDouble() * 0.75,
            platinum: s.platinum,
            life: 0.24 + _rng.nextDouble() * 0.18,
          ),
        );
      }
    }

    for (var i = _flashes.length - 1; i >= 0; i--) {
      _flashes[i].age += dt;
      if (_flashes[i].age >= _flashes[i].life) _flashes.removeAt(i);
    }

    for (var i = _glitter.length - 1; i >= 0; i--) {
      _glitter[i].age += dt;
      if (_glitter[i].age >= _glitter[i].life) _glitter.removeAt(i);
    }

    if (_elapsed >= _totalDuration && _rockets.isEmpty && _sparks.isEmpty && _glitter.isEmpty) {
      _finished = true;
      _ticker.stop();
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
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = Size(constraints.maxWidth, constraints.maxHeight);
          return RepaintBoundary(
            child: CustomPaint(
              size: _size,
              painter: _KamuroPainter(
                repaint: _repaint,
                rockets: _rockets,
                sparks: _sparks,
                flashes: _flashes,
                glitter: _glitter,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ShellPlan {
  _ShellPlan({
    required this.launchAt, required this.ascentDur,
    required this.targetXNorm, required this.targetYNorm,
    required this.scale, required this.platinum, required this.sparkCount,
  });
  final double launchAt, ascentDur, targetXNorm, targetYNorm, scale;
  final bool platinum;
  final int sparkCount;
  bool launched = false;
}

class _Rocket {
  _Rocket({
    required this.startX, required this.startY, required this.targetX, required this.targetY,
    required this.duration, required this.scale, required this.platinum, required this.sparkCount,
  }) : x = startX, y = startY;
  final double startX, startY, targetX, targetY, duration, scale;
  final bool platinum;
  final int sparkCount;
  double x, y, age = 0;
  final List<Offset> trail = [];
}

class _WillowSpark {
  _WillowSpark({
    required this.x, required this.y, required this.vx, required this.vy,
    required this.drag, required this.gravity, required this.life,
    required this.platinum, required this.secondaryEligible, required this.widthStart,
  });
  double x, y, vx, vy, age = 0;
  final double drag, gravity, life, widthStart;
  final bool platinum, secondaryEligible;
  final List<Offset> trail = [];
}

class _FlashBloom {
  _FlashBloom({required this.x, required this.y, required this.maxR, required this.platinum});
  final double x, y, maxR;
  final bool platinum;
  double age = 0;
  final double life = 0.28;
}

class _CracklingGlitter {
  _CracklingGlitter({required this.x, required this.y, required this.r, required this.platinum, required this.life});
  final double x, y, r, life;
  final bool platinum;
  double age = 0;
}

class _KamuroPainter extends CustomPainter {
  _KamuroPainter({
    required super.repaint,
    required this.rockets,
    required this.sparks,
    required this.flashes,
    required this.glitter,
  });

  final List<_Rocket> rockets;
  final List<_WillowSpark> sparks;
  final List<_FlashBloom> flashes;
  final List<_CracklingGlitter> glitter;

  Color _blackbodyColor(double k, bool platinum, double alpha) {
    if (platinum) {
      if (k < 0.35) return Color.fromRGBO(255, 255, 255, alpha);
      if (k < 0.72) return Color.fromRGBO(222, 238, 255, alpha);
      return Color.fromRGBO(176, 206, 238, alpha);
    }
    // Incandescent white -> champagne gold -> warm amber-bronze
    if (k < 0.22) return Color.fromRGBO(255, 253, 245, alpha);
    if (k < 0.62) return Color.fromRGBO(255, 224, 158, alpha);
    return Color.fromRGBO(224, 148, 72, alpha);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus;

    for (final r in rockets) {
      if (r.trail.length < 2) continue;
      for (var i = 1; i < r.trail.length; i++) {
        final f = i / r.trail.length;
        strokePaint
          ..strokeWidth = 0.6 + f * 1.1
          ..color = Color.fromRGBO(255, 240, 204, f * 0.72);
        canvas.drawLine(r.trail[i - 1], r.trail[i], strokePaint);
      }
    }

    for (final fl in flashes) {
      final k = (fl.age / fl.life).clamp(0.0, 1.0);
      final rad = fl.maxR * (0.4 + 0.6 * k);
      final a = (1.0 - k) * (1.0 - k) * 0.48;
      canvas.drawCircle(
        Offset(fl.x, fl.y),
        rad,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset(fl.x, fl.y),
            rad,
            [
              (fl.platinum ? const Color(0xFFF0F8FF) : const Color(0xFFFFF4D8)).withValues(alpha: a),
              const Color.fromRGBO(255, 230, 180, 0),
            ],
          ),
      );
    }

    for (final s in sparks) {
      if (s.trail.length < 2) continue;
      final k = (s.age / s.life).clamp(0.0, 1.0);
      final fade = (1.0 - k * k).clamp(0.0, 1.0);
      final w = s.widthStart * (1.0 - k * 0.65);
      for (var i = 1; i < s.trail.length; i++) {
        final tf = i / s.trail.length;
        strokePaint
          ..strokeWidth = math.max(0.25, w * tf)
          ..color = _blackbodyColor(k, s.platinum, fade * tf * 0.92);
        canvas.drawLine(s.trail[i - 1], s.trail[i], strokePaint);
      }
    }

    final dotPaint = Paint()..blendMode = BlendMode.plus;
    for (final g in glitter) {
      final k = (g.age / g.life).clamp(0.0, 1.0);
      final a = math.sin(k * math.pi) * 0.85;
      dotPaint.color = g.platinum
          ? Color.fromRGBO(236, 248, 255, a)
          : Color.fromRGBO(255, 236, 184, a);
      canvas.drawCircle(Offset(g.x, g.y), g.r, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _KamuroPainter oldDelegate) => true;
}
