import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'trial_orientation_sensor.dart';

TrialOrientationSensor createTrialOrientationSensor() =>
    _WebOrientationSensor();

class _WebOrientationSensor implements TrialOrientationSensor {
  JSObject? get _eventType =>
      globalContext.getProperty<JSObject?>('DeviceOrientationEvent'.toJS);

  @override
  bool get supported =>
      web.window.isSecureContext &&
      _eventType != null &&
      globalContext.hasProperty('ondeviceorientation'.toJS).toDart;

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

  int _screenAngle() {
    final screen = web.window.screen;
    final orientation = screen.getProperty<JSObject?>('orientation'.toJS);
    final angle =
        orientation?.getProperty<JSNumber?>('angle'.toJS) ??
        globalContext.getProperty<JSNumber?>('orientation'.toJS);
    return angle?.toDartInt ?? 0;
  }

  @override
  void Function() listen(void Function(TrialOrientationSample) onSample) {
    final callback = ((web.DeviceOrientationEvent event) {
      final beta = event.beta, gamma = event.gamma;
      if (beta != null && gamma != null && beta.isFinite && gamma.isFinite) {
        onSample((beta: beta, gamma: gamma, angle: _screenAngle()));
      }
    }).toJS;
    web.window.addEventListener('deviceorientation', callback);
    return () => web.window.removeEventListener('deviceorientation', callback);
  }
}
