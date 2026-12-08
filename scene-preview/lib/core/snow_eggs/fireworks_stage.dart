// Haute Japanese Kamuro Willow Fireworks for Snow Speaks — powered by the
// 100% pixel-verified SnowEggsEngine ('firework' mode, verbatim port of
// snow-speaks-easter-eggs-v42.html lines 716-1019).
import 'package:flutter/widgets.dart';

import 'snow_eggs.dart';

class LessonFireworks extends StatelessWidget {
  const LessonFireworks({super.key, required this.seed, this.cold = false});

  final int seed;
  final bool cold;
  static const coldColors = [Color(0xFFF4F8FF), Color(0xFFCFEFE7)];

  @override
  Widget build(BuildContext context) => SnowEggsFireworkBurst(
        seed: cold ? (seed ^ 0x5F3759DF) : seed,
      );
}
