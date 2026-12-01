import 'package:flutter/foundation.dart';

bool get isMobileBrowser =>
    kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

class RenderBudget {
  const RenderBudget({
    required this.fps,
    required this.scale,
    required this.minScale,
    required this.shadows,
  });
  final double fps, scale, minScale;
  final bool shadows;

  factory RenderBudget.resolve(
    String quality, {
    required bool mobileBrowser,
    bool idle = false,
  }) {
    if (mobileBrowser) {
      // Match the formal preset. Trial interaction never reduces animation
      // cadence merely because the learner is listening, thinking or paused.
      final fps = quality == 'low' ? 30.0 : 60.0;
      return switch (quality) {
        'low' => RenderBudget(
          fps: fps,
          scale: .7,
          minScale: .65,
          shadows: false,
        ),
        'high' => RenderBudget(
          fps: fps,
          scale: 1,
          minScale: .65,
          shadows: true,
        ),
        _ => RenderBudget(fps: fps, scale: .85, minScale: .65, shadows: false),
      };
    }
    return RenderBudget(
      fps: {'high': 120.0, 'medium': 60.0, 'low': 30.0}[quality] ?? 60,
      scale: 1,
      minScale: .75,
      shadows: quality != 'low',
    );
  }
}
