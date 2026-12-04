import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<void>? _warming;
final _warmed = <String>{};
const _resources = [
  'ort.wasm.min.js',
  'ort.wasm-simd-threaded.mjs',
  'ort.wasm-simd-threaded.wasm',
  'silero_vad.onnx',
];

/// Read each stream directly into the browser cache while the avatar loads.
Future<void> warmTrialVadResources() => _warming ??= _warm().whenComplete(() {
  if (_warmed.length != _resources.length) _warming = null;
});

Future<void> _warm() async {
  const key = String.fromEnvironment('SNOW_TRIAL_VAD_ASSET_KEY');
  final base = Uri.base.resolve('trial-vad/${key.isEmpty ? '' : '$key/'}');
  await Future.wait([
    for (final name in _resources)
      if (!_warmed.contains(name)) _cache(base.resolve(name), name),
  ]);
}

Future<void> _cache(Uri url, String name) async {
  final abort = web.AbortController();
  final watchdog = Timer(const Duration(seconds: 30), () => abort.abort());
  try {
    final response = await web.window
        .fetch(url.toString().toJS, web.RequestInit(signal: abort.signal))
        .toDart;
    final body = response.body;
    if (!response.ok || response.status != 200 || body == null) return;
    final reader = web.ReadableStreamDefaultReader(body);
    try {
      while (!(await reader.read().toDart).done) {}
      _warmed.add(name);
    } finally {
      reader.releaseLock();
    }
  } catch (_) {
    // A later warmup can retry only the resources that did not finish.
  } finally {
    watchdog.cancel();
  }
}
