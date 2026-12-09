import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A viewport selects one scale. The amount of copy never changes that scale.
class TrialType {
  TrialType(Size size)
    : scale = math.min(size.width / 500, size.height / 350).clamp(.70, 2.0),
      compact = size.height < 340;
  final double scale;
  final bool compact;
  double get title => math.max(14.5, 18 * scale);
  double get label => math.max(14.5, 17 * scale);
  double get body => math.max(14.5, 18 * scale);
  double get caption => math.max(12.5, 14 * scale);
  double get word => math.max(22, 28 * scale);
  double get focusWord => math.max(22, 28 * scale);
  double get sentence => math.max(22, 28 * scale);
  double get phrase => math.max(22, 27 * scale);
  // A complete expression keeps its role across stack, example and comparison.
  double get context => sentence;
  double get tag => math.max(11.5, 13 * scale);
  double get inset => math.max(10, 14 * scale);
  double get sectionGap => gap * (compact ? 2 : 3.5);
  double get ipa => math.max(18, 23 * scale);
  // All teaching blocks use exactly this one responsive gap.
  double get gap => math.max(7, 7 * scale);
  double get ipaTargetHeight => math.max(36, ipa * 1.15 + 2);
  // Balance visible chip bounds, not paragraph baselines or oversized hit rows.
  double get ipaInset => math.max(0, (ipaTargetHeight - (ipa * 1.15 + 2)) / 2);
  double get ipaGap => math.max(0, gap - ipaInset);
  double get ipaMeaningGap => ipaGap + 3 * scale;
  double get headerRow => math.max(title * 1.2, 20);
  double get header => headerRow + gap + (compact ? 4 : 12) * scale + 1.5;
}
