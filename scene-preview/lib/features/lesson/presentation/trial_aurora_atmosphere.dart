import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

typedef _AuroraFrame = ({double time, double strength});

class TrialAuroraAtmosphere extends StatefulWidget {
  const TrialAuroraAtmosphere({
    super.key,
    required this.consecutive,
    this.preview = false,
    this.paused = false,
  });

  final int consecutive;
  final bool preview, paused;
  static bool previewFrom(Uri uri) => uri.queryParameters['aurora'] == '1';

  @override
  State<TrialAuroraAtmosphere> createState() => _TrialAuroraAtmosphereState();
}

class _TrialAuroraAtmosphereState extends State<TrialAuroraAtmosphere>
    with SingleTickerProviderStateMixin {
  final _light = ValueNotifier<_AuroraFrame>((time: 0, strength: 0));
  late final _ticker = createTicker(_tick);
  double _from = 0, _target = 0, _transition = 0, _time = 0;
  Duration? _last;

  bool get _hidden => widget.paused || MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(TrialAuroraAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (_hidden) {
      _ticker.stop();
      _last = null;
      _from = _target = _transition = 0;
      _light.value = (time: _time, strength: 0);
      return;
    }
    final target = switch (widget.consecutive) {
      >= 5 => .16,
      4 => .125,
      3 => .09,
      _ => widget.preview ? .125 : 0.0,
    };
    if (_target != target) {
      _from = _light.value.strength;
      _target = target;
      _transition = 0;
    }
    if ((_target > 0 || _from > 0) && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final interval = elapsed - (_last ?? elapsed);
    if (interval < const Duration(milliseconds: 40)) return;
    _last = elapsed;
    final seconds = interval.inMicroseconds / 1e6;
    _time += seconds;
    _transition += seconds;
    final duration = _target == 0 ? 1.2 : .9;
    final progress = (_transition / duration).clamp(0.0, 1.0);
    final strength =
        _from + (_target - _from) * Curves.easeInOutSine.transform(progress);
    _light.value = (time: _time, strength: strength);
    if (progress == 1 && strength == 0) {
      _from = 0;
      _last = null;
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) => _hidden
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _AuroraPainter(_light),
              child: const SizedBox.expand(),
            ),
          ),
        );

  @override
  void dispose() {
    _ticker.dispose();
    _light.dispose();
    super.dispose();
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.light) : super(repaint: light);
  final ValueListenable<_AuroraFrame> light;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final (strength: opacity, time: time) = light.value;
    if (opacity <= 0 || size.isEmpty) return;
    final width = size.width;
    final height = size.height;
    const colors = [Color(0xFF8EE8D6), Color(0xFF7BB8F0), Color(0xFF8EE8D6)];
    const weights = [.42, .35, .23];
    for (var i = 0; i < colors.length; i++) {
      final tint = colors[i];
      final alpha = opacity * weights[i];
      final y = height * (.18 + i * .09);
      final wave = math.sin(time * .37 + i * 1.3);
      final heightBand = height * (.19 - i * .026);
      final path = Path()
        ..moveTo(0, y + wave * height * .04)
        ..cubicTo(
          width * .25,
          y - height * .15,
          width * .54,
          y + (wave + 1) * height * .06,
          width * .85,
          y - height * .035,
        )
        ..lineTo(width * .85, y + heightBand)
        ..cubicTo(
          width * .56,
          y + heightBand * (1.2 + wave * .15),
          width * .25,
          y + heightBand * .42,
          0,
          y + heightBand,
        )
        ..close();
      _paint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          tint.withValues(alpha: 0),
          tint.withValues(alpha: alpha),
          tint.withValues(alpha: alpha * .46),
          tint.withValues(alpha: 0),
        ],
        stops: const [0, .31, .57, .84],
      ).createShader(Offset.zero & size);
      canvas.drawPath(path, _paint);
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) => oldDelegate.light != light;
}
