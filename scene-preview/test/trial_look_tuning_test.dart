import 'package:flutter_scene/scene.dart';
// Guard physical variant setters from triggering async GPU shader-bundle loads in VM tests.
// ignore: implementation_imports
import 'package:flutter_scene/src/material/physical_material_variant.dart'
    show
        debugPhysicalMaterialResourcesReadyOverride,
        resetPhysicalMaterialResourcesForTesting;
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/trial_look_tuning.dart';
import 'package:vector_math/vector_math.dart' as vm;

void main() {
  setUp(() {
    debugPhysicalMaterialResourcesReadyOverride = true;
  });

  tearDown(resetPhysicalMaterialResourcesForTesting);

  test('V45 disables unshadowed back rim light by default and allows lookOn=rim opt-in', () {
    final defaultTuning = TrialLookTuning(preview: Uri.parse('https://www.pillrill.com/scene/step-trial/'));
    expect(defaultTuning.rim, isFalse);
    expect(defaultTuning.studio, isTrue);
    expect(defaultTuning.ao, isTrue);
    expect(defaultTuning.shadows, isTrue);
    expect(defaultTuning.pose, isTrue);

    final optInRim = TrialLookTuning(
      preview: Uri.parse('https://www.pillrill.com/scene/step-trial/?lookOn=rim'),
    );
    expect(optInRim.rim, isTrue);

    final forcedOff = TrialLookTuning(
      preview: Uri.parse('https://www.pillrill.com/scene/step-trial/?lookOn=rim&lookOff=rim'),
    );
    expect(forcedOff.rim, isFalse);
  });

  test('V45 makes tongue and gums 100% matte non-specular and softens teeth', () {
    final tuning = TrialLookTuning(preview: Uri.parse('https://example.com/'));

    final tongue = PhysicallyBasedMaterial()
      ..name = 'Runtime_storm-tongue'
      ..roughnessFactor = .6
      ..specular = 1.0;
    tuning.tuneMaterial('Storm_tongue', tongue);
    expect(tongue.roughnessFactor, 1.0);
    expect(tongue.specular, 0.0);
    expect(tongue.metallicFactor, 0.0);
    expect(tongue.diffuseTransmission, 0.0);

    final gums = PhysicallyBasedMaterial()
      ..name = 'Runtime_storm-gums'
      ..roughnessFactor = .6
      ..specular = 1.0;
    tuning.tuneMaterial('Storm_gums_bottom', gums);
    expect(gums.roughnessFactor, 1.0);
    expect(gums.specular, 0.0);

    final teeth = PhysicallyBasedMaterial()
      ..name = 'Runtime_storm-teeth'
      ..roughnessFactor = .6
      ..specular = 1.0;
    tuning.tuneMaterial('Storm_teeth_top', teeth);
    expect(teeth.roughnessFactor, closeTo(.82, 1e-6));
    expect(teeth.specular, closeTo(.16, 1e-6));
  });

  test('V45 keeps 100% front skin diffuse albedo and scales textured skin roughness above 1.0', () {
    final tuning = TrialLookTuning(preview: Uri.parse('https://example.com/'));

    final head = PhysicallyBasedMaterial()
      ..name = 'Runtime_storm_head'
      ..roughnessFactor = 1.0
      ..specular = 1.0;
    tuning.tuneMaterial('Storm_head', head);
    expect(head.diffuseTransmission, 0.0);
    expect(head.roughnessFactor, closeTo(1.38, 1e-6));
    expect(head.specular, closeTo(.24, 1e-6));

    final hair = PhysicallyBasedMaterial()
      ..name = 'Runtime_storm_hair_clumps'
      ..roughnessFactor = 1.0
      ..anisotropy = .5
      ..sheenColor = vm.Vector4(1.0, .716, .349, 1.0)
      ..sheenRoughness = .5;
    tuning.tuneMaterial('Storm_hair_clumps', hair);
    expect(hair.roughnessFactor, closeTo(1.12, 1e-6));
    expect(hair.specular, closeTo(.32, 1e-6));
    expect(hair.anisotropy, closeTo(.24, 1e-6));
    expect(hair.sheenColor.x, closeTo(1.0, 1e-6));
    expect(hair.sheenColor.y, closeTo(.716, 1e-6));
    expect(hair.sheenRoughness, closeTo(.56, 1e-6));

    final eyebrows = PhysicallyBasedMaterial()
      ..name = 'Runtime_storm-eyebrows'
      ..roughnessFactor = .6;
    tuning.tuneMaterial('Storm_eyebrows', eyebrows);
    expect(eyebrows.roughnessFactor, closeTo(.88, 1e-6));
    expect(eyebrows.specular, closeTo(.20, 1e-6));
  });
}
