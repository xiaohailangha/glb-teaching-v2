import 'package:flutter/material.dart';

const neutralTrialStudioGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF7D7D7D), Color(0xFF808080)],
);

LinearGradient trialStudioGradient(int hour) {
  if (hour >= 11 && hour < 17) return neutralTrialStudioGradient;
  final morning = hour >= 6 && hour < 11;
  final evening = hour >= 17 && hour < 21;
  final (tint, strength) = morning
      ? (const Color(0xFF8EC5CB), .06)
      : evening
      ? (const Color(0xFFD89B78), .065)
      : (const Color(0xFF8D725B), .05);
  final base = neutralTrialStudioGradient;
  final colors = [
    Color.lerp(base.colors[0], tint, strength)!,
    Color.lerp(base.colors[1], tint, strength * .40)!,
    Color.lerp(
      base.colors[2],
      evening ? base.colors[2] : tint,
      strength * .24,
    )!,
  ];
  if (!morning && !evening) {
    colors[1] = Color.lerp(base.colors[1], const Color(0xFF4B423D), .06)!;
    colors[2] = Color.lerp(base.colors[2], const Color(0xFF574B42), .05)!;
  }
  return LinearGradient(
    begin: evening ? const Alignment(.72, -1) : base.begin,
    end: evening ? const Alignment(-.24, 1) : base.end,
    stops: base.stops,
    colors: colors,
  );
}

DateTime nextTrialStudioChange(DateTime now) {
  final boundary = [6, 11, 17, 21, 30].firstWhere((hour) => hour > now.hour);
  return DateTime(now.year, now.month, now.day, boundary);
}
