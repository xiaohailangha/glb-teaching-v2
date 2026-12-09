import 'package:flutter/material.dart';

enum TrialStudioTime { morning, day, evening, night }

/// Classic studio time-of-day display mode for the isolated trial classroom.
///
/// Defaults to [auto], which transitions smoothly across all four periods of
/// the day (清晨 / 白天 / 傍晚 / 夜晚) using the device's local clock. The four
/// fixed periods allow immediate previewing in Settings without waiting for the
/// clock to cross a boundary.
enum TrialStudioTimeMode {
  auto('全天自动', '随真实时间流转（清晨 / 白天 / 傍晚 / 夜晚）', Color(0xFF7B8790), null),
  morning(
    '清晨',
    '06:00-11:00 · 晨光灰蓝',
    Color(0xFF637683),
    TrialStudioTime.morning,
  ),
  day('白天', '11:00-17:00 · 经典画室灰', Color(0xFF6B6B6B), TrialStudioTime.day),
  evening(
    '傍晚',
    '17:00-21:00 · 暖棕暮色',
    Color(0xFF7E685B),
    TrialStudioTime.evening,
  ),
  night('夜晚', '21:00-06:00 · 静谧夜灰', Color(0xFF3B3639), TrialStudioTime.night);

  const TrialStudioTimeMode(
    this.label,
    this.description,
    this.swatchColor,
    this.fixedTime,
  );

  final String label;
  final String description;
  final Color swatchColor;
  final TrialStudioTime? fixedTime;

  String get shortRange => switch (this) {
    TrialStudioTimeMode.auto => '随时间变化',
    TrialStudioTimeMode.morning => '06-11',
    TrialStudioTimeMode.day => '11-17',
    TrialStudioTimeMode.evening => '17-21',
    TrialStudioTimeMode.night => '21-06',
  };
}

const neutralTrialStudioGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF7D7D7D), Color(0xFF808080)],
);

const _morningGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF364854), Color(0xFF637683), Color(0xFF697680)],
);

const _dayGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF6B6B6B), Color(0xFF727272)],
);

const _eveningGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF564237), Color(0xFF7E685B), Color(0xFF76665E)],
);

const _nightGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF222026), Color(0xFF3B3639), Color(0xFF473E38)],
);

TrialStudioTimeMode parseTrialStudioTimeMode(String? raw) =>
    switch (raw?.trim()) {
      'morning' => TrialStudioTimeMode.morning,
      'day' => TrialStudioTimeMode.day,
      'evening' => TrialStudioTimeMode.evening,
      'night' => TrialStudioTimeMode.night,
      _ => TrialStudioTimeMode.auto,
    };

String trialStudioPeriodLabel(TrialStudioTime period) => switch (period) {
  TrialStudioTime.morning => '清晨',
  TrialStudioTime.day => '白天',
  TrialStudioTime.evening => '傍晚',
  TrialStudioTime.night => '夜晚',
};

TrialStudioTime? trialStudioPreview(Uri location) =>
    switch (location.queryParameters['studioTime']) {
      'morning' => TrialStudioTime.morning,
      'day' => TrialStudioTime.day,
      'evening' => TrialStudioTime.evening,
      'night' => TrialStudioTime.night,
      _ => null,
    };

TrialStudioTime trialStudioTime(int hour, {TrialStudioTime? preview}) =>
    preview ??
    switch (hour) {
      >= 6 && < 11 => TrialStudioTime.morning,
      >= 11 && < 17 => TrialStudioTime.day,
      >= 17 && < 21 => TrialStudioTime.evening,
      _ => TrialStudioTime.night,
    };

LinearGradient trialStudioGradient(int hour, {TrialStudioTime? preview}) =>
    switch (trialStudioTime(hour, preview: preview)) {
      TrialStudioTime.morning => _morningGradient,
      TrialStudioTime.day => _dayGradient,
      TrialStudioTime.evening => _eveningGradient,
      TrialStudioTime.night => _nightGradient,
    };

DateTime nextTrialStudioChange(DateTime now) {
  final boundary = [6, 11, 17, 21, 30].firstWhere((hour) => hour > now.hour);
  return DateTime(now.year, now.month, now.day, boundary);
}
