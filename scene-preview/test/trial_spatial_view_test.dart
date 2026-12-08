import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart' show Node;
import 'package:snow_speaks/core/avatar/scene/intent_motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/core/avatar/scene/trial_orientation_sensor.dart';
import 'package:snow_speaks/core/avatar/scene/scene_runtime.dart';
import 'package:snow_speaks/core/avatar/scene/secondary_motion.dart';
import 'package:snow_speaks/core/avatar/trial_studio_light.dart';
import 'package:snow_speaks/core/avatar/scene/trial_spatial_view.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';
import 'package:snow_speaks/features/settings/application/app_settings.dart';

class _Sensor implements TrialOrientationSensor {
  @override
  final bool supported = true;
  void Function(TrialGravitySample)? receiver;
  int starts = 0, stops = 0, permissionRequests = 0;
  bool allowed = true;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed;
  }

  @override
  void Function() listen(void Function(TrialGravitySample) onSample) {
    starts++;
    receiver = onSample;
    return () {
      stops++;
      receiver = null;
    };
  }

  void send(TrialGravitySample sample) => receiver?.call(sample);
}

TrialGravitySample inclination(int angle, double degrees) {
  final radians = degrees * math.pi / 180;
  final lateral = 9.81 * math.sin(radians);
  return (
    x: angle == 0
        ? lateral
        : angle == 180
        ? -lateral
        : 0.0,
    y: angle == 90
        ? lateral
        : angle == 270
        ? -lateral
        : 0.0,
    z: 9.81 * math.cos(radians),
    angle: angle,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('gravity projects onto the physical right axis in all four screen orientations', () {
    const sample = (x: 3.0, y: 4.0, z: 8.44, angle: 0);
    for (final (angle, expected) in [
      (0, 3.0),
      (90, 4.0),
      (180, -3.0),
      (270, -4.0),
    ]) {
      expect(
        screenLateralGravity((
          x: sample.x,
          y: sample.y,
          z: sample.z,
          angle: angle,
        )),
        expected,
      );
    }
    expect(trialScreenAngle(screen: 270, legacy: 90, apple: true), 90);
    expect(trialScreenAngle(screen: 90, legacy: 270), 90);
    expect(trialScreenAngle(legacy: -90), 270);

    for (final angle in [0, 90, 180, 270]) {
      for (final side in [-1, 1]) {
        final filter = TrialTiltFilter();
        for (var i = 0; i < 100; i++) {
          filter.sample(inclination(angle, 22.0 * side));
          filter.advance(1 / 60);
        }
        expect(filter.value.x * side, greaterThan(.9));
        expect(filter.value.y, 0);
        final leo = trialSpatialMotion(filter.value.x);
        expect(leo.headYaw * side, lessThan(0));
        expect(leo.gaze * side, lessThan(0));
      }
    }
  });

  test('gravity projection has no discontinuity across the upright plane', () {
    for (final angle in [90, 270]) {
      final filter = TrialTiltFilter();
      final y = angle == 90 ? 2.5 : -2.5;
      final perpendicular = math.sqrt(9.81 * 9.81 - y * y);
      void sample(int degree) {
        final radians = degree * math.pi / 180;
        filter.sample((
          x: perpendicular * math.sin(radians),
          y: y,
          z: perpendicular * math.cos(radians),
          angle: angle,
        ));
      }

      sample(65);
      for (var i = 0; i < 100; i++) {
        filter.advance(1 / 60);
      }
      final before = filter.value.x;
      expect(before, greaterThan(.6));
      for (var degree = 65; degree <= 115; degree++) {
        sample(degree);
        expect(filter.advance(1 / 60).x, closeTo(before, 1e-9));
      }
    }
  });

  test('the two-degree dead zone rejects shake and steady roll retains its magnitude', () {
    final filter = TrialTiltFilter();
    for (var i = 0; i < 50; i++) {
      final sample = inclination(90, i.isEven ? 2 : -2);
      expect(filter.sample(sample), isFalse);
      expect(filter.advance(1 / 60), neutralTrialTilt);
    }
    var jitter = 0.0;
    for (var i = 0; i < 50; i++) {
      filter.sample(inclination(90, i.isEven ? 8 : -8));
      jitter = math.max(jitter, filter.advance(1 / 60).x.abs());
    }
    expect(jitter, lessThan(.06));
    filter.sample(inclination(90, 12));
    for (var i = 0; i < 90; i++) {
      filter.advance(1 / 60);
    }
    expect(filter.value.x, closeTo(.5, 1e-4));
    expect(filter.value.y, 0);
  });

  test(
    'a tilt held for 20 seconds returns to the horizon without reversing',
    () {
      for (final angle in [90, 270]) {
        for (final sign in [-1, 1]) {
          final filter = TrialTiltFilter()
            ..sample(inclination(angle, 27.0 * sign));
          for (var i = 0; i < 1200; i++) {
            final x = filter.advance(1 / 60).x * sign;
            expect(x, inInclusiveRange(0, 1));
            if (i > 90) expect(x, 1);
          }
          filter.sample(inclination(angle, 0));
          var previous = 1.0;
          for (var i = 0; i < 120; i++) {
            final x = filter.advance(1 / 60).x * sign;
            expect(x, inInclusiveRange(0, previous));
            previous = x;
          }
          expect(filter.value, neutralTrialTilt);
          expect(filter.settled, isTrue);
          filter.sample(inclination(angle, 18.0 * sign));
          for (var i = 0; i < 60; i++) {
            filter.advance(1 / 60);
          }
          filter.sample(inclination(angle, -18.0 * sign));
          expect(filter.advance(1 / 60).x * sign, lessThan(0));
        }
      }
    },
  );

  test(
    'both camera framings and Leo spatial accents stay horizontal and clamped',
    () {
      for (final distance in [2.0, 4.5]) {
        final center = trialOrbit(distance, 1.2, (x: 0.0, y: 9.0));
        expect(center.x, 0);
        final origin = math.atan2(center.x, -center.z);
        for (final side in [-1.0, 1.0]) {
          final point = trialOrbit(distance, 1.2, (x: 3 * side, y: -9.0));
          final yaw = math.atan2(point.x, -point.z) - origin;
          expect(yaw * 180 / math.pi, closeTo(-10 * side, 1e-5));
          expect(point.y, center.y);
          final facing = rotateAttachedVector(
            authoredRotation(0, trialSpatialMotion(side).bodyYaw, 0),
            vm.Vector3(0, 0, -1),
          );
          expect(facing.x.sign, point.x.sign);
          expect(trialSpatialMotion(side * 3), (
            headYaw: -side * .24,
            bodyYaw: -side * .14,
            gaze: -side * .38,
          ));
        }
      }
    },
  );

  test('full-screen lens preserves the exact teaching pixels and admits geometry beyond the old right edge', () {
    final controller = LessonController();
    final runtime = SceneRuntime(controller, presentStage: (_) async {})
      ..centeredTeaching = true;
    addTearDown(() {
      runtime.dispose();
      controller.dispose();
    });

    for (final (surface, safe) in [
      (const Size(844, 310), const EdgeInsets.fromLTRB(44, 0, 44, 8)),
      (const Size(832, 322), const EdgeInsets.fromLTRB(0, 7, 0, 0)),
    ]) {
      final lane = LessonLayout(surface, safe: safe).avatarViewport;
      final screen = Offset.zero & surface;
      runtime.aspect = lane.width / lane.height;
      final full = TrialCameraViewport(lane, surface);

      final ndcX = -1 + 2 * lane.center.dx / surface.width;
      expect(full.centerX, closeTo(ndcX, 1e-12));
      for (final welcome in [0.0, .5, 1.0]) {
        runtime.welcomeMix = welcome;
        for (final focus in [0.0, .45, 1.0]) {
          runtime.trialCameraFocus.scrub(focus, runtime.now);
          runtime.trialViewport = null;
          final old = runtime.camera();
          runtime.trialViewport = full;
          final updated = runtime.camera();
          expect(old.position, updated.position);
          for (final point in [
            vm.Vector4(0, 0, 1, 1),
            vm.Vector4(-.13, .09, .7, 1),
            vm.Vector4(.21, -.19, 1.8, 1),
          ]) {
            Offset pixel(vm.Matrix4 projection, Rect area) {
              final p = projection.transform(point.clone());
              return Offset(
                area.left + (p.x / p.w + 1) * area.width / 2,
                area.top + (1 - p.y / p.w) * area.height / 2,
              );
            }

            final before = pixel(
              old.projection.getProjectionMatrix(runtime.aspect),
              lane,
            );
            final after = pixel(
              updated.projection.getProjectionMatrix(surface.aspectRatio),
              screen,
            );
            expect((before - after).distance, lessThan(1e-4));
          }
        }
      }

      runtime.welcomeMix = 0;
      runtime.trialCameraFocus.scrub(1, runtime.now);
      final oldAspect = runtime.aspect;
      final hand = vm.Vector4(
        1.15 * math.tan(math.pi / 12) * oldAspect,
        0,
        1,
        1,
      );
      runtime.trialViewport = null;
      final oldClip = runtime
          .camera()
          .projection
          .getProjectionMatrix(oldAspect)
          .transform(hand.clone());
      expect(oldClip.x, greaterThan(oldClip.w));
      runtime.trialViewport = full;
      final wideClip = runtime
          .camera()
          .projection
          .getProjectionMatrix(surface.aspectRatio)
          .transform(hand.clone());
      expect(wideClip.x / wideClip.w, inExclusiveRange(-1, 1));
      expect(wideClip.z / wideClip.w, oldClip.z / oldClip.w);
    }
  });

  test('right phone tilt turns Leo left in all three spatial channels', () {
    final leftward = trialSpatialMotion(.65);
    expect(leftward.headYaw, lessThan(0));
    expect(leftward.gaze, lessThan(0));
    expect(leftward.bodyYaw, lessThan(0));
    final rightward = trialSpatialMotion(-.65);
    expect(rightward.headYaw, greaterThan(0));
    expect(rightward.gaze, greaterThan(0));
    expect(rightward.bodyYaw, greaterThan(0));
  });

  test('studioTime previews each full-screen palette with white text contrast across the gradient', () {
    const hours = [6, 11, 17, 21];
    const palettes = [
      [Color(0xFF364854), Color(0xFF637683), Color(0xFF697680)],
      [Color(0xFF444444), Color(0xFF6B6B6B), Color(0xFF727272)],
      [Color(0xFF564237), Color(0xFF7E685B), Color(0xFF76665E)],
      [Color(0xFF222026), Color(0xFF3B3639), Color(0xFF473E38)],
    ];
    final trial = Uri.parse(
      'https://example.test/scene/step-trial/?atmosphere=snow',
    );
    for (final (i, time) in TrialStudioTime.values.indexed) {
      final preview = trialStudioPreview(
        trial.replace(
          queryParameters: {...trial.queryParameters, 'studioTime': time.name},
        ),
      );
      expect(preview, time);
      final paint = trialStudioGradient(hours[(i + 1) % 4], preview: preview);
      expect(paint, trialStudioGradient(hours[i]));
      expect(paint.colors, palettes[i]);
      expect(paint.begin, Alignment.topCenter);
      expect(paint.end, Alignment.bottomCenter);
      for (var step = 0; step <= 100; step++) {
        final t = step / 100;
        final background = t <= .72
            ? Color.lerp(paint.colors[0], paint.colors[1], t / .72)!
            : Color.lerp(paint.colors[1], paint.colors[2], (t - .72) / .28)!;
        expect(
          1.05 / (background.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
    expect(trialStudioPreview(trial), isNull);
    expect(
      trialStudioPreview(trial.replace(query: 'studioTime=invalid')),
      isNull,
    );
  });

  test('local morning, day, evening and night change at exact boundaries', () {
    LinearGradient at(int hour) => trialStudioGradient(hour);
    expect(at(0), at(5));
    expect(at(6), at(10));
    expect(at(11), at(16));
    expect(at(11).begin, neutralTrialStudioGradient.begin);
    expect(at(11).colors.first, neutralTrialStudioGradient.colors.first);
    expect(at(17), at(20));
    expect(at(21), at(0));
    expect({at(0), at(6), at(11), at(17)}, hasLength(4));
    expect(at(17).begin, Alignment.topCenter);
    for (final (endHour, hour) in [(6, 5), (11, 6), (17, 11), (21, 17)]) {
      expect(
        nextTrialStudioChange(DateTime(2026, 12, 4, hour, 59)),
        DateTime(2026, 12, 4, endHour),
      );
    }
    expect(
      nextTrialStudioChange(DateTime(2026, 12, 4, 23, 59)),
      DateTime(2026, 12, 5, 6),
    );
  });

  testWidgets(
    'pausing removes the sensor and eases camera and weather input to zero before resume',
    (tester) async {
      final sensor = _Sensor();
      final view = TrialSpatialView(sensor: sensor);
      addTearDown(view.dispose);
      view.configure(enabled: true, paused: false);
      sensor.send(inclination(0, -30));
      await tester.pump();

      for (var i = 0; i < 30; i++) {
        sensor.send(inclination(0, -12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(view.value.x, closeTo(-.5, .04));
      view.configure(enabled: true, paused: true);
      expect(sensor.stops, 1);
      final before = view.value.x;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(view.value.x, inExclusiveRange(before, 0));
      for (var i = 0; i < 55; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(view.value, neutralTrialTilt);
      view.configure(enabled: true, paused: false);
      expect(sensor.starts, 2);
      sensor.send(inclination(0, 47));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(view.value.x, greaterThan(0));
      sensor.send(inclination(0, 0));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(view.value, neutralTrialTilt);
    },
  );

  test('trial gaze compensates the rest turn and still follows the board', () {
    final rig = {'head': 'head', 'eyes': <String>[], 'hair': <Map>[]};
    final trial = SecondaryMotion(Node(), rig, centeredTrial: true);
    final legacy = SecondaryMotion(Node(), rig);
    expect(trial.yaw, 0);
    expect(legacy.yaw, .30);
    for (final phase in [
      'idle',
      'listen',
      'choice',
      'recall',
      'invite',
      'demonstrate',
    ]) {
      for (final t in [0.0, .45, 5.45, 16.4]) {
        final pose = teachingIntent(phase, t, centeredTrial: true);
        expect([
          pose.body,
          pose.head,
          pose.roll,
          pose.pitch,
          pose.gaze,
        ], everyElement(0));
      }
    }
    final weights = <String, double>{};
    trial.update(1 / 60, weights, phase: 'listen');
    expect(weights['GazeDown'], inInclusiveRange(.012, .024));
    expect(weights['GazeLeft'], inInclusiveRange(.01, .09));
    expect(weights['GazeRight'], 0);
    final formalWeights = <String, double>{};
    legacy.update(1 / 60, formalWeights, phase: 'listen');
    expect(formalWeights['GazeDown'], greaterThanOrEqualTo(.025));
    expect(formalWeights['Breathe'], 0);
    expect(weights['Breathe'], inInclusiveRange(0, .35));
    trial.update(1 / 60, weights, phase: 'listen', boardAttention: 1);
    expect(weights['GazeRight'], greaterThan(0));
    for (var i = 0; i < 120; i++) {
      trial.update(1 / 60, weights, phase: 'listen');
    }
    expect(weights['GazeRight'], 0);
    expect(weights['GazeLeft'], closeTo(.19 * .48, .031));
  });

  test(
    'default-on entry retries denial and coalesces concurrent prompts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final denied = Completer<bool>();
      var calls = 0;
      final settings = AppSettings(
        requestSpatialPermission: () {
          calls++;
          return denied.future;
        },
      );
      addTearDown(settings.dispose);
      await settings.load();
      expect(settings.spatialView, isTrue);
      expect(settings.spatialActive, isFalse);
      expect(calls, 0);
      final entry = settings.requestSpatialOnEntry();
      expect(calls, 1);
      await settings.requestSpatialOnEntry();
      denied.complete(false);
      await entry;
      await settings.requestSpatialOnEntry();
      expect(calls, 2);
      expect(settings.spatialActive, isFalse);
      expect(settings.spatialView, isTrue);
      expect(settings.spatialViewNotice, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('lesson.spatialView'), isNull);
      await settings.setSpatialView(false);
      expect(prefs.getBool('lesson.spatialView'), isFalse);
    },
  );

  test('once retries a denied spatial permission and caches a grant', () async {
    final sensor = _Sensor()..allowed = false;
    final view = TrialSpatialView(sensor: sensor);
    addTearDown(view.dispose);
    expect(await view.requestPermission(once: true), isFalse);
    sensor.allowed = true;
    expect(await view.requestPermission(once: true), isTrue);
    sensor.allowed = false;
    expect(await view.requestPermission(once: true), isTrue);
    expect(sensor.permissionRequests, 2);
  });

  test('explicit opt-out skips entry and permission is shared across trial page instances', () async {
    SharedPreferences.setMockInitialValues({'lesson.spatialView': false});
    final sensor = _Sensor();
    final view = TrialSpatialView(sensor: sensor);
    addTearDown(view.dispose);
    final settings = AppSettings(
      requestSpatialPermission: view.requestPermission,
      requestInitialSpatialPermission: () => view.requestPermission(once: true),
    );
    addTearDown(settings.dispose);
    await settings.load();
    await settings.requestSpatialOnEntry();
    expect(sensor.permissionRequests, 0);
    await settings.setSpatialView(true);
    expect(settings.spatialActive, isTrue);
    final reopened = AppSettings(
      requestSpatialPermission: view.requestPermission,
      requestInitialSpatialPermission: () => view.requestPermission(once: true),
    );
    addTearDown(reopened.dispose);
    await reopened.load();
    await reopened.requestSpatialOnEntry();
    expect(reopened.spatialActive, isTrue);
    expect(sensor.permissionRequests, 1);
  });

  testWidgets(
    'approved snow has two uneven banks and tilt shifts both snow and rain',
    (tester) async {
      final atmosphere = find.byType(WeatherAtmosphere);
      final painting = find.descendant(
        of: atmosphere,
        matching: find.byType(CustomPaint),
      );
      dynamic painter() => tester.widget<CustomPaint>(painting).painter!;
      Future<void> render(
        String key,
        WeatherAtmosphereMode mode,
        double tilt,
      ) => tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 844,
              height: 310,
              child: WeatherAtmosphere(
                key: ValueKey(key),
                mode: mode,
                tiltX: tilt,
              ),
            ),
          ),
        ),
      );
      Future<double> snowX(double tilt, String key) async {
        await render(key, WeatherAtmosphereMode.snow, tilt);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final dynamic layer = painter();
        final heights = List<double>.from(layer.snowHeights as Iterable);
        final back = List<double>.from(layer.backSnowHeights as Iterable);
        expect(heights, hasLength(144));
        expect(back, hasLength(144));
        expect(heights.toSet().length, greaterThan(20));
        expect(back.toSet().length, greaterThan(20));
        expect(heights, isNot(back));
        expect((layer.flakes as List).length, inInclusiveRange(58, 96));
        return (layer.flakes as List).first.x as double;
      }

      final left = await snowX(-1, 'left');
      final right = await snowX(1, 'right');
      expect(right - left, greaterThan(2));
      Future<double> rainX(double tilt, String key) async {
        await render(key, WeatherAtmosphereMode.rain, tilt);
        for (var frame = 0; frame < 5; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final dynamic drop = (painter().rainStreaks as List).first;
        final x = drop.x as double;
        for (var frame = 0; frame < 5; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        return drop.x - x as double;
      }

      expect(await rainX(-1, 'rain-left'), lessThan(0));
      expect(await rainX(0, 'rain-center'), greaterThan(0));
      expect(await rainX(1, 'rain-right'), greaterThan(2));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
