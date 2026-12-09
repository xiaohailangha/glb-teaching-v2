import 'dart:typed_data';

const trialConnectionReplacedMessage = '课堂已在另一个页面开启，请返回该页面';
const trialLoginExpiredMessage = '登录已过期，请重新登录';

/// Device health is independent of signal amplitude. Quiet is healthy input.
abstract interface class TrialCaptureHealth {
  bool get captureHealthy;
  Future<void> resumeCaptureDevice();
}

/// An opaque server receipt identifies PCM already received over the socket.
/// The client never supplies audio, a hash or a transcript as grading evidence.
class TrialCaptureReceipt {
  TrialCaptureReceipt.fromJson(Map<String, dynamic> value)
    : captureId = value['captureId'] as String,
      sessionId = value['sessionId'] as String,
      serverTurnId = value['serverTurnId'] as String,
      lessonVersion = value['lessonVersion'] as String,
      bytes = value['bytes'] as int,
      pcmSha256 = value['pcmSha256'] as String,
      asrStatus = value['asrStatus'] as String {
    if (value['protocol'] != 2 ||
        ![
          captureId,
          sessionId,
          serverTurnId,
        ].every((id) => RegExp(r'^[a-f0-9]{48}$').hasMatch(id)) ||
        ![
          lessonVersion,
          pcmSha256,
        ].every((hash) => RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) ||
        bytes < 0 ||
        bytes > 640000 ||
        bytes.isOdd ||
        !const ['final', 'partial', 'failed'].contains(asrStatus)) {
      throw StateError('本次收音凭据未能确认，请重新说一次');
    }
  }
  final String captureId,
      sessionId,
      serverTurnId,
      lessonVersion,
      pcmSha256,
      asrStatus;
  final int bytes;
  Map<String, dynamic> toJson() => {
    'protocol': 2,
    'captureId': captureId,
    'sessionId': sessionId,
    'serverTurnId': serverTurnId,
    'lessonVersion': lessonVersion,
    'bytes': bytes,
    'pcmSha256': pcmSha256,
    'asrStatus': asrStatus,
  };
}

class TrialUtterance {
  TrialUtterance({
    required this.receipt,
    required this.transcript,
    required this.lessonId,
    required this.stepId,
    required this.answerGeneration,
    required this.target,
    required Map<String, int> timings,
    this.readLocalPcm,
    this.meanMicLevel = 0,
  }) : timings = Map.unmodifiable(timings);
  final Future<TrialCaptureReceipt> receipt;

  /// Display-only text; the HTTP judge obtains authoritative ASR from receipt.
  final Future<String> transcript;
  final String lessonId, stepId, target;
  final int answerGeneration;
  final Map<String, int> timings;
  final Uint8List? Function()? readLocalPcm;
  final double meanMicLevel;
}

abstract interface class TrialNeuralVad {
  Future<void> start();
  void add(Uint8List pcm, int generation);
  void reset(int generation);
  void protectThrough(int generation, int endSample);
  void rearm(int generation, int capturedBoundarySamples, String reason);
  Future<void> dispose();
}

/// The page can retire a browser Worker ahead of the capture lifecycle.
abstract interface class TrialNeuralVadHealth {
  bool get hasActiveLease;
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
