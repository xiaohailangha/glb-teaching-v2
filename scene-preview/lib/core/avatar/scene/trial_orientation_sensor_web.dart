import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'trial_orientation_sensor.dart';

TrialOrientationSensor createTrialOrientationSensor() =>
    _WebOrientationSensor();

class _WebOrientationSensor implements TrialOrientationSensor {
  JSObject? get _eventType =>
      globalContext.getProperty<JSObject?>('DeviceMotionEvent'.toJS);

  @override
  bool get supported =>
      web.window.isSecureContext &&
      _eventType != null &&
      globalContext.hasProperty('ondevicemotion'.toJS).toDart;

  @override
  Future<bool> requestPermission() async {
    final type = _eventType;
    if (!supported || type == null) return false;
    if (!type.hasProperty('requestPermission'.toJS).toDart) return true;
    try {
      // Invoke synchronously in the switch gesture, before awaiting the result.
      final result = type.callMethod<JSPromise<JSString>>(
        'requestPermission'.toJS,
      );
      return (await result.toDart).toDart == 'granted';
    } catch (_) {
      return false;
    }
  }

  bool get _appleMotion {
    final navigator = web.window.navigator;
    final platform = navigator.platform;
    return platform == 'iPhone' ||
        platform == 'iPad' ||
        platform == 'iPod' ||
        (platform == 'MacIntel' && navigator.maxTouchPoints > 1);
  }

  int _screenAngle(bool apple) {
    final screen = web.window.screen;
    final orientation = screen.getProperty<JSObject?>('orientation'.toJS);
    final modern = orientation?.getProperty<JSNumber?>('angle'.toJS);
    final legacy = globalContext.getProperty<JSNumber?>('orientation'.toJS);
    return trialScreenAngle(
      screen: modern?.toDartInt,
      legacy: legacy?.toDartInt,
      apple: apple,
    );
  }

  @override
  void Function() listen(void Function(TrialGravitySample) onSample) {
    final apple = _appleMotion;
    // WebKit forwards Core Motion gravity (screen-up Z is negative).
    // Android exposes the accelerometer convention (screen-up Z is positive).
    // Normalize the whole vector once; its instantaneous Z cannot set polarity.
    final polarity = apple ? -1.0 : 1.0;
    double? lastTime;
    final callback = ((web.DeviceMotionEvent event) {
      final gravity = event.accelerationIncludingGravity;
      final x = gravity?.x, y = gravity?.y, z = gravity?.z;
      if (x == null ||
          y == null ||
          z == null ||
          !x.isFinite ||
          !y.isFinite ||
          !z.isFinite ||
          x * x + y * y + z * z < 1)
        return;
      final now = event.timeStamp;
      final seconds = lastTime == null || now <= lastTime!
          ? 1.0 / 60
          : ((now - lastTime!) / 1000).clamp(.001, .10);
      lastTime = now;
      onSample((
        x: x * polarity,
        y: y * polarity,
        z: z * polarity,
        angle: _screenAngle(apple),
        seconds: seconds,
      ));
    }).toJS;
    web.window.addEventListener('devicemotion', callback);
    return () => web.window.removeEventListener('devicemotion', callback);
  }
}
