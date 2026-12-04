import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../application/trial_classroom_effects.dart';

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
  late final _motion = AnimationController(
    vsync: this,
    duration: widget.cold
        ? TrialClassroomEffects.coldDuration
        : const Duration(milliseconds: 2450),
  )..forward();
  late final _shells = widget.cold
      ? _Shell.coldChoreography(widget.seed)
      : _Shell.choreography(widget.seed);

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _FireworkPainter(_shells, _motion),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _Spark {
  const _Spark(this.direction, this.speed, this.twinkle);
  final Offset direction;
  final double speed, twinkle;
}

class _Shell {
  const _Shell(this.center, this.ignition, this.radius, this.tint, this.sparks);
  final Offset center;
  final double ignition, radius;
  final Color tint;
  final List<_Spark> sparks;

  static List<_Shell> choreography(int seed) {
    final random = math.Random(seed);
    return [
      _bloom(
        random,
        const Offset(.21, .31),
        .16,
        .35,
        const Color(0xffffc276),
        66,
      ),
      _bloom(
        random,
        const Offset(.72, .22),
        .25,
        .29,
        const Color(0xff9fffe1),
        58,
      ),
      _bloom(
        random,
        const Offset(.43, .38),
        .37,
        .26,
        const Color(0xffc7bbff),
        52,
      ),
      _bloom(
        random,
        const Offset(.91, .48),
        .47,
        .22,
        const Color(0xffffa7bf),
        44,
      ),
      _bloom(
        random,
        const Offset(.08, .56),
        .48,
        .20,
        const Color(0xffffdd93),
        38,
      ),
    ];
  }

  static List<_Shell> coldChoreography(int seed) {
    final random = math.Random(seed);
    const colors = LessonFireworks.coldColors;
    return [
      _bloom(random, const Offset(.17, .31), .16, .18, colors[0], 36),
      _bloom(random, const Offset(.38, .24), .29, .22, colors[1], 32),
      _bloom(random, const Offset(.29, .46), .52, .16, colors[0], 26),
    ];
  }

  static _Shell _bloom(
    math.Random random,
    Offset center,
    double ignition,
    double radius,
    Color tint,
    int petals,
  ) {
    final phase = random.nextDouble() * math.pi * 2;
    final sparks = <_Spark>[];
    for (var ring = 0; ring < 2; ring++) {
      final count = ring == 0 ? petals : (petals * .42).round();
      for (var index = 0; index < count; index++) {
        final angle =
            phase + (index + .48 * random.nextDouble()) * 2 * math.pi / count;
        final speed = ring == 0
            ? .72 + .28 * random.nextDouble()
            : .34 + .30 * random.nextDouble();
        sparks.add(
          _Spark(
            Offset(math.cos(angle), math.sin(angle) * .90),
            speed,
            random.nextDouble() * 2 * math.pi,
          ),
        );
      }
    }
    return _Shell(
      center +
          Offset(
            (random.nextDouble() - .5) * .035,
            (random.nextDouble() - .5) * .035,
          ),
      ignition,
      radius,
      tint,
      sparks,
    );
  }
}

