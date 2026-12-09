// Haute Japanese Kamuro Willow Fireworks for Snow Speaks — powered by the
// 100% pixel-verified SnowEggsEngine ('firework' mode, verbatim port of
// snow-speaks-easter-eggs-v42.html lines 716-1019).
import 'package:flutter/widgets.dart';

import 'snow_eggs.dart';

class LessonFireworks extends StatelessWidget {
  const LessonFireworks({
    super.key,
    required this.seed,
    this.cold = false,
    this.mobileLite = false,
    this.maxFps,
    this.onFinished,
  });

  final int seed;
  final bool cold;
  final bool mobileLite;
  final int? maxFps;
  final VoidCallback? onFinished;
  static const coldColors = [Color(0xFFF4F8FF), Color(0xFFCFEFE7)];

  @override
  Widget build(BuildContext context) {
    final burst = SnowEggsFireworkBurst(
      seed: cold ? (seed ^ 0x5F3759DF) : seed,
      mobileLite: mobileLite,
      maxFps: maxFps,
    );
    final finished = onFinished;
    return finished == null
        ? burst
        : _TrackedFirework(onFinished: finished, child: burst);
  }
}

class _TrackedFirework extends StatefulWidget {
  const _TrackedFirework({required this.onFinished, required this.child});

  final VoidCallback onFinished;
  final Widget child;

  @override
  State<_TrackedFirework> createState() => _TrackedFireworkState();
}

class _TrackedFireworkState extends State<_TrackedFirework> {
  final _sizeKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    // The byte-locked burst collapses to zero size once its engine goes idle.
    // Loosen the parent's constraints so that size change is observable.
    return Align(
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (notification) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_sizeKey.currentContext?.size == Size.zero) widget.onFinished();
          });
          return true;
        },
        child: SizeChangedLayoutNotifier(key: _sizeKey, child: widget.child),
      ),
    );
  }
}
