import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const _mint = Color(0xFFBDE5DD);

class TrialMicLight extends StatelessWidget {
  const TrialMicLight({super.key, required this.level});
  final ValueListenable<double> level;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      identifier: 'trial-mic-light',
      label: '等待开口',
      child: SizedBox(
        height: 5,
        child: RepaintBoundary(
          child: reduced
              ? _line(.20)
              : ValueListenableBuilder<double>(
                  valueListenable: level,
                  builder: (context, volume, _) =>
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: volume.clamp(0.0, 1.0)),
                        duration: const Duration(milliseconds: 120),
                        curve: Curves.easeOut,
                        builder: (context, value, _) => _line(value),
                      ),
                ),
        ),
      ),
    );
  }

  Widget _line(double level) => Align(
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: .44 + level * .48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              _mint.withValues(alpha: .23 + level * .40),
              _mint.withValues(alpha: .015),
            ],
          ),
          borderRadius: BorderRadius.circular(2),
        ),
        child: const SizedBox(height: 2),
      ),
    ),
  );
}

class TrialAtmosphere extends StatefulWidget {
  const TrialAtmosphere({super.key, required this.pulses});
  final ValueListenable<int> pulses;

  @override
  State<TrialAtmosphere> createState() => _TrialAtmosphereState();
}

class _TrialAtmosphereState extends State<TrialAtmosphere>
    with SingleTickerProviderStateMixin {
  static const duration = Duration(milliseconds: 800);
  late final _fade = AnimationController(vsync: this, duration: duration);
  Timer? _hide;
  bool _reduced = false, _visible = false;

  @override
  void initState() {
    super.initState();
    widget.pulses.addListener(_pulse);
  }

  @override
  void didUpdateWidget(TrialAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulses == widget.pulses) return;
    oldWidget.pulses.removeListener(_pulse);
    widget.pulses.addListener(_pulse);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _fade.stop();
  }

  void _pulse() {
    _hide?.cancel();
    setState(() => _visible = true);
    if (!_reduced) _fade.forward(from: 0);
    _hide = Timer(duration, () => setState(() => _visible = false));
  }

  Widget _light(double alpha) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(.35, .13),
        radius: .8,
        colors: [
          const Color(0xFFC9EAD9).withValues(alpha: alpha),
          Colors.transparent,
        ],
      ),
    ),
    child: const SizedBox.expand(),
  );

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: !_visible
          ? const SizedBox.expand()
          : _reduced
          ? _light(.045)
          : AnimatedBuilder(
              animation: _fade,
              builder: (context, _) {
                final t = _fade.value;
                final light = t < .18
                    ? Curves.easeOut.transform(t / .18)
                    : 1 - Curves.easeOut.transform((t - .18) / .82);
                return _light(.11 * light);
              },
            ),
    ),
  );

  @override
  void dispose() {
    widget.pulses.removeListener(_pulse);
    _hide?.cancel();
    _fade.dispose();
    super.dispose();
  }
}