class _FireworkPainter extends CustomPainter {
  _FireworkPainter(this.shells, this.motion) : super(repaint: motion);
  final List<_Shell> shells;
  final Animation<double> motion;
  final _ink = Paint()..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final time = motion.value;
    if (time >= 1 || size.isEmpty) return;
    final scale = (size.shortestSide / 470).clamp(.7, 1.55).toDouble();
    for (final (index, shell) in shells.indexed) {
      final center = Offset(
        shell.center.dx * size.width,
        shell.center.dy * size.height,
      );
      if (time < shell.ignition) {
        final launch = ((time - shell.ignition + .14) / .14).clamp(0.0, 1.0);
        if (launch > 0)
          _comet(canvas, center, size, shell, launch, index, scale);
        continue;
      }
      final age = (time - shell.ignition) / (index < 2 ? .53 : .46);
      if (age >= 1) continue;
      _bloom(canvas, size, shell, center, age, scale);
    }
  }

  void _comet(
    Canvas canvas,
    Offset center,
    Size size,
    _Shell shell,
    double launch,
    int index,
    double scale,
  ) {
    final origin = Offset(
      center.dx + (index.isEven ? -1 : 1) * size.width * .045,
      size.height * .93,
    );
    Offset position(double t) =>
        Offset.lerp(origin, center, Curves.easeOutCubic.transform(t))!;
    final head = position(launch);
    final trail = position(math.max(0, launch - .25));
    final alpha = math.sin(math.pi * launch * .9).clamp(0.0, 1.0);
    canvas.drawLine(
      trail,
      head,
      _ink
        ..strokeWidth = 4 * scale
        ..color = shell.tint.withValues(alpha: .17 * alpha),
    );
    canvas.drawLine(
      trail,
      head,
      _ink
        ..strokeWidth = 1.1 * scale
        ..color = shell.tint.withValues(alpha: .68 * alpha),
    );
    canvas.drawCircle(
      head,
      2.2 * scale,
      _ink..color = const Color(0xfffff7e2).withValues(alpha: alpha),
    );
  }

  void _bloom(
    Canvas canvas,
    Size size,
    _Shell shell,
    Offset center,
    double age,
    double scale,
  ) {
    final radius = shell.radius * size.shortestSide;
    final fade = (1 - age) * (1 - age * .62);
    final bright = Curves.easeOut.transform((age * 15).clamp(0.0, 1.0));
    final visible = fade * bright;
    if (age < .36) {
      final glowRadius = radius * (.20 + age);
      final opacity = .20 * (1 - age / .36);
      canvas.drawCircle(
        center,
        glowRadius,
        Paint()
          ..shader = ui.Gradient.radial(center, glowRadius, [
            shell.tint.withValues(alpha: opacity),
            shell.tint.withValues(alpha: 0),
          ]),
      );
    }

    final nearTails = <Offset>[], farTails = <Offset>[];
    final stars = <Offset>[], readingStars = <Offset>[], glints = <Offset>[];
    for (final spark in shell.sparks) {
      final head = _particle(spark, center, radius, age);
      final middle = _particle(spark, center, radius, math.max(0, age - .07));
      final tail = _particle(spark, center, radius, math.max(0, age - .16));
      final behindBoard =
          head.dx > size.width * .43 &&
          head.dy > size.height * .29 &&
          head.dy < size.height * .72;
      if (behindBoard) {
        readingStars.add(head);
      } else {
        nearTails.addAll([middle, head]);
        farTails.addAll([tail, middle]);
        stars.add(head);
        if (age < .23 || math.sin(spark.twinkle + age * 27) > .86) {
          glints.add(head);
        }
      }
    }
    _points(
      canvas,
      ui.PointMode.lines,
      farTails,
      shell.tint,
      .21 * visible,
      1.1 * scale,
    );
    _points(
      canvas,
      ui.PointMode.lines,
      nearTails,
      shell.tint,
      .66 * visible,
      1.6 * scale,
    );
    _points(
      canvas,
      ui.PointMode.points,
      stars,
      shell.tint,
      .20 * visible,
      5.5 * scale,
    );
    _points(
      canvas,
      ui.PointMode.points,
      stars,
      shell.tint,
      .91 * visible,
      2.8 * scale,
    );
    _points(
      canvas,
      ui.PointMode.points,
      readingStars,
      shell.tint,
      .42 * visible,
      1.8 * scale,
    );
    _points(
      canvas,
      ui.PointMode.points,
      glints,
      const Color(0xfffffaed),
      visible,
      1.65 * scale,
    );

    // Small four-point flashes lift the brightest embers after the first bloom.
    if (age > .12 && age < .68) {
      final flares = <Offset>[];
      for (var i = 0; i < glints.length; i += 8) {
        final p = glints[i];
        final arm = 3.2 * scale;
        flares.addAll([
          p - Offset(arm, 0),
          p + Offset(arm, 0),
          p - Offset(0, arm),
          p + Offset(0, arm),
        ]);
      }
      _points(
        canvas,
        ui.PointMode.lines,
        flares,
        const Color(0xfffffaed),
        .70 * visible,
        .8 * scale,
      );
    }
  }

  Offset _particle(_Spark spark, Offset center, double radius, double age) {
    final spread = 1 - math.exp(-3.7 * age);
    return center +
        spark.direction * (radius * spark.speed * spread) +
        Offset(0, radius * .48 * age * age);
  }

  void _points(
    Canvas canvas,
    ui.PointMode kind,
    List<Offset> points,
    Color color,
    double alpha,
    double width,
  ) {
    if (points.isEmpty) return;
    canvas.drawPoints(
      kind,
      points,
      _ink
        ..color = color.withValues(alpha: alpha.clamp(0.0, 1.0))
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_FireworkPainter oldDelegate) =>
      shells != oldDelegate.shells || motion != oldDelegate.motion;
}
