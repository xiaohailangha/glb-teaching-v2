typedef TrialOrientationSample = ({double beta, double gamma, int angle});

abstract interface class TrialOrientationSensor {
  bool get supported;
  Future<bool> requestPermission();
  void Function() listen(void Function(TrialOrientationSample) onSample);
}
