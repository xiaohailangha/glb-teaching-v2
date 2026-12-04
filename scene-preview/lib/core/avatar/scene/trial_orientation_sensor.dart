typedef TrialGravitySample = ({
  double x,
  double y,
  double z,
  int angle,
  double seconds,
});

int trialScreenAngle({int? screen, int? legacy, bool apple = false}) {
  // Apple's original ScreenOrientation and window.orientation used opposite
  // landscape conventions on some Safari releases. The legacy mobile value
  // identifies the physical side on those devices.
  final source = (apple ? legacy ?? screen : screen ?? legacy) ?? 0;
  return (source % 360 + 360) % 360;
}

abstract interface class TrialOrientationSensor {
  bool get supported;
  Future<bool> requestPermission();
  void Function() listen(void Function(TrialGravitySample) onSample);
}
