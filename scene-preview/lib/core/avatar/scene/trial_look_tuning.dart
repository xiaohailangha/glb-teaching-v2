import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

class TrialLookTuning {
  TrialLookTuning({Uri? preview})
    : _disabled =
          (preview ?? Uri.base).queryParameters['lookOff']
              ?.split(',')
              .toSet() ??
          const {};

  final Set<String> _disabled;

  bool get shadows => !_disabled.contains('shadows');
  bool get ao => !_disabled.contains('ao');
  bool get rim => !_disabled.contains('rim');
  bool get pose => !_disabled.contains('pose');
  bool get studio => !_disabled.contains('studio');

  void tuneMaterial(String nodeName, PhysicallyBasedMaterial material) {
    final name = nodeName.toLowerCase();
    if (name.contains('hair')) {
      if (_disabled.contains('hair')) return;
      final sheen = material.sheenColor;
      material
        ..specularAntiAliasingVariance = .28
        ..specularAntiAliasingThreshold = .32
        ..roughnessFactor = math.max(.45, material.roughnessFactor)
        ..anisotropy *= .75
        ..sheenColor = vm.Vector4(
          sheen.x * .85,
          sheen.y * .85,
          sheen.z * .85,
          sheen.w,
        );
    } else if (RegExp(r'(^|[._ -])(head|body)($|[._ -])').hasMatch(name) &&
        !name.contains('eye') &&
        !name.contains('teeth')) {
      if (_disabled.contains('skin')) return;
      material
        ..roughnessFactor = math.max(.62, material.roughnessFactor)
        ..specular = math.min(.55, material.specular)
        ..diffuseTransmission = .18
        ..diffuseTransmissionColor = vm.Vector4(1, .45, .32, 1)
        ..thickness = .25
        ..specularAntiAliasingVariance = .2;
    } else if (!_disabled.contains('clothes') && !name.contains('eye')) {
      material.specularAntiAliasingVariance = .2;
    }
  }
}
