import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

class TrialMemory {
  TrialMemory({Future<SharedPreferences>? preferences})
    : _ready = preferences ?? SharedPreferences.getInstance();

  static const lastVisitKey = 'lesson.lastVisitDate';
  static const timedGreetingKey = 'lesson.lastTimedGreetingDate';
  static const strugglesKey = 'lesson.pastStruggleSteps';
  static const capacity = 60;

  final Future<SharedPreferences> _ready;
  final _struggles = <String>{};
  SharedPreferences? _prefs;
  bool _previewUsed = false;

  static bool preview(Uri url) => url.queryParameters['reunion'] == '1';

  static String? greetingPreview(Uri url) =>
      switch (url.queryParameters['greetingTime']) {
        'morning' => 'morningGreeting',
        'night' => 'lateNightGreeting',
        _ => null,
      };

  Future<String?> takeTimeGreeting({DateTime? now, String? preview}) async {
    final local = now ?? DateTime.now();
    final hour = local.hour;
    final category =
        preview ??
        switch (hour) {
          >= 6 && <= 8 => 'morningGreeting',
          23 || <= 2 => 'lateNightGreeting',
          _ => null,
        };
    if (category == null) return null;
    try {
      final prefs = _prefs ?? await _ready;
      final today = DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).toIso8601String().substring(0, 10);
      if (prefs.getString(timedGreetingKey) == today) return null;
      unawaited(_write(() => prefs.setString(timedGreetingKey, today)));
      return category;
    } catch (_) {
      return null;
    }
  }

  Future<bool> enter({DateTime? now, bool preview = false}) async {
    try {
      final prefs = _prefs ?? await _ready;
      if (_prefs == null) {
        _prefs = prefs;
        final saved = prefs.getStringList(strugglesKey) ?? const [];
        _struggles.addAll(
          saved.skip((saved.length - capacity).clamp(0, saved.length)),
        );
      }
      final local = now ?? DateTime.now();
      final localDay = DateTime.utc(local.year, local.month, local.day);
      final today = localDay.toIso8601String().substring(0, 10);
      final prev = prefs.getString(lastVisitKey);
      final past = prev == null ? null : DateTime.tryParse('${prev}T00:00:00Z');
      final reunion = past != null && localDay.difference(past).inDays >= 2;
      final forced = preview && !_previewUsed;
      _previewUsed |= forced;
      if (prev != today)
        unawaited(_write(() => prefs.setString(lastVisitKey, today)));
      return reunion || forced;
    } catch (_) {
      return false;
    }
  }

  void rememberStruggle(String course, String step) {
    if (!_struggles.add('$course:$step')) return;
    if (_struggles.length > capacity) _struggles.remove(_struggles.first);
    _save();
  }

  bool clearOnFirstPass(String course, String step) {
    if (!_struggles.remove('$course:$step')) return false;
    _save();
    return true;
  }

  void _save() {
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(
        _write(() => prefs.setStringList(strugglesKey, _struggles.toList())),
      );
    }
  }

  static Future<void> _write(Future<bool> Function() write) async {
    try {
      await write();
    } catch (_) {
      // Local memories never block talking or course entry.
    }
  }
}
