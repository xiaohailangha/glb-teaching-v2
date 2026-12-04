import 'dart:math';

class TrialFeedbackChoice {
  TrialFeedbackChoice._(this.clip, this._commit);
  final Map<String, dynamic> clip;
  final bool Function() _commit;
  bool _consumed = false;
  bool commit() {
    if (_consumed) return false;
    _consumed = true;
    return _commit();
  }
}

/// A shuffled bag uses every cached recording before refilling. The next bag
/// never starts with the voice just heard, even across lesson retries.
class TrialFeedbackDeck {
  TrialFeedbackDeck(Map<String, dynamic> pools, {Random? random})
    : _pools = pools,
      _random = random ?? Random();
  final Map<String, dynamic> _pools;
  final Random _random;
  final _bags = <String, List<Map<String, dynamic>>>{};
  final _last = <String, String>{};
  final _versions = <String, int>{};

  List<Map<String, dynamic>> upcoming(String category, int count) {
    reserve(category);
    return (_bags[category] ?? const <Map<String, dynamic>>[]).reversed
        .take(count)
        .toList();
  }

  /// Append newly available recordings without discarding unheard choices.
  void addClips(String category, List<Map<String, dynamic>> clips) {
    final existing =
        (_pools[category] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final keys = existing.map(_key).toSet();
    final additions = clips.where((clip) => keys.add(_key(clip))).toList()
      ..shuffle(_random);
    if (additions.isEmpty) return;
    _pools[category] = [...existing, ...additions];
    _bags[category]?.insertAll(0, additions);
  }

  /// Reserve without consuming an unheard voice. Playback commits the choice
  /// only once the actual audio clock has advanced for the current clip.
  TrialFeedbackChoice? reserve(String category) {
    final values = _pools[category];
    if (values is! List || values.isEmpty) return null;
    var bag = _bags[category];
    if (bag == null || bag.isEmpty) {
      bag = values.whereType<Map>().map(Map<String, dynamic>.from).toList()
        ..shuffle(_random);
      if (bag.isEmpty) return null;
      if (bag.length > 1 && _key(bag.last) == _last[category]) {
        final other = bag.indexWhere((clip) => _key(clip) != _last[category]);
        if (other >= 0) {
          final swap = bag[other];
          bag[other] = bag.last;
          bag[bag.length - 1] = swap;
        }
      }
      _bags[category] = bag;
    }
    final chosenBag = bag;
    final clip = chosenBag.last, version = _versions[category] ?? 0;
    return TrialFeedbackChoice._(clip, () {
      if ((_versions[category] ?? 0) != version ||
          chosenBag.isEmpty ||
          !identical(chosenBag.last, clip))
        return false;
      chosenBag.removeLast();
      _versions[category] = version + 1;
      _last[category] = _key(clip);
      return true;
    });
  }

  Map<String, dynamic>? next(String category) {
    final choice = reserve(category);
    choice?.commit();
    return choice?.clip;
  }

  Map<String, dynamic>? openHint(String? key) {
    final hints = _pools['openHints'];
    final clip = hints is Map ? hints[key] : null;
    return clip is Map ? Map<String, dynamic>.from(clip) : null;
  }

  String _key(Map<String, dynamic> clip) =>
      (clip['audio']?['sha256'] ?? clip['id'] ?? clip['speech']?['text'] ?? '')
          .toString();
}
