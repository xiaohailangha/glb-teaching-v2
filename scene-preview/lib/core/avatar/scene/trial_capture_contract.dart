import 'dart:typed_data';

/// Device health is independent of signal amplitude. Quiet is healthy input.
abstract interface class TrialCaptureHealth {
  bool get captureHealthy;
  Future<void> resumeCaptureDevice();
}

abstract interface class TrialNeuralVad {
  Future<void> start();
  void add(Uint8List pcm, int generation);
  void reset(int generation);
  void protectThrough(int generation, int endSample);
  void rearm(int generation, int capturedBoundarySamples, String reason);
  Future<void> dispose();
}

typedef NeuralFrame = void Function(
  Uint8List pcm,
  double probability,
  int generation, [
  int? capturedEndSamples,
]);

abstract interface class TrialSpeechTransport {
  bool get connected;
  void invalidate();
  Future<void> connect();
  void control(Map<String, dynamic> message);
  void pcm(Uint8List bytes);
  Future<void> dispose();
}
