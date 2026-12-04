import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List> cachedStepAudio(
  Uri url,
  bool Function(Uint8List) verified,
  Future<Uint8List> Function() download,
) async {
  web.Cache? cache;
  final key = url.toString().toJS;
  try {
    cache = await web.window.caches.open('snow-step-trial-feedback-v1').toDart;
    final hit = await cache.match(key).toDart;
    if (hit != null) {
      final bytes = Uint8List.view((await hit.arrayBuffer().toDart).toDart);
      if (verified(bytes)) return bytes;
    }
  } catch (_) {
    // A private browser session may deny CacheStorage.
  }
  final bytes = await download();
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
