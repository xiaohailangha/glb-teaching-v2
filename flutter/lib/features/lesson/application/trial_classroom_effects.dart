import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TrialMagic {
  wish,
  cheers;

  static TrialMagic? fromName(String? name) => switch (name) {
    'wish' => wish,
    'cheers' => cheers,
    _ => null,
  };
}

typedef TrialFirework = ({int seed, bool cold});

/// One per trial page, shared with the avatar and retained across courses.
class TrialClassroomEffects {
  TrialClassroomEffects({Future<SharedPreferences>? preferences})
    : _preferences = preferences;

  static const totalPassedKey = 'lesson.totalPassedUtterances';
  static const coldDuration = Duration(milliseconds: 4500);
  static const milestones = {5, 10, 20, 30, 40, 50, 60, 80, 100};

  static bool isMilestone(int count) =>
      milestones.contains(count) || count > 100 && count % 20 == 0;

  final Future<SharedPreferences>? _preferences;
  final gustPulse = ValueNotifier<int>(0);
  final fireworks = ValueNotifier<TrialFirework?>(null);
  final magic = ValueNotifier<({TrialMagic kind, int serial})?>(null);
  int _magicSerial = 0;

  void showMagic(TrialMagic kind) =>
      magic.value = (kind: kind, serial: ++_magicSerial);

  Future<void> _writes = Future<void>.value();
  Timer? _cold;
  int _epoch = 0, _fireworkSeed = 0;
  bool _disposed = false;

  void resetPresentation() {
    _epoch++;
    fireworks.value = null;
    magic.value = null;
    _cold?.cancel();
    _cold = null;
  }

  void finishFirework(int seed) {
    if (!_disposed && fireworks.value?.seed == seed) fireworks.value = null;
  }

  /// Persist in order when two grades settle before the previous disk write.
  Future<void> pass({required bool newlyPassed}) {
    gustPulse.value++;
    final epoch = _epoch;
    _writes = _writes.then((_) async {
      var cold = false;
      if (newlyPassed) {
        try {
          final prefs = await (_preferences ?? SharedPreferences.getInstance());
          final count = (prefs.getInt(totalPassedKey) ?? 0) + 1;
          cold =
              await prefs.setInt(totalPassedKey, count) && isMilestone(count);
        } catch (_) {
          // A visual reward must never interrupt the lesson.
        }
      }
      if (_disposed || epoch != _epoch || (!cold && _cold != null)) return;
      fireworks.value = (seed: ++_fireworkSeed, cold: cold);
      if (cold) {
        _cold?.cancel();
        _cold = Timer(coldDuration, () => _cold = null);
      }
    });
    return _writes;
  }

  void dispose() {
    _disposed = true;
    _cold?.cancel();
    gustPulse.dispose();
    fireworks.dispose();
    magic.dispose();
  }
}
