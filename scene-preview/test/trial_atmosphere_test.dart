import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/trial_atmosphere.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';

void main() {
  const none = WeatherAtmosphereMode.none;
  const snow = WeatherAtmosphereMode.snow;
  const rain = WeatherAtmosphereMode.rain;
  const meteor = WeatherAtmosphereMode.meteor;

  test('weather is asynchronous and a saved snow command expires at device midnight', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 12, 4, 23, 59, 59);
    var requests = 0;
    final api = AuthApi(
      origin: Uri.parse('https://www.example.test'),
      client: MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/auth/guided/trial-atmosphere');
        expect(
          request.url.queryParameters['utcOffset'],
          now.timeZoneOffset.inMinutes.toString(),
        );
        return http.Response('{"mode":"rain"}', 200);
      }),
    );
    final weather = TrialWeather(api, now: () => now);
    addTearDown(api.dispose);
    weather.start();
    expect(weather.value, none);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(weather.value, rain);
    weather.activateSnow();
    expect(weather.value, snow);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(TrialWeather.easterEggKey), '2026-12-04/snow');
    weather.dispose();

    final reopened = TrialWeather(api, now: () => now);
    reopened.start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reopened.value, snow);
    now = DateTime(2026, 12, 5);
    await Future<void>.delayed(const Duration(milliseconds: 1050));
    expect(reopened.value, rain);
    expect(requests, greaterThanOrEqualTo(2));
    reopened.dispose();
  });

  test(
    'URL previews accept all nine atmospheres and Christmas still shows snow',
    () async {
      SharedPreferences.setMockInitialValues({});
      final api = AuthApi(
        origin: Uri.parse('https://www.example.test'),
        client: MockClient((_) async => http.Response('provider offline', 503)),
      );
      addTearDown(api.dispose);
      for (final (flag, expected) in [
        for (final mode in WeatherAtmosphereMode.values.skip(1))
          (mode.name, mode),
        ('off', none),
        ('RAIN', none),
      ]) {
        final weather = TrialWeather(
          api,
          previewUri: Uri.parse('https://www.example.test/?atmosphere=$flag'),
          now: () => DateTime(2026, 12, 4),
        );
        weather.start();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(weather.value, expected);
        weather.dispose();
      }
      for (final date in [24, 25]) {
        final weather = TrialWeather(api, now: () => DateTime(2026, 12, date));
        weather.start();
        expect(weather.value, snow);
        weather.dispose();
      }
    },
  );

  test(
    'late switches from legacy snow persist atomically until local midnight',
    () async {
      SharedPreferences.setMockInitialValues({
        TrialWeather.snowDateKey: '2026-12-04',
      });
      var now = DateTime(2026, 12, 4, 23, 59, 59, 900);
      final api = AuthApi(
        origin: Uri.parse('https://www.example.test'),
        client: MockClient((_) async => http.Response('{"mode":"rain"}', 200)),
      );
      addTearDown(api.dispose);
      const storageDelay = Duration(milliseconds: 20);
      final beforeReload = TrialWeather(api, now: () => now)..start();
      addTearDown(beforeReload.dispose);
      await Future<void>.delayed(storageDelay);
      expect(beforeReload.value, snow);
      for (final mode in WeatherAtmosphereMode.values.skip(1)) {
        beforeReload.activateAtmosphere(mode);
        expect(beforeReload.value, mode);
      }
      beforeReload.activateSnow();
      expect(beforeReload.value, snow);
      beforeReload.activateAtmosphere(meteor);
      expect(beforeReload.value, meteor);
      await Future<void>.delayed(storageDelay);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString(TrialWeather.easterEggKey),
        '2026-12-04/meteor',
      );
      beforeReload.stop();

      final reopened = TrialWeather(api, now: () => now)..start();
      addTearDown(reopened.dispose);
      await Future<void>.delayed(storageDelay);
      expect(reopened.value, meteor);
      now = DateTime(2026, 12, 5);
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(reopened.value, rain);
    },
  );

  for (final mode in WeatherAtmosphereMode.values.skip(1)) {
    testWidgets('${mode.name} paints and animates the classroom background', (
      tester,
    ) async {
      const size = Size(844, 390);
      final layer = GlobalKey();
      Future<void> render(WeatherAtmosphereMode mode) => tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: layer,
              child: SizedBox.fromSize(
                size: size,
                child: WeatherAtmosphere(mode: mode),
              ),
            ),
          ),
        ),
      );
      Future<String> pixels() async {
        final boundary =
            layer.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 0.5);
          try {
            final bytes = (await image.toByteData())!.buffer.asUint8List();
            return sha256.convert(bytes).toString();
          } finally {
            image.dispose();
          }
        }))!;
      }

      await render(none);
      final empty = await pixels();
      await render(mode);
      final warmup =
          mode == WeatherAtmosphereMode.fish ||
              mode == WeatherAtmosphereMode.puppy
          ? 190
          : 34;
      for (var frame = 0; frame < warmup; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      var first = await pixels();
      if (mode == WeatherAtmosphereMode.fish) {
        // Pods start offscreen and enter at varying times during the first waves.
        for (var sample = 0; sample < 24 && first == empty; sample++) {
          for (var frame = 0; frame < 24; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          first = await pixels();
        }
      }
      expect(first, isNot(empty));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(await pixels(), isNot(first));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'meteor renders moving streaks and respects pause and reduced motion',
    (tester) async {
      const size = Size(844, 390);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> render({bool paused = false, bool reduced = false}) =>
          tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: WeatherAtmosphere(mode: meteor, paused: paused),
              ),
            ),
          );
      final paint = find.descendant(
        of: find.byType(WeatherAtmosphere),
        matching: find.byType(CustomPaint),
      );
      Future<void> frames(int count) async {
        for (var frame = 0; frame < count; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await render();
      await frames(26);
      final dynamic painter = tester.widget<CustomPaint>(paint).painter;
      expect(painter.milkyStars as List, isNotEmpty);
      final dynamic streak = (painter.meteors as List).first;
      final age = streak.age;
      await frames(4);
      expect(streak.age, greaterThan(age));
      await render(paused: true);
      final pausedAge = streak.age;
      await frames(20);
      expect(streak.age, pausedAge);
      await render(reduced: true);
      await frames(20);
      expect(streak.age, pausedAge);
    },
  );

  test(
    'weather retries a timed-out city lookup once in the background',
    () async {
      SharedPreferences.setMockInitialValues({});
      var now = DateTime(2026, 12, 4, 12);
      var reads = 0;
      final api = AuthApi(
        origin: Uri.parse('https://www.example.test'),
        client: MockClient((_) async {
          reads++;
          return http.Response(
            '{"mode":"none"}',
            200,
            headers: {'retry-after': '4'},
          );
        }),
      );
      addTearDown(api.dispose);
      final weather = TrialWeather(api, now: () => now);
      addTearDown(weather.dispose);
      weather.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reads, 1);
      expect(weather.value, none);
      now = now.add(const Duration(seconds: 4));
      weather.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reads, 2);
      now = now.add(const Duration(seconds: 4));
      weather.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reads, 2);
    },
  );
}
