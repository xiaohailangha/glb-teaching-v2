import 'trial_orientation_sensor.dart';

TrialOrientationSensor createTrialOrientationSensor() => _UnavailableSensor();

class _UnavailableSensor implements TrialOrientationSensor {
  @override
  bool get supported => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  void Function() listen(void Function(TrialOrientationSample) onSample) =>
      () {};
}
