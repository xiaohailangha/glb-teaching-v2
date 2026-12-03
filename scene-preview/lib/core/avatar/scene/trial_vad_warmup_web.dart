import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<void>? _warming;

/// Prime only immutable local inference files while the existing full model
/// loads. This never opens the microphone or changes model/render resources.
Future<void> warmTrialVadResources() => _warming ??= () async {
  const key = String.fromEnvironment('SNOW_TRIAL_VAD_ASSET_KEY');
  final base = Uri.base.resolve('trial-vad/${key.isEmpty ? '' : '$key/'}');
  await Future.wait([
    for (final name in [
      'ort.wasm.min.js',
      'ort-wasm-simd-threaded.mjs',
      'ort-wasm-simd-threaded.wasm',
      'silero_vad.onnx',
    ])
      () async {
        try {
          final response = await web.window
              .fetch(base.resolve(name).toString().toJS)
              .toDart
              .timeout(const Duration(seconds: 75));
          final body = response.body;
          if (!response.ok || body == null) return;
          // Fill the HTTP cache without allocating a full copy of each file in
          // the page while the avatar and the audio pipeline are preparing.
          final reader = web.ReadableStreamDefaultReader(body);
          try {
            while (!(await reader.read().toDart.timeout(
              const Duration(seconds: 75),
            )).done) {}
          } finally {
            reader.releaseLock();
          }
        } catch (_) {
          /* Actual worker startup provides the retryable error. */
        }
      }(),
  ]);
}();
