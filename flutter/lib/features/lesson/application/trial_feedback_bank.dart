import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/avatar/scene/step_playback_contract.dart';
import 'step_asset_reader.dart';
import 'trial_feedback_deck.dart';

class TrialFeedbackBank {
  TrialFeedbackBank(this.reader);
  final StepAssetReader reader;
  static const romanticCategory = 'romanticAtmosphere';
  static const warmCategories = [
    'opening',
    'correct',
    'wordCorrection',
    'unclear',
  ];
  static const coreCategories = [
    ...warmCategories,
    'uncertain',
    'openFirstRetry',
  ];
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
    romanticCategory,
  ];
  TrialFeedbackDeck? deck;
  Map<StepEffect, Map> effects = const {};
  Future<void>? _loading;
  bool _closed = false;
  final _reads = <String, Future<Uint8List>>{};
  final _lazyPools = <String, Map>{};
  final _categoryLoads = <String, Future<void>>{};
  Future<void>? _coreWarm;

  Future<void> load(Map descriptor) =>
      _loading ??= _load(descriptor).catchError((Object error) {
        _loading = null;
        throw error;
      });

  Future<void> _load(Map descriptor) async {
    final data = await reader.verified(descriptor, pathKey: 'path');
    final value = jsonDecode(utf8.decode(data)) as Map;
    final pools = Map<String, dynamic>.from(value['pools'] as Map);
    final compact = value['schema'] == 'snow-speaks.step-feedback-pools/2';
    if (compact) {
      final lazy = value['lazyPools'] as Map;
      final optional = lazy.containsKey(romanticCategory) ? 0 : 1;
      if (pools.length != coreCategories.length ||
          !coreCategories.every(pools.containsKey) ||
          lazy.length != categories.length - coreCategories.length - optional) {
        throw const FormatException('Invalid compact feedback pools');
      }
      for (final category in categories.where(
        (name) => !coreCategories.contains(name),
      )) {
        final descriptor = lazy[category];
        if (category == romanticCategory && !lazy.containsKey(category))
          continue;
        if (descriptor is! Map ||
            descriptor['path'] != 'pools/$category.json') {
          throw const FormatException('Invalid feedback shard');
        }
        _lazyPools[category] = descriptor;
      }
      for (final category in coreCategories) {
        pools[category] = _unpack(pools[category]);
      }
    } else if (value['schema'] != 'snow-speaks.step-feedback-pools/1' ||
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
                romanticCategory,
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
  }

  static List<Map<String, dynamic>> _unpack(Object? encoded) => [
    for (final entry in encoded as List)
      _expand(Map<String, dynamic>.from(entry as Map)),
  ];

  static Map<String, dynamic> _expand(Map<String, dynamic> clip) {
    final cues = clip['visemes'] as List;
    if (cues.length < 4 || cues.length.isOdd) {
      throw const FormatException('Invalid compact visemes');
    }
    clip['visemes'] = [
      for (var i = 0; i < cues.length; i += 2)
        {'time': cues[i] as num, 'id': cues[i + 1] as int},
    ];
    return clip;
  }

  /// Null means the category is already usable or absent in the old catalog.
  /// Failed reads leave it eligible for the next real trigger.
  Future<void>? ensureCategory(String category) {
    if (_closed || !categories.contains(category)) return null;
    if (deck == null) {
      return _loading
          ?.then((_) => ensureCategory(category))
          .catchError((Object _) {});
    }
    final descriptor = _lazyPools[category];
    if (descriptor == null) return null;
    return _categoryLoads.putIfAbsent(category, () async {
      try {
        final bytes = await reader.verified(descriptor, pathKey: 'path');
        if (_closed) return;
        final shard = jsonDecode(utf8.decode(bytes)) as Map;
        if (shard['schema'] != 'snow-speaks.step-feedback-category/1' ||
            shard['category'] != category) {
          throw const FormatException('Invalid feedback shard contents');
        }
        deck!.addClips(category, _unpack(shard['clips']));
        _lazyPools.remove(category);
      } catch (_) {
        // An unavailable optional category can fall back and retry later.
      } finally {
        _categoryLoads.remove(category);
      }
    });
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

  /// Once per page. The queue remains the same one playback consumes.
  Future<void> warmCore(Future<void> Function(Map audio) prepare) async {
    if (_closed || deck == null) return;
    await (_coreWarm ??= _warmBrowserCache(prepare));
  }

  Future<void> _warmBrowserCache(
    Future<void> Function(Map audio) prepare,
  ) async {
    final audio = [
      for (final category in warmCategories)
        for (final clip in deck!.upcoming(category, 2)) clip['audio'] as Map,
    ];
    for (final clip in audio) {
      if (_closed) return;
      try {
        await prepare(clip);
      } catch (_) {
        // Playback can verify and decode the selected clip on demand.
      }
    }
  }

  void dispose() {
    _closed = true;
  }
}
