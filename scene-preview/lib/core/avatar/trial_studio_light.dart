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
  colors: [Color(0xFF364854), Color(0xFF637683), Color(0xFF6C7D87)],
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

LinearGradient trialStudioGradient(int hour, {TrialStudioTime? preview}) =>
    switch (preview ??
    switch (hour) {
      >= 6 && < 11 => TrialStudioTime.morning,
      >= 11 && < 17 => TrialStudioTime.day,
      >= 17 && < 21 => TrialStudioTime.evening,
      _ => TrialStudioTime.night,
    }) {
      TrialStudioTime.morning => _morningGradient,
      TrialStudioTime.day => neutralTrialStudioGradient,
      TrialStudioTime.evening => _eveningGradient,
      TrialStudioTime.night => _nightGradient,
    };

// Preserve the supplied set colors around Leo. Bright morning and day need
// a faint shade behind the reading lane for 4.5:1 white teaching text.
Color trialStudioReadingShade(LinearGradient gradient) =>
    gradient == _morningGradient || gradient == neutralTrialStudioGradient
    ? const Color(0x1A000000)
    : Colors.transparent;

DateTime nextTrialStudioChange(DateTime now) {
  final boundary = [6, 11, 17, 21, 30].firstWhere((hour) => hour > now.hour);
  return DateTime(now.year, now.month, now.day, boundary);
}
