import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/trial_orientation_sensor.dart';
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

  test('a tilted grip starts centered, tracks relative movement, and recenters near two seconds', () {
    final filter = TrialTiltFilter();
    filter.sample((beta: 125, gamma: -60, angle: 90));
    expect(filter.advance(.016), neutralTrialTilt);
    filter.sample((beta: 145, gamma: -49, angle: 90));
    for (var i = 0; i < 20; i++) {
      filter.advance(1 / 60);
    }
    expect(filter.value.x, greaterThan(.6));
    expect(filter.value.y, lessThan(-.45));
    expect(filter.value.x, lessThanOrEqualTo(1));
    for (var i = 0; i < 106; i++) {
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
