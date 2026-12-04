import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:snow_speaks/core/avatar/scene/step_audio_web.dart';
import 'package:snow_speaks/core/avatar/scene/step_feedback_splice_web.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';
import 'package:web/web.dart' as web;

void require(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<Uint8List> asset(String route) async {
  final result = await web.window.fetch(route.toJS).toDart;
  require(result.ok, 'Fixture media could not be loaded');
  return Uint8List.view((await result.arrayBuffer().toDart).toDart);
}

Future<void> main() async {
  final context = web.AudioContext(), player = StepAudioPlayer();
  final states = <bool>[];
  final listener = player.playbackStateStream.listen(states.add);
  try {
    final rate = context.sampleRate;
    final prefix = context.createBuffer(1, 150, rate);
    final body = context.createBuffer(2, 250, rate);
    prefix.getChannelData(0).toDart.fillRange(0, 150, .25);
    body.getChannelData(0).toDart.fillRange(0, 250, .5);
    body.getChannelData(1).toDart.fillRange(0, 250, -.375);
    final mixed = spliceStepFeedbackBuffers(context, prefix, body);
    final gap = (rate * .08).round(), endOfGap = 150 + gap;
    require(mixed.buffer.length == 150 + gap + 250, 'Wrong output length');
    for (var channel = 0; channel < 2; channel++) {
      final samples = mixed.buffer.getChannelData(channel).toDart;
      require(
        samples.take(150).every((value) => value == .25),
        'Name samples changed',
      );
      require(
        samples.skip(150).take(gap).every((value) => value == 0),
        'Gap is not silent',
      );
      final expected = channel == 0 ? .5 : -.375;
      require(
        samples.skip(endOfGap).every((value) => value == expected),
        'Body samples changed',
      );
    }
    require(
      (mixed.bodyStart - mixed.nameSeconds - .08).abs() <= 1 / rate,
      'Body is not sample-aligned to the 80 ms gap',
    );

    final parts = await Future.wait([
      asset('/fixture/name.mp3'),
      asset('/fixture/body.mp3'),
    ]);
    final missing = await player.setFeedbackMedia(
      'body',
      () async => parts[1],
      () => true,
      addressHash: 'name',
    );
    require(missing == null, 'Missing name must use the plain public clip');
    await player.prepareMedia(parts[0], 'name');
    require(player.hasPreparedAddress('name'), 'Name prefix did not warm');
    final armed = await player.setFeedbackMedia(
      'body',
      () async => parts[1],
      () => true,
      addressHash: 'name',
    );
    require(armed != null, 'Ready address failed to splice');
    final actual = armed!;
    require(
      (actual.bodyStart - actual.nameSeconds - .08).abs() <= 1 / rate,
      'Real MP3s have a gap other than 80 ms',
    );
    await player.unlockFromGesture();
    final clip = player.playBound('nickname-and-public-body', 1);
    require(await clip.started, 'Splice did not start');
    final result = await clip.done;
    require(
      result.outcome == StepPlaybackOutcome.completed,
      'Splice was interrupted',
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    require(
      states.length == 2 && states[0] && !states[1],
      'Playback audibility opened more than one window',
    );
    web.document.body!.textContent = jsonEncode({
      'passed': true,
      'sampleRate': rate,
      'gapFrames': gap,
      'gapMs': (actual.bodyStart - actual.nameSeconds) * 1000,
      'decodedNameSeconds': actual.nameSeconds,
      'mixedBodyStart': actual.bodyStart,
      'playedSeconds': player.position.inMicroseconds / 1000000,
      'states': states,
      'missingPrefixFallback': true,
    });
  } catch (error) {
    web.document.body!.textContent = jsonEncode({
      'passed': false,
      'error': error.toString(),
    });
  } finally {
    await listener.cancel();
    await player.dispose();
    await context.close().toDart;
  }
}
