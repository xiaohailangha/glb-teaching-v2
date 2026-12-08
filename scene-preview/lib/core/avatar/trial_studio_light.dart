import 'package:flutter/material.dart';

enum TrialStudioTime { morning, day, evening, night }

const neutralTrialStudioGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF7D7D7D), Color(0xFF808080)],
);

const _morningGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  stops: [0, .72, 1],
  colors: [Color(0xFF364854), Color(0xFF637683), Color(0xFF697680)],
);

const _dayGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF747474), Color(0xFF767676)],
);

const _eveningGradient = LinearGradient(
  begin: Alignment(.72, -1),
  end: Alignment(-.24, 1),
  stops: [0, .72, 1],
  colors: [Color(0xFF564237), Color(0xFF826C5E), Color(0xFF786962)],
);

const _nightGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF222026), Color(0xFF3B3639), Color(0xFF473E38)],
);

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
