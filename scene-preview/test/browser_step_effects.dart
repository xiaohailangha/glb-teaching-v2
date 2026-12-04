import 'dart:async';
import 'dart:convert';

import 'package:snow_speaks/core/avatar/scene/step_audio_web.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';
import 'package:snow_speaks/features/lesson/application/step_asset_reader.dart';
import 'package:snow_speaks/features/lesson/application/step_haptics.dart';
import 'package:snow_speaks/features/lesson/application/step_player.dart';
import 'package:snow_speaks/features/lesson/application/trial_feedback_bank.dart';
import 'package:web/web.dart' as web;

Future<void> main() async {
  final reader = RemoteStepAssetReader(Uri.base.resolve('/trial-media/'));
  final bank = TrialFeedbackBank(reader);
  final preloader = StepAudioPlayer();
  final player = StepAudioPlayer();
  final audibility = <bool>[];
  final listener = player.playbackStateStream.listen(audibility.add);
  final rows = <Map<String, dynamic>>[];
  try {
    await player.unlockFromGesture();
    final missing = Stopwatch()..start();
    await player.playEffect(StepEffect.pass);
    await Future<void>.delayed(Duration.zero);
    if (audibility.isNotEmpty) throw StateError('Cold effect produced sound');
    final missingMs = missing.elapsedMilliseconds;
    final index =
        jsonDecode(utf8.decode(await reader.read('index.json'))) as Map;
    await bank.load(index['feedbackPools'] as Map);
    await StepPlayer.warmEffects(preloader, bank);
    await preloader.dispose();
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
      final resolvedAt = web.window.performance.now();
      await Future<void>.delayed(Duration.zero);
      if (audibility.length != 2 || !audibility.first || audibility.last) {
        throw StateError('An effect opened more than one audibility window');
      }
      rows.add({
        'effect': effect.name,
        'elapsedMs': clock.elapsedMilliseconds,
        'resolvedAt': resolvedAt,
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
    final cancelMs = clock.elapsedMilliseconds;
    if (audibility.length != 2 || !audibility.first || audibility.last) {
      throw StateError('Cancelled effect was left audible');
    }
    player.usePlaybackSession();
    player.restoreAudioSession();
    final haptics = createStepHaptics();
    web.document.documentElement!.setAttribute('data-effect', 'haptics');
    for (final effect in StepEffect.values) {
      await haptics.play(effect);
    }
    final vibration = haptics.play(StepEffect.celebrate);
    haptics.cancel();
    await vibration;
    web.document.documentElement!.setAttribute('data-effect', 'unsupported');
    final unavailable = Stopwatch()..start();
    await haptics.play(StepEffect.micReady);
    web.document.body!.textContent = jsonEncode({
      'passed': true,
      'effects': rows,
      'cancelMs': cancelMs,
      'missingBufferSkippedMs': missingMs,
      'unsupportedHapticsMs': unavailable.elapsedMilliseconds,
      'cancelAudibility': audibility,
    });
  } catch (error) {
    web.document.body!.textContent = jsonEncode({
      'passed': false,
      'error': error.toString(),
    });
  } finally {
    await preloader.dispose();
    bank.dispose();
    reader.dispose();
    await listener.cancel();
    await player.dispose();
  }
}
