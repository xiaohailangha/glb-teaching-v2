import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/avatar/scene/step_playback_contract.dart';
import 'step_asset_reader.dart';
import 'trial_feedback_deck.dart';

class TrialFeedbackBank {
  TrialFeedbackBank(this.reader);
  final StepAssetReader reader;
  static const categories = [
    'opening',
    'correct',
    'wordCorrection',
    'unclear',
    'uncertain',
    'openFirstRetry',
    'openReference',
    'openDemo',
    'deferred',
    'closing',
    'idleNudge',
    'snowEasterEgg',
    'leoPoke',
    'comfortEasterEgg',
    'reunionGreeting',
    'comebackVictory',
    'softVoiceEncourage',
    'confidentPraise',
    'snowAmbientChat',
    'wishEasterEgg',
    'cheersEasterEgg',
    'streakFivePraise',
    'morningGreeting',
    'lateNightGreeting',
    'closingPerfect',
    'closingPersevere',
    'closingWarmNight',
  ];
  TrialFeedbackDeck? deck;
  Map<StepEffect, Map> effects = const {};
  Future<void>? _loading;
  bool _closed = false;
  final _reads = <String, Future<Uint8List>>{};
  final _cachePauses = <Timer, Completer<void>>{};

  Future<void> load(Map descriptor) => _loading ??= _load(descriptor);

  Future<void> _load(Map descriptor) async {
    final data = await reader.verified(descriptor, pathKey: 'path');
    final value = jsonDecode(utf8.decode(data)) as Map;
    final pools = Map<String, dynamic>.from(value['pools'] as Map);
    if (value['schema'] != 'snow-speaks.step-feedback-pools/1' ||
        categories
            .where(
              (category) => !const {
                'opening',
                'idleNudge',
                'snowEasterEgg',
                'leoPoke',
                'comfortEasterEgg',
                'reunionGreeting',
                'comebackVictory',
                'softVoiceEncourage',
                'confidentPraise',
                'snowAmbientChat',
                'wishEasterEgg',
                'cheersEasterEgg',
                'streakFivePraise',
                'morningGreeting',
                'lateNightGreeting',
                'closingPerfect',
                'closingPersevere',
                'closingWarmNight',
              }.contains(category),
            )
            .any((category) => pools[category] is! List)) {
      throw const FormatException('Invalid feedback pools');
    }
    if (_closed) return;
    final recordings = value['effects'];
    if (recordings is Map) {
      effects = Map.unmodifiable({
        for (final effect in StepEffect.values)
          if (recordings[effect.name] case final Map audio
              when audio['sha256'] is String)
            effect: Map.unmodifiable(audio),
      });
    }
    deck = TrialFeedbackDeck(pools);
    unawaited(_warmBrowserCache(pools));
  }

  Future<Uint8List> read(Map audio) {
    final hash = audio['sha256'] as String;
    return _reads.putIfAbsent(hash, () async {
      try {
        return await reader.verifiedFeedback(audio);
      } finally {
        _reads.remove(hash);
      }
    });
  }

  Future<void> _warmBrowserCache(Map<String, dynamic> pools) async {
    if (reader is BundledStepAssetReader) return;
    final audio = [
      for (final category in categories)
        for (final clip in pools[category] as List? ?? const [])
          clip['audio'] as Map,
    ];
    var next = 0;
    Future<void> worker() async {
      while (!_closed && next < audio.length) {
        try {
          await read(audio[next++]);
        } catch (_) {
          // Playback can fetch and verify the same clip on demand.
        }
        if (_closed) return;
        final paused = Completer<void>();
        final timer = Timer(const Duration(milliseconds: 25), paused.complete);
        _cachePauses[timer] = paused;
        await paused.future;
        _cachePauses.remove(timer);
      }
    }

    await Future.wait([worker(), worker()]);
  }

  void dispose() {
    _closed = true;
    for (final entry in _cachePauses.entries) {
      entry.key.cancel();
      if (!entry.value.isCompleted) entry.value.complete();
    }
    _cachePauses.clear();
  }
}
