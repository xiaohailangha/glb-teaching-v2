import 'package:flutter/material.dart';

import '../../features/lesson/presentation/weather_atmosphere.dart'
    show WeatherAtmosphereMode;

enum TrialStudioTime { morning, day, evening, night }

/// Four unmistakably distinct, whole-screen seamless stage themes (zero
/// left/right split, zero silent easter-egg override when switching in Settings).
enum TrialStageTheme {
  /// 档位 1：深邃午夜剧场黑灰（极衬烟花/流星/天灯/白雪与 Leo 暖肤色）。
  nordic('暗夜星空', '深邃午夜幕布 · 零反光最衬彩蛋与人像', Color(0xFF222534)),

  /// 档位 2：护眼深邃夜蓝（明显深于克莱因蓝，保留蓝调氛围且长时间阅读不刺眼）。
  cinemaKlein('深海暮蓝', '沉静护眼深蓝 · 柔和不抢音标', Color(0xFF152854)),

  /// 档位 3：一整面纯粹通透克莱因蓝（上下均匀柔和过渡，彻底消除左右割裂感）。
  pureKlein('克莱因蓝', '整屏纯粹克莱因蓝 · 艺术馆高级感', Color(0xFF1650DA)),

  /// 档位 4：原有四时段经典中性画室灰。
  classic('经典画室', '原版中性审片灰 · 随早中晚时间流转', Color(0xFF6B6B6B));

  const TrialStageTheme(this.label, this.description, this.swatchColor);
  final String label;
  final String description;
  final Color swatchColor;

  bool get usesKleinLighting =>
      this == TrialStageTheme.cinemaKlein || this == TrialStageTheme.pureKlein;
}

const neutralTrialStudioGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0, .72, 1],
  colors: [Color(0xFF444444), Color(0xFF7D7D7D), Color(0xFF808080)],
);

/// 档位 1（暗夜星空）：一整面均匀柔和的午夜剧场幕布，左右 100% 一致无割裂。
const trialMidnightStageGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0.0, 0.56, 1.0],
  colors: [Color(0xFF161926), Color(0xFF222534), Color(0xFF2B2A36)],
);

/// 保留符号兼容：指向暗夜星空整屏渐变。
const nordicStudioRadialGradient = trialMidnightStageGradient;

/// 档位 2（深海暮蓝）：一整面沉静护眼的深海夜蓝，左右 100% 一致无割裂。
const cinemaKleinRadialGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0.0, 0.52, 1.0],
  colors: [Color(0xFF101E42), Color(0xFF152854), Color(0xFF0D1938)],
);

/// 档位 3（克莱因蓝）：一整面纯粹通透的克莱因蓝（垂直轻柔渐变，彻底去掉偏右聚光灯造成的左右分界）。
const pureKleinRadialGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0.0, 0.54, 1.0],
  colors: [Color(0xFF1A5AE6), Color(0xFF1248CA), Color(0xFF0C349E)],
);

/// 保留符号兼容：深渊海蓝。
const abyssalKleinRadialGradient = cinemaKleinRadialGradient;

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

TrialStageTheme parseTrialStageTheme(String? raw) => switch (raw?.trim()) {
  'nordic' || 'midnight' || 'night' => TrialStageTheme.nordic,
  'cinemaKlein' || 'cinema-klein' || 'cinema' || 'deepBlue' =>
    TrialStageTheme.cinemaKlein,
  'pureKlein' || 'pure-klein' || 'klein' => TrialStageTheme.pureKlein,
  'classic' || 'grey' || 'gray' => TrialStageTheme.classic,
  _ => TrialStageTheme.nordic,
};

TrialStageTheme? trialStageThemePreview(Uri location) {
  final raw =
      location.queryParameters['stageTheme'] ?? location.queryParameters['bg'];
  if (raw == null || raw.trim().isEmpty) return null;
  return switch (raw.trim()) {
    'nordic' || 'midnight' || 'night' => TrialStageTheme.nordic,
    'cinemaKlein' || 'cinema-klein' || 'cinema' || 'deepBlue' =>
      TrialStageTheme.cinemaKlein,
    'pureKlein' || 'pure-klein' || 'klein' => TrialStageTheme.pureKlein,
    'classic' || 'grey' || 'gray' => TrialStageTheme.classic,
    _ => null,
  };
}

/// Always honors the user's selected [theme] directly with a unified
/// whole-screen vertical gradient (no left/right split and no silent override
/// when an easter egg atmosphere is active).
Gradient resolveTrialStageGradient({
  required TrialStageTheme theme,
  required Gradient classicStudioGradient,
  required WeatherAtmosphereMode atmosphere,
}) => switch (theme) {
  TrialStageTheme.nordic => trialMidnightStageGradient,
  TrialStageTheme.cinemaKlein => cinemaKleinRadialGradient,
  TrialStageTheme.pureKlein => pureKleinRadialGradient,
  TrialStageTheme.classic => classicStudioGradient,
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
