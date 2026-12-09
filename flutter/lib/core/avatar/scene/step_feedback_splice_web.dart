import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'step_playback_contract.dart';

({web.AudioBuffer buffer, double nameSeconds, double bodyStart})
spliceStepFeedbackBuffers(
  web.AudioContext context,
  web.AudioBuffer address,
  web.AudioBuffer body,
) {
  final rate = body.sampleRate;
  if (address.sampleRate != rate) throw StateError('反馈声音采样率不同');
  final gap = (stepAddressGapSeconds * rate).round();
  final bodyFrame = address.length + gap;
  final channelCount = math.max(
    address.numberOfChannels,
    body.numberOfChannels,
  );
  final buffer = context.createBuffer(
    channelCount,
    bodyFrame + body.length,
    rate,
  );
  for (var channel = 0; channel < channelCount; channel++) {
    buffer.copyToChannel(
      address.getChannelData(channel % address.numberOfChannels),
      channel,
    );
    buffer.copyToChannel(
      body.getChannelData(channel % body.numberOfChannels),
      channel,
      bodyFrame,
    );
  }
  return (
    buffer: buffer,
    nameSeconds: address.length / rate,
    bodyStart: bodyFrame / rate,
  );
}
