import 'trial_capture_contract.dart';

import 'package:record/record.dart';

AudioRecorder createTrialRecorder() => AudioRecorder();

TrialNeuralVad createTrialVad(NeuralFrame frame, void Function(String) error) =>
    throw UnsupportedError('独立试课的神经收音需在 Web 测试入口开启');

TrialSpeechTransport createTrialTransport(
  Uri endpoint,
  void Function(Map<String, dynamic>) event,
  void Function(String) error,
) => throw UnsupportedError('独立试课的实时连接需在 Web 测试入口开启');
