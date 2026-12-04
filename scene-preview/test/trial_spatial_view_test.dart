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
  void Function(TrialOrientationSample)? receiver;
  int starts = 0, stops = 0;

  @override
  Future<bool> requestPermission() async => true;

  @override
  void Function() listen(void Function(TrialOrientationSample) onSample) {
    starts++;
    receiver = onSample;
    return () {
      stops++;
      receiver = null;
    };
  }

  void send({double beta = 25, double gamma = 0, int angle = 0}) =>
      receiver?.call((beta: beta, gamma: gamma, angle: angle));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('maps both landscape axes and both portrait axes', () {
    expect(screenTilt(15, 4, 0), (x: 4.0, y: 15.0));
    expect(screenTilt(15, 4, 90), (x: 15.0, y: -4.0));
    expect(screenTilt(15, 4, 180), (x: -4.0, y: -15.0));
    expect(screenTilt(15, 4, 270), (x: -15.0, y: 4.0));
    expect(screenTilt(15, 4, -90), screenTilt(15, 4, 270));
  });

  test('a tilted grip starts centered, tracks relative movement, and holds its lateral view for 3.2 seconds before recentering', () {
    final filter = TrialTiltFilter();
    filter.sample((beta: 125, gamma: -60, angle: 90));
    expect(filter.advance(.016), neutralTrialTilt);
    filter.sample((beta: 145, gamma: -49, angle: 90));
    for (var i = 0; i < 20; i++) {
      filter.advance(1 / 60);
    }
    expect(filter.value.x, greaterThan(.6));
    expect(filter.value.y, 0);
    expect(filter.value.x, lessThanOrEqualTo(1));
    for (var i = 0; i < 170; i++) {
      filter.sample((beta: 145, gamma: (i % 80).toDouble(), angle: 90));
      filter.advance(1 / 60);
    }
    expect(filter.value.x, greaterThan(.75));
    expect(filter.value.y, 0);
    for (var i = 0; i < 44; i++) {
      filter.advance(1 / 60);
    }
    expect(filter.value.x, closeTo(0, .035));
    expect(filter.value.y, closeTo(0, .035));
    filter.sample((beta: -179, gamma: 33, angle: 270));
    filter.advance(1 / 60);
    expect(filter.value.x, closeTo(0, .03));
    filter.sample((beta: 179, gamma: 33, angle: 270));
    filter.advance(.1);
    expect(filter.value.x.abs(), lessThan(.2));
  });

  test('vertical-only motion has no effect and twelve degrees approaches full left or right', () {
    for (final direction in [-1.0, 1.0]) {
      final filter = TrialTiltFilter();
      filter.sample((beta: 31, gamma: 8, angle: 270));
      expect(filter.sample((beta: 31, gamma: -25, angle: 270)), isFalse);
      expect(filter.advance(.5), neutralTrialTilt);
      filter.sample((beta: 31 - direction * 12.0, gamma: -25, angle: 270));
      for (var i = 0; i < 25; i++) {
        filter.advance(1 / 60);
      }
      expect(filter.value.x * direction, greaterThan(.91));
      expect(filter.value.y, 0);
    }
  });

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
      sensor.send(gamma: -30);
      await tester.pump();
      sensor.send(gamma: -12);
      for (var i = 0; i < 15; i++) {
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
      sensor.send(gamma: 47);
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
