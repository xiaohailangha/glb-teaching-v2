import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  int starts = 0, stops = 0;

  @override
  Future<bool> requestPermission() async => true;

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
    seconds: 1 / 60,
    angle: angle,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('gravity projects onto the physical right axis in all four screen orientations', () {
    const sample = (x: 3.0, y: 4.0, z: 8.44, angle: 0, seconds: 1 / 60);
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
          seconds: sample.seconds,
        )),
        expected,
      );
    }
    expect(trialScreenAngle(screen: 270, legacy: 90, apple: true), 90);
    expect(trialScreenAngle(screen: 90, legacy: 270), 90);
    expect(trialScreenAngle(legacy: -90), 270);

    for (final angle in [0, 90, 180, 270]) {
      for (final side in [-1, 1]) {
        final filter = TrialTiltFilter()..sample(inclination(angle, 12));
        for (var i = 0; i < 38; i++) {
          filter.sample(inclination(angle, 12 + 16.0 * side));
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

  test('gravity projection stays continuous when front tilt crosses vertical in either landscape', () {
    for (final angle in [90, 270]) {
      final filter = TrialTiltFilter();
      for (var degree = 65; degree <= 115; degree++) {
        final radians = degree * math.pi / 180;
        final y = angle == 90 ? 2.5 : -2.5;
        final perpendicular = math.sqrt(9.81 * 9.81 - y * y);
        filter.sample((
          x: perpendicular * math.sin(radians),
          y: y,
          z: perpendicular * math.cos(radians),
          seconds: 1 / 60,
          angle: angle,
        ));
        expect(filter.advance(1 / 60), neutralTrialTilt);
      }
      filter.sample(inclination(angle == 90 ? 270 : 90, -20));
      expect(filter.advance(1 / 60), neutralTrialTilt);
    }
  });

  test('low-pass suppresses short shake without removing steady 12 degree parallax', () {
    final filter = TrialTiltFilter()..sample(inclination(90, 0));
    var jitter = 0.0;
    for (var i = 0; i < 50; i++) {
      filter.sample(inclination(90, i.isEven ? 8 : -8));
      jitter = math.max(jitter, filter.advance(1 / 60).x.abs());
    }
    expect(jitter, lessThan(.13));
    for (var i = 0; i < 45; i++) {
      filter.sample(inclination(90, 12));
      filter.advance(1 / 60);
    }
    expect(filter.value.x, greaterThan(.85));
    expect(filter.value.y, 0);
  });

  test(
    'a leaned grip holds lateral movement for 3.2 seconds and then recenters',
    () {
      final filter = TrialTiltFilter()..sample(inclination(90, 38));
      expect(filter.advance(.016), neutralTrialTilt);
      for (var i = 0; i < 162; i++) {
        filter.sample(inclination(90, 60));
        filter.advance(1 / 60);
      }
      expect(filter.value.x, greaterThan(.75));
      for (var i = 0; i < 94; i++) {
        filter.sample(inclination(90, 60));
        filter.advance(1 / 60);
      }
      expect(filter.value.x, closeTo(0, .025));
      expect(filter.value.y, 0);
    },
  );

  test(
    'both camera framings and Leo spatial accents stay horizontal and clamped',
    () {
      for (final distance in [2.0, 4.5]) {
        final center = trialOrbit(distance, 1.2, (x: 0.0, y: 9.0));
        final origin = math.atan2(center.x, -center.z);
        for (final side in [-1.0, 1.0]) {
          final point = trialOrbit(distance, 1.2, (x: 3 * side, y: -9.0));
          final yaw = math.atan2(point.x, -point.z) - origin;
          expect(yaw * 180 / math.pi, closeTo(10 * side, 1e-5));
          expect(point.y, center.y);
          expect(trialSpatialMotion(side * 3), (
            headYaw: -side * .22,
            bodyYaw: -side * .10,
            gaze: -side * .38,
          ));
        }
      }
    },
  );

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

  test(
    'studioTime previews exact color stops and preserves white text contrast',
    () {
      const hours = [6, 11, 17, 21];
      const palettes = [
        [Color(0xFF364854), Color(0xFF637683), Color(0xFF6C7D87)],
        [Color(0xFF444444), Color(0xFF7D7D7D), Color(0xFF808080)],
        [Color(0xFF564237), Color(0xFF826C5E), Color(0xFF786962)],
        [Color(0xFF222026), Color(0xFF3B3639), Color(0xFF473E38)],
      ];
      const begins = [
        Alignment.topLeft,
        Alignment.topCenter,
        Alignment(.72, -1),
        Alignment.topCenter,
      ];
      final trial = Uri.parse(
        'https://example.test/scene/step-trial/?atmosphere=snow',
      );
      for (final (i, time) in TrialStudioTime.values.indexed) {
        final preview = trialStudioPreview(
          trial.replace(
            queryParameters: {
              ...trial.queryParameters,
              'studioTime': time.name,
            },
          ),
        );
        expect(preview, time);
        final paint = trialStudioGradient(hours[(i + 1) % 4], preview: preview);
        expect(paint, trialStudioGradient(hours[i]));
        expect(paint.colors, palettes[i]);
        expect(paint.begin, begins[i]);
        final shade = trialStudioReadingShade(paint);
        for (var step = 0; step <= 100; step++) {
          final t = step / 100;
          final background = t <= .72
              ? Color.lerp(paint.colors[0], paint.colors[1], t / .72)!
              : Color.lerp(paint.colors[1], paint.colors[2], (t - .72) / .28)!;
          final readingColor = Color.alphaBlend(shade, background);
          expect(
            1.05 / (readingColor.computeLuminance() + .05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
      expect(trialStudioPreview(trial), isNull);
      expect(
        trialStudioPreview(trial.replace(query: 'studioTime=invalid')),
        isNull,
      );
    },
  );

  test('local morning, day, evening and night change at exact boundaries', () {
    LinearGradient at(int hour) => trialStudioGradient(hour);
    expect(at(0), at(5));
    expect(at(6), at(10));
    expect(at(11), neutralTrialStudioGradient);
    expect(at(16), neutralTrialStudioGradient);
    expect(at(17), at(20));
    expect(at(21), at(0));
    expect({at(0), at(6), at(11), at(17)}, hasLength(4));
    expect(at(17).begin, const Alignment(.72, -1));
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
      expect(view.value.x, greaterThan(.7));
      view.configure(enabled: true, paused: true);
      expect(sensor.stops, 1);
      final before = view.value.x;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(view.value.x, inExclusiveRange(0, before));
      for (var i = 0; i < 38; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(view.value, neutralTrialTilt);
      view.configure(enabled: true, paused: false);
      expect(sensor.starts, 2);
      sensor.send(inclination(0, 47));
      await tester.pump();
      expect(view.value, neutralTrialTilt);
    },
  );

  test('spatial preference defaults off and denial persists off without a launch-time request', () async {
    SharedPreferences.setMockInitialValues({});
    var calls = 0;
    final first = AppSettings(
      requestSpatialPermission: () async {
        calls++;
        return true;
      },
    );
    addTearDown(first.dispose);
    await first.load();
    expect(first.spatialView, isFalse);
    expect(calls, 0);
    final requested = first.setSpatialView(true);
    expect(calls, 1);
    await requested;
    expect(first.spatialView, isTrue);
    final reopened = AppSettings(
      requestSpatialPermission: () async {
        calls++;
        return false;
      },
    );
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.spatialView, isTrue);
    expect(calls, 1);
    await reopened.setSpatialView(true);
    expect(reopened.spatialView, isFalse);
    expect(reopened.spatialViewNotice, isNotNull);
    expect(
      (await SharedPreferences.getInstance()).getBool('lesson.spatialView'),
      isFalse,
    );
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
      await render('rain', WeatherAtmosphereMode.rain, 0);
      expect(painter().windRatio, closeTo(.08, 1e-5));
      await render('rain', WeatherAtmosphereMode.rain, 1);
      expect(painter().windRatio, closeTo(.30, 1e-5));
      await render('rain', WeatherAtmosphereMode.rain, -1);
      expect(painter().windRatio, closeTo(-.14, 1e-5));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
