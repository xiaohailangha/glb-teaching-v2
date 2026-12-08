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
  static const easterEggKey = 'lesson.easterEggAtmosphere';
  static const _weatherLifetime = Duration(minutes: 30);
  final AuthApi api;
  final DateTime Function() _now;
  final WeatherAtmosphereMode _preview;
  WeatherAtmosphereMode _weather = WeatherAtmosphereMode.none;
  ({String date, WeatherAtmosphereMode mode})? _egg;
  String? _activeDate;
  DateTime? _nextWeather;
  bool _active = false, _closed = false, _weatherRetry = false;
  int _request = 0, _eggChanges = 0;
  Future<void> _eggPersistence = Future<void>.value();
  Timer? _timer;

  static String dayKey(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';

  static WeatherAtmosphereMode parseMode(Object? raw) =>
      WeatherAtmosphereMode.values.firstWhere(
        (mode) => mode.name == raw,
        orElse: () => WeatherAtmosphereMode.none,
      );

  static WeatherAtmosphereMode? modeForEasterEgg(Object? egg) => switch (egg) {
    'snow' => WeatherAtmosphereMode.snow,
    'rain' => WeatherAtmosphereMode.rain,
    'wish' => WeatherAtmosphereMode.meteor,
    'autumn' => WeatherAtmosphereMode.autumn,
    'lantern' => WeatherAtmosphereMode.lantern,
    'ocean' => WeatherAtmosphereMode.ocean,
    'bloom' => WeatherAtmosphereMode.bloom,
    'fish' => WeatherAtmosphereMode.fish,
    'puppy' => WeatherAtmosphereMode.puppy,
    _ => null,
  };

  static bool _holiday(DateTime now) =>
      now.month == 12 && (now.day == 24 || now.day == 25);

  void start() {
    if (_active || _closed) return;
    _active = true;
    final changes = _eggChanges;
    unawaited(() async {
      try {
        await _eggPersistence;
        final preferences = await SharedPreferences.getInstance();
        await preferences.reload();
        if (!_active || _closed || changes != _eggChanges) return;
        final stored = preferences.getString(easterEggKey)?.split('/');
        if (stored case [final date, final name]) {
          _egg = (date: date, mode: parseMode(name));
        } else if (preferences.getString(snowDateKey) case final date?) {
          _egg = (date: date, mode: WeatherAtmosphereMode.snow);
        }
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

  void activateSnow() => activateAtmosphere(WeatherAtmosphereMode.snow);

  void activateAtmosphere(WeatherAtmosphereMode mode) {
    if (_closed || mode == WeatherAtmosphereMode.none) return;
    final date = dayKey(_now());
    _egg = (date: date, mode: mode);
    _eggChanges++;
    // One value keeps the date and mode together even when switches race.
    _eggPersistence = _eggPersistence.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(easterEggKey, '$date/${mode.name}');
      } catch (_) {
        // Device storage failure only affects persistence.
      }
    });
    refresh();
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
    final egg = _egg;
    final fixed =
        egg != null && egg.date == day && egg.mode != WeatherAtmosphereMode.none
        ? egg.mode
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
        final mode = parseMode((jsonDecode(result.body) as Map)['mode']);
        if (mode == WeatherAtmosphereMode.snow ||
            mode == WeatherAtmosphereMode.rain) {
          weather = mode;
        }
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
