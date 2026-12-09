import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../application/trial_classroom_effects.dart';

class TrialMagicParticles extends StatefulWidget {
  const TrialMagicParticles({
    super.key,
    required this.kind,
    this.paused = false,
  });

  final TrialMagic kind;
  final bool paused;

  static TrialMagic? preview(Uri uri) =>
      TrialMagic.fromName(uri.queryParameters['magic']);

  static Duration duration(TrialMagic kind) => switch (kind) {
    TrialMagic.wish => const Duration(milliseconds: 2600),
    TrialMagic.cheers => const Duration(milliseconds: 3000),
  };

  @override
  State<TrialMagicParticles> createState() => _TrialMagicParticlesState();
}

class _TrialMagicParticlesState extends State<TrialMagicParticles>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: TrialMagicParticles.duration(widget.kind),
  );
  late final _painter = _MagicPainter(widget.kind, _clock);
  bool _reduced = false;

  void _sync() {
    if (_reduced) {
      _clock.value = 1;
    } else if (widget.paused) {
      _clock.stop();
    } else if (!_clock.isCompleted && !_clock.isAnimating) {
      _clock.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(TrialMagicParticles oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _reduced
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _painter,
              child: const SizedBox.expand(),
            ),
          ),
        );
}

class _MagicPainter extends CustomPainter {
  _MagicPainter(this.kind, this.progress)
    : _bubbles = kind == TrialMagic.cheers ? _makeBubbles() : const [],
      super(repaint: progress);

  final TrialMagic kind;
  final Animation<double> progress;
  final List<({double x, double start, double radius, double phase})> _bubbles;

  static List<({double x, double start, double radius, double phase})>
  _makeBubbles() {
    final rng = math.Random(37);
    return List.generate(
      20,
      (_) => (
        x: .08 + .84 * rng.nextDouble(),
        start: .41 * rng.nextDouble(),
        radius: 1.25 + 2.4 * rng.nextDouble(),
        phase: math.pi * 2 * rng.nextDouble(),
      ),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0 || t >= 1 || size.isEmpty) return;
    switch (kind) {
      case TrialMagic.wish:
        _meteor(canvas, size, t);
      case TrialMagic.cheers:
        _champagne(canvas, size, t);
    }
  }

  void _meteor(Canvas canvas, Size size, double t) {
    final opacity = (t / .14).clamp(0.0, 1.0) * ((1 - t) / .26).clamp(0.0, 1.0);
    final head = Offset(
      size.width * (.90 - .76 * t),
      size.height * (.075 + .24 * t),
    );
    final tail =
        head + Offset(math.min(112, size.width * .17), -size.height * .042);
    final paint = Paint()
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;
    paint.shader = ui.Gradient.linear(head, tail, [
      Colors.white.withValues(alpha: .84 * opacity),
      Colors.transparent,
    ]);
    canvas.drawLine(head, tail, paint);
    paint
      ..shader = null
      ..color = Colors.white.withValues(alpha: .96 * opacity);
    canvas.drawCircle(head, 1.65, paint);
    for (var i = 1; i <= 4; i++) {
      final point =
          Offset.lerp(head, tail, .145 * i)! +
          Offset(0, math.sin(i * 2.1 + t * 5) * (i + 1));
      paint.color = const Color(0xFFEAF4FA)
          .withValues(alpha: (.53 - i * .08) * opacity);
      canvas.drawCircle(point, .95 - i * .13, paint);
    }
  }

  void _champagne(Canvas canvas, Size size, double t) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    for (final bubble in _bubbles) {
      final age = ((t - bubble.start) / (1 - bubble.start)).clamp(0.0, 1.0);
      if (age == 0 || age == 1) continue;
      final fade =
          (age / .12).clamp(0.0, 1.0) * ((1 - age) / .4).clamp(0.0, 1.0);
      final point = Offset(
        bubble.x * size.width + math.sin(age * 7 + bubble.phase) * 8,
        size.height * (1.01 - age * (.42 + .08 * math.cos(bubble.phase))),
      );
      paint.color = const Color(0xFFDDF9F0).withValues(alpha: .68 * fade);
      canvas.drawCircle(point, bubble.radius, paint);
      paint.color = const Color(0xFFF4F8FF).withValues(alpha: .85 * fade);
      canvas.drawCircle(
        point + Offset(-bubble.radius * .32, -bubble.radius * .4),
        .38,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MagicPainter oldDelegate) => false;
}
