import 'dart:async';
import 'dart:convert';

import 'package:snow_speaks/core/avatar/scene/step_audio_web.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';
import 'package:web/web.dart' as web;

Future<void> main() async {
  final player = StepAudioPlayer();
  final audibility = <bool>[];
  final listener = player.playbackStateStream.listen(audibility.add);
  final rows = <Map<String, dynamic>>[];
  try {
    await player.unlockFromGesture();
    player.useDuplexSession();
    player.usePlaybackSession();
    player.useDuplexSession();
    for (final effect in StepEffect.values) {
      if (effect == StepEffect.complete) player.usePlaybackSession();
      if (effect == StepEffect.micReady) player.useDuplexSession();
      web.document.documentElement!.setAttribute('data-effect', effect.name);
      audibility.clear();
      final clock = Stopwatch()..start();
      await player.playEffect(effect);
      await Future<void>.delayed(Duration.zero);
      if (audibility.length != 2 || !audibility.first || audibility.last) {
        throw StateError('An effect opened more than one audibility window');
      }
      rows.add({
        'effect': effect.name,
        'elapsedMs': clock.elapsedMilliseconds,
        'audibility': [...audibility],
      });
    }
    web.document.documentElement!.setAttribute('data-effect', 'cancelled');
    audibility.clear();
    final cancelled = player.playEffect(StepEffect.complete);
    await Future<void>.delayed(const Duration(milliseconds: 32));
    final clock = Stopwatch()..start();
    player.cancelEffects();
    await cancelled;
    await Future<void>.delayed(Duration.zero);
    if (audibility.length != 2 || !audibility.first || audibility.last) {
      throw StateError('Cancelled effect was left audible');
    }
    player.usePlaybackSession();
    player.restoreAudioSession();
    web.document.body!.textContent = jsonEncode({
      'passed': true,
      'effects': rows,
      'cancelMs': clock.elapsedMilliseconds,
      'cancelAudibility': audibility,
    });
  } catch (error) {
    web.document.body!.textContent = jsonEncode({
      'passed': false,
      'error': error.toString(),
    });
  } finally {
    await listener.cancel();
    await player.dispose();
  }
}
