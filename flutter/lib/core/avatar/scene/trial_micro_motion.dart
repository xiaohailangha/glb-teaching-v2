import 'dart:math' as math;

class TrialMicroMotion {
  TrialMicroMotion([math.Random? random]) : _random = random ?? math.Random();

  final math.Random _random;
  late double _blinkDelay = _between(2.2, 5.5);
  double _blinkAge = -1;
  bool _doubleBlink = false, _turning = false;
  double _gazeAge = 0, _gazeDelay = 0, _gazeDuration = .03;
  double _gazeFrom = 0, _gazeTo = 0;
  double blink = 0, gaze = 0;

  double _between(double min, double max) =>
      min + (max - min) * _random.nextDouble();

  void update(
    double dt, {
    required bool speaking,
    required bool listening,
    required double yawDelta,
  }) {
    final turning = yawDelta.abs() > .12;
    if (_blinkAge < 0) {
      _blinkDelay -=
          dt *
          (speaking
              ? 1.3
              : listening
              ? .8
              : 1);
      if (_blinkDelay <= 0 || (turning && !_turning)) {
        _blinkAge = 0;
        _doubleBlink = _random.nextDouble() < .12;
      }
    }
    _turning = turning;
    if (_blinkAge >= 0) {
      _blinkAge += dt;
      blink = _blinkAt(_blinkAge);
      if (_doubleBlink) blink = math.max(blink, _blinkAt(_blinkAge - .42));
      if (_blinkAge >= (_doubleBlink ? .66 : .24)) {
        _blinkAge = -1;
        _blinkDelay = _between(2.2, 5.5);
      }
    }
    _gazeDelay -= dt;
    if (_gazeDelay <= 0) {
      _gazeDelay = _between(.8, 2.4);
      _gazeDuration = _between(.025, .04);
      _gazeAge = 0;
      _gazeFrom = gaze;
      _gazeTo = _between(-.03, .03);
    }
    _gazeAge += dt;
    final t = (_gazeAge / _gazeDuration).clamp(0.0, 1.0);
    gaze = _gazeFrom + (_gazeTo - _gazeFrom) * t * t * (3 - 2 * t);
  }

  double _blinkAt(double t) => switch (t) {
    < 0 || >= .24 => 0,
    < .07 => t / .07,
    <= .10 => 1,
    _ => (.24 - t) / .14,
  };
}
