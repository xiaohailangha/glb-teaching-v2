import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import '../../app_origin.dart';
import 'asset_cache.dart';
import 'phonetic_pack_revision.dart';

typedef ReadPhoneticCache = Future<Uint8List?> Function(String key);
typedef WritePhoneticCache = Future<void> Function(String key, Uint8List bytes);

/// Packaged UK human recordings, verified and retained for offline playback.
/// No Cambridge URL or speech service is contacted by this player.
class LocalPhoneticReferences {
  LocalPhoneticReferences({
    AssetBundle? bundle,
    ReadPhoneticCache? readCache,
    WritePhoneticCache? writeCache,
  }) : bundle = bundle ?? rootBundle,
       readCache = readCache ?? readAssetPart,
       writeCache = writeCache ?? writeAssetPart;

  static final instance = LocalPhoneticReferences();
  final AssetBundle bundle;
  final ReadPhoneticCache readCache;
  final WritePhoneticCache writeCache;
  final _audio = <String, Uint8List>{};
  final _assets = <String, Map<String, dynamic>>{};
  Future<Map<String, dynamic>>? _index;
  Future<void>? _preloading;

  Future<Uint8List> _bytes(String file, String hash, [int? size]) async {
    final key = applicationOrigin
        .resolve('/scene/phonetic-cache/$phoneticPackRevision/$file')
        .toString();
    bool valid(Uint8List? bytes) =>
        bytes != null &&
        (size == null || bytes.length == size) &&
        sha256.convert(bytes).toString() == hash;
    Uint8List? bytes;
    try {
      bytes = await readCache(key);
    } catch (_) {}
    if (!valid(bytes)) {
      final data = await bundle.load('assets/phonetics/$file');
      bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      if (!valid(bytes)) throw StateError('本地音标文件校验失败');
      try {
        await writeCache(key, bytes);
      } catch (_) {}
    }
    return bytes!;
  }

  Future<Map<String, dynamic>> _manifest() => _index ??= () async {
    final bytes = await _bytes('index.json', phoneticPackRevision);
    final index = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (index['schema'] != 'snow-speaks.phonetic-reference/1' ||
        index['generation'] != 'cambridge-uk-human-20261111' ||
        index['playbackEnabled'] != true) {
      throw StateError('本地音标资料无效');
    }
    return index;
  }();

  Future<Map<String, dynamic>> asset(String symbol) async {
    if (_assets.containsKey(symbol)) return _assets[symbol]!;
    final index = await _manifest();
    final id = (index['symbols'] as Map)[symbol];
    final raw = (index['assets'] as Map)[id];
    if (raw is! Map) throw StateError('当前音标暂无独立录音');
    final entry = Map<String, dynamic>.from(raw);
    final file = entry['file'] as String;
    if (!RegExp(r'^phoneme_[a-z]+\.wav$').hasMatch(file)) {
      throw StateError('本地音标文件无效');
    }
    final bytes = _audio[file] ??= await _bytes(
      file,
      entry['sha256'] as String,
      entry['size'] as int,
    );
    return _assets[symbol] = Map<String, dynamic>.unmodifiable({
      'kind': 'phonetic-reference',
      'voice': 'phonetic-reference',
      'id': id,
      'symbol': symbol,
      'referenceRevision': phoneticPackRevision,
      'sha256': entry['sha256'],
      'size': entry['size'],
      'cues': entry['cues'],
      'inlineAudio': base64Encode(bytes),
    });
  }

  Future<void> preload() => _preloading ??= () async {
    final index = await _manifest();
    final symbols = (index['symbols'] as Map).keys.cast<String>().toList();
    for (var i = 0; i < symbols.length; i += 4) {
      await Future.wait(symbols.skip(i).take(4).map(asset));
    }
  }().whenComplete(() => _preloading = null);
}
