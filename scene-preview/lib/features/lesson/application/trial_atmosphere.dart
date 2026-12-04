import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../auth/auth_api.dart';
import '../presentation/weather_atmosphere.dart';

class TrialWeather extends ValueNotifier<WeatherAtmosphereMode> {
  TrialWeather(this.api, {Uri? previewUri, DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _preview = parseMode(
        (previewUri ?? Uri.base).queryParameters['atmosphere'],
      ),
      super(WeatherAtmosphereMode.none);

  static const snowDateKey = 'lesson.snowEasterEggDate';
  static const _weatherLifetime = Duration(minutes: 30);
  final AuthApi api;
  final DateTime Function() _now;
  final WeatherAtmosphereMode _preview;
  WeatherAtmosphereMode _weather = WeatherAtmosphereMode.none;
  String? _snowDate, _activeDate;
  DateTime? _nextWeather;
  bool _active = false, _closed = false, _weatherRetry = false;
  int _request = 0, _snowChanges = 0;
  Timer? _timer;

  static String dayKey(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';

  static WeatherAtmosphereMode parseMode(Object? raw) => switch (raw) {
    'snow' => WeatherAtmosphereMode.snow,
    'rain' => WeatherAtmosphereMode.rain,
    _ => WeatherAtmosphereMode.none,
  };

  static bool _holiday(DateTime now) =>
      now.month == 12 && (now.day == 24 || now.day == 25);

  void start() {
    if (_active || _closed) return;
    _active = true;
    final changes = _snowChanges;
    unawaited(() async {
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.reload();
        if (!_active || _closed || changes != _snowChanges) return;
        _snowDate = preferences.getString(snowDateKey);
        refresh();
      } catch (_) {
        // Device storage failure only affects persistence.
      }
    }());
    refresh();
  }

  void stop() {
    _active = false;
    _request++;
    _timer?.cancel();
    _nextWeather = null;
    _weatherRetry = false;
  }

  void activateSnow() {
    if (_closed) return;
    final date = _snowDate = dayKey(_now());
    _snowChanges++;
    refresh();
    unawaited(() async {
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(snowDateKey, date);
      } catch (_) {
        // The current session still gets the requested snow.
      }
    }());
  }

  void refresh() {
    if (!_active || _closed) return;
    final now = _now(), day = dayKey(now);
    if (day != _activeDate) {
      _activeDate = day;
      _request++;
      _nextWeather = null;
      _weatherRetry = false;
      _weather = WeatherAtmosphereMode.none;
    }
    final fixed = _snowDate == day
        ? WeatherAtmosphereMode.snow
        : _preview != WeatherAtmosphereMode.none
        ? _preview
        : _holiday(now)
        ? WeatherAtmosphereMode.snow
        : null;
    value = fixed ?? _weather;
    if (fixed == null && !(_nextWeather?.isAfter(now) ?? false)) {
      _nextWeather = now.add(_weatherLifetime);
      final request = ++_request;
      unawaited(_fetch(request, now.timeZoneOffset.inMinutes));
    }
    final midnight = DateTime(now.year, now.month, now.day + 1);
    final due = _nextWeather;
    final next = fixed == null && due != null && due.isBefore(midnight)
        ? due
        : midnight;
    _timer?.cancel();
    _timer = Timer(next.difference(now), refresh);
  }

  Future<void> _fetch(int request, int offset) async {
    var weather = WeatherAtmosphereMode.none;
    var pending = false;
    try {
      final url = api.origin
          .resolve('/api/auth/guided/trial-atmosphere')
          .replace(queryParameters: {'utcOffset': offset.toString()});
      final result = await api.client
          .get(url)
          .timeout(const Duration(seconds: 2));
      if (result.statusCode == 200) {
        pending = result.headers['retry-after'] == '4';
        weather = parseMode((jsonDecode(result.body) as Map)['mode']);
      }
    } catch (_) {
      // Weather is optional and is never awaited by course startup.
    }
    if (_active && !_closed && request == _request) {
      _weather = weather;
      if (pending && !_weatherRetry) {
        _weatherRetry = true;
        _nextWeather = _now().add(const Duration(seconds: 4));
      } else {
        _weatherRetry = false;
      }
      refresh();
    }
  }

  @override
  void dispose() {
    stop();
    _closed = true;
    super.dispose();
  }
}
