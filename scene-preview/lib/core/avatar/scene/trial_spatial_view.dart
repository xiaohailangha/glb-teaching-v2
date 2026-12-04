import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'trial_orientation_sensor.dart';
import 'trial_orientation_sensor_stub.dart'
    if (dart.library.js_interop) 'trial_orientation_sensor_web.dart';

typedef TrialTilt = ({double x, double y});
const neutralTrialTilt = (x: 0.0, y: 0.0);

TrialTilt screenTilt(double beta, double gamma, int angle) =>
    switch ((angle % 360 + 360) % 360) {
      90 => (x: beta, y: -gamma),
      180 => (x: -gamma, y: -beta),
      270 => (x: -beta, y: gamma),
      _ => (x: gamma, y: beta),
    };

double _angleDelta(double angle, double origin) =>
    ((angle - origin + 180) % 360) - 180;

/// Center on the current grip. Track it gently while moving, and recenter
/// once the new grip has held still long enough to be intentional.
class TrialTiltFilter {
  static const _recenterAfter = 1.65;
  TrialTilt? _raw, _baseline, _held;
  int? _orientation;
  double _stationary = 0;
  TrialTilt value = neutralTrialTilt;
  TrialTilt _velocity = neutralTrialTilt;

  bool sample(TrialOrientationSample sample) {
    final next = screenTilt(sample.beta, sample.gamma, sample.angle);
    _raw = next;
    if (_orientation != sample.angle || _baseline == null) {
      _orientation = sample.angle;
      _baseline = _held = next;
      _stationary = 0;
      return value != neutralTrialTilt || _velocity != neutralTrialTilt;
    }
    final held = _held!;
    return value != neutralTrialTilt ||
        _velocity != neutralTrialTilt ||
        _angleDelta(next.x, held.x).abs() > .5 ||
        _angleDelta(next.y, held.y).abs() > .5;
  }

  void recenter() {
    _raw = _baseline = _held = null;
    _stationary = 0;
  }

  TrialTilt advance(double seconds) {
    var target = neutralTrialTilt;
    if (_raw case final raw?) {
      final held = _held ?? raw;
      if (_angleDelta(raw.x, held.x).abs() > .5 ||
          _angleDelta(raw.y, held.y).abs() > .5) {
        _held = raw;
        _stationary = 0;
      }
      _stationary += seconds;
      final base = _baseline ?? raw;
      final dx = _angleDelta(raw.x, base.x), dy = _angleDelta(raw.y, base.y);
      if (_stationary >= _recenterAfter) {
        _baseline = raw;
      } else {
        final gain = 1 - math.exp(-seconds / 2.5);
        _baseline = (x: base.x + dx * gain, y: base.y + dy * gain);
        target = (x: (dx / 14).clamp(-1.0, 1.0), y: (dy / 14).clamp(-1.0, 1.0));
      }
    }
    // Exact critically damped spring for stable updates across frame rates.
    final decay = math.exp(-18 * seconds);
    (double, double) spring(double old, double speed, double goal) {
      final error = old - goal;
      final impulse = speed + 18 * error;
      final offset = (error + impulse * seconds) * decay;
      final next = goal + offset;
      final nextSpeed = (speed - 18 * impulse * seconds) * decay;
      if (offset.abs() < .0005 && nextSpeed.abs() < .01) return (goal, 0);
      return (next.clamp(-1.0, 1.0), nextSpeed);
    }

    final (x, vx) = spring(value.x, _velocity.x, target.x);
    final (y, vy) = spring(value.y, _velocity.y, target.y);
    _velocity = (x: vx, y: vy);
    return value = (x: x, y: y);
  }

  bool get settled =>
      (_raw == null || _stationary >= _recenterAfter) &&
      value == neutralTrialTilt &&
      _velocity == neutralTrialTilt;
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
