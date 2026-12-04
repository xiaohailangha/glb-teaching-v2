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
    expect(prefs.getString(TrialWeather.snowDateKey), '2026-12-04');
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

  test('previews accept only snow and rain, and Christmas needs no weather request', () async {
    SharedPreferences.setMockInitialValues({});
    final api = AuthApi(
      origin: Uri.parse('https://www.example.test'),
      client: MockClient((_) async => http.Response('provider offline', 503)),
    );
    addTearDown(api.dispose);
    for (final (flag, expected) in [
      ('rain', rain),
      ('snow', snow),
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
  });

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
