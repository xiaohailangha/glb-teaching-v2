import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:web/web.dart' as web;

Future<bool> stepAudioHashMatches(Uint8List bytes, String expected) async {
  try {
    final buffer = await web.window.crypto.subtle
        .digest('SHA-256'.toJS, bytes.toJS)
        .toDart;
    return Digest(Uint8List.view((buffer as JSArrayBuffer).toDart))
            .toString() ==
        expected;
  } catch (_) {
    // Insecure development contexts may not expose SubtleCrypto.
    return sha256.convert(bytes).toString() == expected;
  }
}

Future<Uint8List> cachedStepAudio(
  Uri url,
  Future<bool> Function(Uint8List) verified,
  Future<Uint8List> Function() download,
) async {
  web.Cache? cache;
  final key = url.toString().toJS;
  try {
    cache = await web.window.caches.open('snow-step-trial-feedback-v1').toDart;
    final hit = await cache.match(key).toDart;
    if (hit != null) {
      final bytes = Uint8List.view((await hit.arrayBuffer().toDart).toDart);
      if (await verified(bytes)) return bytes;
    }
  } catch (_) {
    // A private browser session may deny CacheStorage.
  }
  final bytes = await download();
  if (!await verified(bytes)) {
    throw const FormatException('Asset integrity check failed');
  }
  if (cache != null) {
    unawaited(
      cache
          .put(key, web.Response(bytes.toJS))
          .toDart
          .then<void>((_) {})
          .catchError((Object _) {}),
    );
  }
  return bytes;
}
