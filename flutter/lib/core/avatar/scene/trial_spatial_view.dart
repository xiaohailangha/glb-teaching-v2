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

/// Screen-relative roll around the real horizon. Holding an angle does
/// not affect the zero point used for subsequent readings.
class TrialTiltFilter {
  double _target = 0, _smoothed = 0, _velocity = 0;
  TrialTilt value = neutralTrialTilt;

  bool sample(TrialGravitySample sample) {
    final degrees = _gravityDegrees(screenLateralGravity(sample));
    _target = degrees.sign * ((degrees.abs() - 2) / 20).clamp(0.0, 1.0);
    if (_target.abs() < 1e-10) _target = 0.0;
    return !settled;
  }

  void clear() {
    _target = _smoothed = 0;
  }

  TrialTilt advance(double seconds) {
    var position = value.x;
    if (_target * position < 0 || _target * _smoothed < 0) {
      // A real crossover cannot keep presenting the previous direction.
      position = _smoothed = _velocity = 0;
    }
    final gain = 1 - math.exp(-seconds / .12);
    _smoothed += (_target - _smoothed) * gain;
    if ((_target - _smoothed).abs() < .0001) _smoothed = _target;

    // Exact critically damped spring for stable updates across frame rates.
    final decay = math.exp(-18 * seconds);
    final error = position - _smoothed;
    final impulse = _velocity + 18 * error;
    final offset = (error + impulse * seconds) * decay;
    final speed = (_velocity - 18 * impulse * seconds) * decay;
    final next = _smoothed + offset;
    final side = _target == 0 ? position.sign : _target.sign;
    if (next * side <= 0 || (offset.abs() < .0005 && speed.abs() < .01)) {
      _velocity = 0;
      return value = (x: _smoothed, y: 0.0);
    }
    _velocity = speed;
    return value = (x: next.clamp(-1.0, 1.0), y: 0.0);
  }

  bool get settled =>
      value.x == _target && _smoothed == _target && _velocity == 0;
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
  Future<bool>? _permission;
  bool _permissionPending = false;
  bool _permissionGranted = false;

  Future<bool> requestPermission({bool once = false}) {
    final previous = _permission;
    if (previous != null && _permissionPending) return previous;
    if (previous != null && once && _permissionGranted) return previous;
    _permissionPending = true;
    final future = _sensor.requestPermission().then((granted) {
      _permissionGranted = granted;
      return granted;
    }).whenComplete(() {
      _permissionPending = false;
    });
    _permission = future;
    return future;
  }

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
    _filter.clear();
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
