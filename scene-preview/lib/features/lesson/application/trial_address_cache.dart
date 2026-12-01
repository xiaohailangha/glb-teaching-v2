import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../auth/auth_api.dart';

/// Optional, account-scoped nickname sounds. Only the welcome/course-picker
/// caller may start downloads; selecting a lesson freezes its ready snapshot.
class TrialAddressCache {
  TrialAddressCache(this.api);
  final AuthApi api;
  final _packs = <String, Map<String, dynamic>>{};
  final _bytes = <String, Uint8List>{};
  final _pending = <String, Future<void>>{};
  bool _closed = false;
  static final _path = RegExp(
    r'^/api/auth/guided/address-audio/[a-f0-9]{64}/(?:opening|early|streak|recovery|closing)\.mp3$',
  );
  void remember(String id, Map<String, dynamic> pack) {
    if (_closed ||
        pack['schema'] != 'snow-speaks.step-address/1' ||
        pack['lessonId'] != id ||
        pack['clips'] is! Map)
      return;
    _packs[id] = pack;
  }

  List<Map> _descriptors(Map<String, dynamic> pack) => [
    for (final category in (pack['clips'] as Map).values)
      if (category is List)
        for (final clip in category)
          if (clip is Map && clip['audio'] is Map) clip['audio'] as Map,
  ];
  Map<String, dynamic>? ready(String id) {
    final pack = _packs[id];
    if (_closed || pack == null) return null;
    final descriptors = _descriptors(pack);
    if (descriptors.isEmpty ||
        descriptors.any((audio) => !_bytes.containsKey(audio['sha256'])))
      return null;
    return {
      'clips': pack['clips'],
      'bytes': <String, Uint8List>{
        for (final audio in descriptors)
          audio['sha256'] as String: _bytes[audio['sha256']]!,
      },
    };
  }

  Future<void> prefetch(String id, {required bool Function() mayLoad}) =>
      _pending[id] ??= _prefetch(id, mayLoad).whenComplete(() {
        _pending.remove(id);
      });
  Future<void> _prefetch(String id, bool Function() mayLoad) async {
    final pack = _packs[id];
    if (_closed || pack == null || !mayLoad()) return;
    final descriptors = _descriptors(pack);
    var next = 0;
    Future<void> worker() async {
      while (!_closed && mayLoad() && next < descriptors.length) {
        final audio = descriptors[next++];
        try {
          final hash = audio['sha256'];
          if (hash is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))
            return;
          if (_bytes.containsKey(hash)) continue;
          final size = audio['bytes'];
          if (size is! int || size <= 0 || size > 300000) return;
          final uri = api.origin.resolve(audio['url'] as String);
          if (uri.origin != api.origin.origin ||
              uri.userInfo.isNotEmpty ||
              uri.hasQuery ||
              uri.hasFragment ||
              !_path.hasMatch(uri.path))
            return;
          final response = await api.client
              .get(uri)
              .timeout(const Duration(seconds: 4));
          if (_closed) return;
          if (response.statusCode != 200 ||
              response.bodyBytes.length != size ||
              sha256.convert(response.bodyBytes).toString() != hash)
            return;
          _bytes[hash] = response.bodyBytes;
        } catch (_) {
          return;
        }
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
  }

  void dispose() {
    _closed = true;
    _packs.clear();
    _bytes.clear();
    _pending.clear();
  }
}
