import 'package:flutter/foundation.dart';
import 'package:flutter_scene/scene.dart';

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
    this.antiAliasing = AntiAliasingMode.fxaa,
    this.shadowMapResolution = 512,
    this.ambientOcclusion = false,
    this.ambientOcclusionHalfResolution = true,
  });

  final double fps, scale, minScale;
  final bool shadows, ambientOcclusion, ambientOcclusionHalfResolution;
  final AntiAliasingMode antiAliasing;
  final int shadowMapResolution;

  factory RenderBudget.resolve(
    String quality, {
    required bool mobileBrowser,
    bool idle = false,
    bool centeredTrial = false,
    AntiAliasingMode desktopAntiAliasing = AntiAliasingMode.msaa,
    bool trialAmbientOcclusion = false,
  }) {
    final low = quality == 'low', high = quality == 'high';
    if (centeredTrial) {
      return RenderBudget(
        fps: low
            ? 30
            : high && !mobileBrowser
            ? 120
            : 60,
        scale: low && mobileBrowser ? .85 : 1,
        minScale: low
            ? .75
            : mobileBrowser || high
            ? .85
            : .80,
        shadows: !low,
        antiAliasing: low
            ? AntiAliasingMode.smaa
            : !mobileBrowser
            ? desktopAntiAliasing
            : AntiAliasingMode.msaa,
        shadowMapResolution: low
            ? 0
            : mobileBrowser
            ? 1024
            : 2048,
        ambientOcclusion: trialAmbientOcclusion && !low,
        ambientOcclusionHalfResolution: mobileBrowser || !high,
      );
    }
    if (mobileBrowser) {
      // Keep the published formal presets.
      return RenderBudget(
        fps: low ? 30 : 60,
        scale: low
            ? .70
            : high
            ? 1
            : .85,
        minScale: .65,
        shadows: high,
        antiAliasing: high ? AntiAliasingMode.fxaa : AntiAliasingMode.none,
      );
    }
    return RenderBudget(
      fps: high
          ? 120
          : low
          ? 30
          : 60,
      scale: 1,
      minScale: .75,
      shadows: !low,
      antiAliasing: low ? AntiAliasingMode.none : AntiAliasingMode.fxaa,
    );
  }

  /// After resolution reaches its preset floor, remove cost in this order.
  RenderBudget? nextTrialBudget() {
    var nextScale = scale, nextAo = ambientOcclusion;
    var nextShadowMap = shadowMapResolution, nextAa = antiAliasing;
    if (scale > minScale + .001) {
      nextScale = (scale - .075).clamp(minScale, scale);
    } else if (ambientOcclusion) {
      nextAo = false;
    } else if (shadowMapResolution > 1024) {
      nextShadowMap = 1024;
    } else if (antiAliasing == AntiAliasingMode.msaa ||
        antiAliasing == AntiAliasingMode.taa) {
      nextAa = AntiAliasingMode.smaa;
    } else if (antiAliasing == AntiAliasingMode.smaa) {
      nextAa = AntiAliasingMode.fxaa;
    } else {
      return null;
    }
    return RenderBudget(
      fps: fps,
      scale: nextScale,
      minScale: minScale,
      shadows: shadows,
      antiAliasing: nextAa,
      shadowMapResolution: nextShadowMap,
      ambientOcclusion: nextAo,
      ambientOcclusionHalfResolution: ambientOcclusionHalfResolution,
    );
  }
}

/// Explicitly prefers SMAA over the engine's implicit MSAA→FXAA fallback.
AntiAliasingMode trialAntiAliasingFallback(
  AntiAliasingMode requested,
  AntiAliasingMode effective, {
  required bool smaaSupported,
}) {
  if (requested == AntiAliasingMode.msaa &&
          effective != AntiAliasingMode.msaa ||
      requested == AntiAliasingMode.smaa && !smaaSupported) {
    return smaaSupported ? AntiAliasingMode.smaa : AntiAliasingMode.fxaa;
  }
  return requested;
}
