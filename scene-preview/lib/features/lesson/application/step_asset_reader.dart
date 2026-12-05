import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'step_audio_byte_cache.dart';

/// Both sources use the same catalog-relative names and integrity metadata.
abstract class StepAssetReader {
  Future<Uint8List> read(String relativePath);
  void dispose() {}

  Future<Uint8List> verifiedFeedback(Map descriptor) => verified(descriptor);

  Future<Uint8List> verified(Map descriptor, {String pathKey = 'url'}) async {
    final path = descriptor[pathKey] as String, hash = descriptor['sha256'];
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch('$hash')) {
      throw const FormatException('Invalid asset fingerprint');
    }
    final bytes = await read(path);
    if (!_matches(bytes, descriptor)) {
      throw const FormatException('Asset integrity check failed');
    }
    return bytes;
  }

  bool _matches(Uint8List bytes, Map descriptor) =>
      bytes.length == descriptor['bytes'] &&
      sha256.convert(bytes).toString() == descriptor['sha256'];
}

class RemoteStepAssetReader extends StepAssetReader {
  RemoteStepAssetReader(this.root, {http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;
  final Uri root;
  final http.Client _client;
  final bool _ownsClient;

  @override
  Future<Uint8List> verifiedFeedback(Map descriptor) {
    final hash = descriptor['sha256'];
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch('$hash') ||
        descriptor['url'] != 'media/$hash.mp3') {
      throw const FormatException('Invalid cached feedback name');
    }
    return cachedStepAudio(
      root.resolve(descriptor['url'] as String),
      (bytes) async =>
          bytes.length == descriptor['bytes'] &&
          await stepAudioHashMatches(bytes, hash as String),
      () => read(descriptor['url'] as String),
    );
  }

  @override
  Future<Uint8List> read(String relativePath) async {
    final url = root.resolve(relativePath);
    if (url.origin != root.origin ||
        !url.path.startsWith(root.path) ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      throw const FormatException('Invalid trial asset URL');
    }
    final result = await _client.get(url).timeout(const Duration(seconds: 12));
    if (result.statusCode != 200) throw StateError('试课资料暂时未能加载');
    return result.bodyBytes;
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
  }
}

class BundledStepAssetReader extends StepAssetReader {
  BundledStepAssetReader(this.prefix, {AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;
  final String prefix;
  final AssetBundle _bundle;

  @override
  Future<Uint8List> read(String relativePath) async {
    if (!RegExp(r'^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$')
            .hasMatch(relativePath) ||
        relativePath.split('/').any((part) => part == '.' || part == '..')) {
      throw const FormatException('Invalid bundled trial asset');
    }
    final data = await _bundle.load('$prefix/$relativePath');
    return Uint8List.sublistView(data);
  }
}
