import 'package:flutter/material.dart';

import '../../features/lesson/presentation/weather_atmosphere.dart'
    show WeatherAtmosphereMode;

enum TrialStudioTime { morning, day, evening, night }

/// Selectable trial classroom stage themes in Settings ("画面设置 -> 舞台背景")
/// so the user can A/B test Option 1, Option 2, pure HTML Klein Blue, and the
/// classic studio grey on physical devices over real lessons.
enum TrialStageTheme {
  /// 方案一（默认）：北欧雪夜灰蓝径向聚光画室；唤醒暖金系彩蛋切天鹅绒克莱因蓝，夜空系切午夜幕布。
  nordic('雪夜灰蓝', '日常护眼耐看 · 唤醒彩蛋自动变装克莱因蓝/午夜'),

  /// 方案二：常驻电影感柔化深克莱因蓝（压低明度与刺眼度，兼顾品牌感与音标可读性）。
  cinemaKlein('柔化克莱因', '常驻天鹅绒宝石深蓝 · 护眼不抢音标'),

  /// 对照档 A：100% 原版 v42.html 满血克莱因蓝（用于 OLED 真机直接对比亮度与饱和度）。
  pureKlein('原版克莱因', 'HTML 满饱和克莱因蓝 · 强戏剧对比'),

  /// 对照档 B：原有四时段经典中性画室灰。
  classic('经典画室', '原版中性审片灰 · 随清晨/日间/傍晚/夜间流转');

  const TrialStageTheme(this.label, this.description);
  final String label;
  final String description;

  bool get usesKleinLighting =>
      this == TrialStageTheme.cinemaKlein || this == TrialStageTheme.pureKlein;
}

const neutralTrialStudioGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF7D7D7D), Color(0xFF808080)],
);

/// 方案一主舞台：带轻微偏心径向舞台聚光与 6% 北欧雪夜冷灰蓝呼吸感，告别死板水泥平灰。
const nordicStudioRadialGradient = RadialGradient(
  center: Alignment(0.24, -0.26),
  radius: 1.12,
  stops: [0.0, 0.58, 1.0],
  colors: [Color(0xFF4A566A), Color(0xFF343E4E), Color(0xFF222836)],
);

/// 方案二主舞台：电影感柔化天鹅绒深克莱因蓝（较 HTML 电光蓝压暗 22%、柔化 18%，护眼耐看）。
const cinemaKleinRadialGradient = RadialGradient(
  center: Alignment(0.30, -0.28),
  radius: 1.08,
  stops: [0.0, 0.54, 1.0],
  colors: [Color(0xFF1845B8), Color(0xFF0E2C7E), Color(0xFF071742)],
);

/// 原版 v42.html `.stage.klein` 满血克莱因蓝：`radial-gradient(ellipse at 65% 36%, #1f64f0, #1042c4, #072070)`。
const pureKleinRadialGradient = RadialGradient(
  center: Alignment(0.30, -0.28),
  radius: 1.05,
  stops: [0.0, 0.52, 1.0],
  colors: [Color(0xFF1F64F0), Color(0xFF1042C4), Color(0xFF072070)],
);

/// 克莱因蓝体系下的深渊海蓝（供同色系青蓝荧光海浪 `ocean` 使用，避免海浪与亮蓝背景撞色）。
const abyssalKleinRadialGradient = RadialGradient(
  center: Alignment(0.30, -0.28),
  radius: 1.08,
  stops: [0.0, 0.56, 1.0],
  colors: [Color(0xFF122B6E), Color(0xFF0B1B48), Color(0xFF060F29)],
);

/// 原版 v42.html `.stage.night` 午夜天鹅绒渐变。
const trialMidnightStageGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0.0, 0.68, 1.0],
  colors: [Color(0xFF161926), Color(0xFF242636), Color(0xFF2E2C38)],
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

TrialStageTheme parseTrialStageTheme(String? raw) => switch (raw?.trim()) {
  'nordic' => TrialStageTheme.nordic,
  'cinemaKlein' || 'cinema-klein' || 'cinema' => TrialStageTheme.cinemaKlein,
  'pureKlein' || 'pure-klein' || 'klein' => TrialStageTheme.pureKlein,
  'classic' || 'grey' || 'gray' => TrialStageTheme.classic,
  _ => TrialStageTheme.nordic,
};

TrialStageTheme? trialStageThemePreview(Uri location) {
  final raw =
      location.queryParameters['stageTheme'] ?? location.queryParameters['bg'];
  if (raw == null || raw.trim().isEmpty) return null;
  return switch (raw.trim()) {
    'nordic' => TrialStageTheme.nordic,
    'cinemaKlein' || 'cinema-klein' || 'cinema' => TrialStageTheme.cinemaKlein,
    'pureKlein' || 'pure-klein' || 'klein' => TrialStageTheme.pureKlein,
    'classic' || 'grey' || 'gray' => TrialStageTheme.classic,
    _ => null,
  };
}

bool _isWarmComplementaryEgg(WeatherAtmosphereMode mode) =>
    mode == WeatherAtmosphereMode.autumn ||
    mode == WeatherAtmosphereMode.fish ||
    mode == WeatherAtmosphereMode.rain ||
    mode == WeatherAtmosphereMode.puppy;

bool _isRomanticEgg(WeatherAtmosphereMode mode) =>
    mode != WeatherAtmosphereMode.none && mode != WeatherAtmosphereMode.snow;

/// Resolves the live classroom backdrop gradient from the user's selected
/// [theme] and the currently active [atmosphere] easter egg.
Gradient resolveTrialStageGradient({
  required TrialStageTheme theme,
  required Gradient classicStudioGradient,
  required WeatherAtmosphereMode atmosphere,
}) {
  switch (theme) {
    case TrialStageTheme.nordic:
      if (!_isRomanticEgg(atmosphere)) return nordicStudioRadialGradient;
      return _isWarmComplementaryEgg(atmosphere)
          ? cinemaKleinRadialGradient
          : trialMidnightStageGradient;
    case TrialStageTheme.cinemaKlein:
      return atmosphere == WeatherAtmosphereMode.ocean
          ? abyssalKleinRadialGradient
          : cinemaKleinRadialGradient;
    case TrialStageTheme.pureKlein:
      return atmosphere == WeatherAtmosphereMode.ocean
          ? abyssalKleinRadialGradient
          : pureKleinRadialGradient;
    case TrialStageTheme.classic:
      return _isRomanticEgg(atmosphere)
          ? trialMidnightStageGradient
          : classicStudioGradient;
  }
}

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
