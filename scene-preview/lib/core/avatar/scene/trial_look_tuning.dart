import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

class TrialLookTuning {
  TrialLookTuning({Uri? preview})
    : _disabled =
          (preview ?? Uri.base).queryParameters['lookOff']
              ?.split(',')
              .where((s) => s.isNotEmpty)
              .toSet() ??
          const {},
      _enabled =
          (preview ?? Uri.base).queryParameters['lookOn']
              ?.split(',')
              .where((s) => s.isNotEmpty)
              .toSet() ??
          const {};

  final Set<String> _disabled;
  final Set<String> _enabled;

  bool get shadows => !_disabled.contains('shadows');
  bool get ao => !_disabled.contains('ao');

  /// Back rim spotlight is OFF by default in V45: an unshadowed back SpotLight
  /// drives grazing Schlick Fresnel to 1.0 (white sticker outline) and shines
  /// straight through the back of Leo's skull onto Storm_tongue. Opt-in only
  /// via `?lookOn=rim` for diagnostic A/B comparison.
  bool get rim => _enabled.contains('rim') && !_disabled.contains('rim');

  bool get pose => !_disabled.contains('pose');
  bool get studio => !_disabled.contains('studio');

  void tuneMaterial(String nodeName, PhysicallyBasedMaterial material) {
    final key = '$nodeName ${material.name}'.toLowerCase();

    // 1. Inner oral cavity: tongue & gums must be 100% matte clay with zero
    // direct or IBL specular reflection inside the unoccluded mouth.
    if (key.contains('tongue') || key.contains('gums')) {
      if (_disabled.contains('mouth')) return;
      material
        ..metallicFactor = 0
        ..roughnessFactor = 1.0
        ..specular = 0.0
        ..diffuseTransmission = 0.0
        ..specularAntiAliasingVariance = .35
        ..specularAntiAliasingThreshold = .45;
      return;
    }

    // 2. Teeth: soft matte ivory clay without harsh mirror glare.
    if (key.contains('teeth')) {
      if (_disabled.contains('mouth')) return;
      material
        ..metallicFactor = 0
        ..roughnessFactor = .82
        ..specular = .16
        ..diffuseTransmission = 0.0
        ..specularAntiAliasingVariance = .25
        ..specularAntiAliasingThreshold = .35;
      return;
    }

    // 3. Eyebrows: untextured matte hair clay (do not skip via 'eye' filter).
    if (key.contains('eyebrow')) {
      if (_disabled.contains('hair')) return;
      material
        ..metallicFactor = 0
        ..roughnessFactor = .88
        ..specular = .20
        ..specularAntiAliasingVariance = .28
        ..specularAntiAliasingThreshold = .36;
      return;
    }

    // 4. Sculpted hair base & hair clumps: preserve 100% of Blender Studio's
    // warm golden sheenColorFactor [1, 0.716, 0.349] while softening roughness
    // (0.851 * 1.12 = 0.953) and taming anisotropic/specular edge shimmer.
    if (key.contains('hair')) {
      if (_disabled.contains('hair')) return;
      material
        ..roughnessFactor = 1.12
        ..specular = .32
        ..anisotropy *= .48
        ..sheenRoughness = .56
        ..specularAntiAliasingVariance = .34
        ..specularAntiAliasingThreshold = .42;
      return;
    }

    // 5. Skin (Storm_head / Storm_body):
    // - Do NOT set diffuseTransmission > 0: material_lighting.glsl multiplies
    //   front diffuse by (1 - diffuse_transmission), which darkened front skin
    //   by -18% into muddy brown while adding zero front key transmission.
    // - Multiply textured roughness (0.35..0.68) by 1.38 and lower specular to
    //   0.24 so the nose bridge/tip has soft pottery warmth instead of a white
    //   plastic stripe.
    if (RegExp(r'(^|[._ -])(head|body)($|[._ -])').hasMatch(key) &&
        !key.contains('eye') &&
        !key.contains('watch')) {
      if (_disabled.contains('skin')) return;
      material
        ..metallicFactor = 0
        ..roughnessFactor = 1.38
        ..specular = .24
        ..diffuseTransmission = 0.0
        ..diffuseTransmissionColor = vm.Vector4.all(1)
        ..thickness = 0.0
        ..specularAntiAliasingVariance = .32
        ..specularAntiAliasingThreshold = .40;
      return;
    }

    // 6. Clothing & accessories (vest, trousers, watch strap, sandals):
    // dampen grazing Fresnel edge sheen so shoulders/arms have no white rim.
    if (!_disabled.contains('clothes') && !key.contains('eye')) {
      if (!key.contains('metal')) {
        material
          ..roughnessFactor = material.roughnessFactor < .75
              ? .78
              : material.roughnessFactor * 1.10
          ..specular = .30;
      }
      material
        ..specularAntiAliasingVariance = .25
        ..specularAntiAliasingThreshold = .34;
    }
  }
}
