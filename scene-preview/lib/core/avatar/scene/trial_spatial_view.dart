import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'trial_orientation_sensor.dart';
import 'trial_orientation_sensor_stub.dart'
    if (dart.library.js_interop) 'trial_orientation_sensor_web.dart';

typedef TrialTilt = ({double x, double y});
const neutralTrialTilt = (x: 0.0, y: 0.0);

const _standardGravity = 9.81;

double screenLateralGravity(TrialGravitySample sample) =>
    switch (sample.angle) {
      90 => sample.y,
      180 => -sample.x,
      270 => -sample.y,
      _ => sample.x,
    };

double _gravityDegrees(double lateral) =>
    math.asin((lateral / _standardGravity).clamp(-1.0, 1.0)) * 180 / math.pi;

/// Center on the current grip. Track it gently while moving, and recenter
/// once the new grip has held still long enough to be intentional.
class TrialTiltFilter {
  static const _recenterAfter = 3.2;
  double? _raw, _baseline, _held, _filteredLateral;
  int? _orientation;
  double _stationary = 0, _velocity = 0;
  TrialTilt value = neutralTrialTilt;

  bool sample(TrialGravitySample sample) {
    final lateral = screenLateralGravity(sample);
    if (_orientation != sample.angle || _baseline == null) {
      _orientation = sample.angle;
      _filteredLateral = lateral;
      _raw = _baseline = _held = _gravityDegrees(lateral);
      _stationary = 0;
    } else {
      final old = _filteredLateral!;
      // Projection is linear, so smoothing the screen component before asin
      // filters the gravity vector without any angle wrap or Euler conversion.
      final gain = 1 - math.exp(-sample.seconds.clamp(.001, .10) / .115);
      _filteredLateral = old + (lateral - old) * gain;
      _raw = _gravityDegrees(_filteredLateral!);
    }
    return value.x != 0 || _velocity != 0 || (_raw! - _held!).abs() > .5;
  }

  void recenter() {
    _raw = _baseline = _held = _filteredLateral = null;
    _stationary = 0;
  }

  TrialTilt advance(double seconds) {
    var target = 0.0;
    if (_raw case final raw?) {
      if ((raw - (_held ?? raw)).abs() > .5) {
        _held = raw;
        _stationary = 0;
      }
      _stationary += seconds;
      final base = _baseline ?? raw;
      final dx = raw - base;
      if (_stationary >= _recenterAfter) {
        _baseline = raw;
      } else {
        _baseline = base + dx * (1 - math.exp(-seconds / 4.5));
        target = (dx / 12).clamp(-1.0, 1.0);
      }
    }
    // Exact critically damped spring for stable updates across frame rates.
    final decay = math.exp(-18 * seconds);
    final error = value.x - target;
    final impulse = _velocity + 18 * error;
    final offset = (error + impulse * seconds) * decay;
    final speed = (_velocity - 18 * impulse * seconds) * decay;
    if (offset.abs() < .0005 && speed.abs() < .01) {
      _velocity = 0;
      return value = (x: target, y: 0.0);
    }
    _velocity = speed;
    return value = (x: (target + offset).clamp(-1.0, 1.0), y: 0.0);
  }

  bool get settled =>
      (_raw == null || _stationary >= _recenterAfter) &&
      value == neutralTrialTilt &&
      _velocity == 0;
}

class TrialSpatialView extends ValueNotifier<TrialTilt> {
  TrialSpatialView({TrialOrientationSensor? sensor})
    : _sensor = sensor ?? createTrialOrientationSensor(),
      super(neutralTrialTilt) {
    _ticker = Ticker(_tick);
  }

  final TrialOrientationSensor _sensor;
  final _filter = TrialTiltFilter();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  VoidCallback? _unlisten;
  Timer? _signalTimer;
  bool _hasSignal = false, _disposed = false;
  VoidCallback? onUnavailable;

  bool get supported => _sensor.supported;
  Future<bool> requestPermission() => _sensor.requestPermission();

  void configure({required bool enabled, required bool paused}) {
    if (_disposed) return;
    if (!enabled || paused) {
      if (!enabled) _hasSignal = false;
      _stopListening();
      return;
    }
    if (!supported) {
      _stopListening();
      // The caller may be configuring this while the screen is building.
      scheduleMicrotask(() {
        if (!_disposed) onUnavailable?.call();
      });
      return;
    }
    if (_unlisten != null) return;
    _unlisten = _sensor.listen((sample) {
      _hasSignal = true;
      _signalTimer?.cancel();
      if (_filter.sample(sample)) _animate();
    });
    if (!_hasSignal) {
      _signalTimer = Timer(const Duration(seconds: 4), () {
        _stopListening();
        onUnavailable?.call();
      });
    }
  }

  void _stopListening() {
    _unlisten?.call();
    _unlisten = null;
    _signalTimer?.cancel();
    _filter.recenter();
    if (value != neutralTrialTilt) _animate();
  }

  void _animate() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final delta = elapsed - _last;
    _last = elapsed;
    value = _filter.advance((delta.inMicroseconds / 1e6).clamp(0.0, .12));
    if (_filter.settled) _ticker.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _unlisten?.call();
    _signalTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }
}
