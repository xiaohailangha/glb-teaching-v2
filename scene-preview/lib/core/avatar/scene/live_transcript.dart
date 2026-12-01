import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Streams actual PCM while speaking; text is only supplied by ASR.
class LiveTranscript {
  LiveTranscript(
    this.endpoint,
    this.onText, {
    http.Client? httpClient,
    this.path = '/api/speech/recognize',
    this.language,
    this.pollInterval = const Duration(milliseconds: 200),
    this.preferPush = false,
  }) : client = httpClient ?? http.Client() {
    queue = _start();
  }
  final Uri Function(String) endpoint;
  final void Function(String) onText;
  final http.Client client;
  final String path;
  final String? language;
  final Duration pollInterval;
  final bool preferPush;
  Timer? pollTimer;
  StreamSubscription<String>? updates;
  http.Client? updatesClient;
  bool polling = false, pumping = false, ending = false;
  int revision = -1;
  late Future<void> queue;
  final buffer = BytesBuilder(copy: false);
  String id = '', text = '';
  bool cancelled = false, failed = false;
  Uri url(String action) => endpoint(
    '$path?live=$action&id=$id'
    '${action == 'start' && language != null ? '&language=$language' : ''}',
  );
  Future<void> _start() async {
    try {
      final r = await client
          .post(url('start'))
          .timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) throw StateError('live unavailable');
      final started = jsonDecode(r.body) as Map;
      id = started['id'] as String;
      if (cancelled) {
        await _close();
      } else {
        if (preferPush && started['push'] == true) {
          unawaited(_watch());
        } else {
          _startPolling();
        }
      }
    } catch (_) {
      failed = true;
    }
  }

  void _startPolling() {
    if (cancelled || failed || ending) return;
    pollTimer ??= Timer.periodic(pollInterval, (_) => unawaited(_poll()));
  }

  Future<void> _watch() async {
    final channel = updatesClient = http.Client();
    try {
      final response = await channel
          .send(http.Request('POST', url('events')))
          .timeout(const Duration(seconds: 3));
      if (cancelled || ending) return;
      if (response.statusCode != 200) throw StateError('Push unavailable');
      updates = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .where((line) => line.isNotEmpty)
          .listen(
            _accept,
            onDone: _startPolling,
            onError: (Object _) {
              _startPolling();
            },
          );
    } catch (_) {
      _startPolling();
    }
  }

  void _stopUpdates() {
    pollTimer?.cancel();
    unawaited(updates?.cancel());
    updatesClient?.close();
    updatesClient = null;
  }

  void add(Uint8List bytes) {
    if (cancelled || failed) return;
    buffer.add(bytes);
    if (buffer.length >= 6400) _flush();
  }

  void _flush() {
    if (buffer.isEmpty || pumping) return;
    pumping = true;
    queue = queue.then((_) async {
      try {
        while (!cancelled && !failed && buffer.isNotEmpty) {
          final pending = buffer.takeBytes();
          final count = pending.length.clamp(0, 32000);
          final bytes = Uint8List.sublistView(pending, 0, count);
          if (count < pending.length)
            buffer.add(Uint8List.sublistView(pending, count));
          final r = await client
              .post(
                url('chunk'),
                headers: {'Content-Type': 'application/octet-stream'},
                body: bytes,
              )
              .timeout(const Duration(seconds: 6));
          if (r.statusCode != 200) throw StateError('live unavailable');
          _accept(r.body);
        }
      } catch (_) {
        failed = true;
      } finally {
        pumping = false;
      }
    });
  }

  Future<void> _poll() async {
    if (polling || cancelled || failed || ending || id.isEmpty) return;
    polling = true;
    try {
      final r = await client
          .post(url('poll'))
          .timeout(const Duration(seconds: 3));
      if (r.statusCode == 200 && !ending) _accept(r.body);
    } catch (_) {
      // A transient poll failure must not discard the audio upload or final text.
    } finally {
      polling = false;
    }
  }

  void _accept(String body) {
    final data = jsonDecode(body) as Map;
    final nextRevision = data['revision'] as int?;
    if (nextRevision != null && nextRevision < revision) return;
    if (nextRevision != null) revision = nextRevision;
    if (data['error'] != null) failed = true;
    if (!cancelled && data['text'] is String && data['text'] != text) {
      text = data['text'] as String;
      onText(text);
    }
  }

  Future<String> finish() async {
    _flush();
    await queue;
    ending = true;
    _stopUpdates();
    var completed = false;
    if (!cancelled && !failed) {
      try {
        final r = await client
            .post(url('end'))
            .timeout(const Duration(seconds: 8));
        if (r.statusCode == 200) {
          _accept(r.body);
          completed = true;
        }
      } catch (_) {
        failed = true;
      }
    }
    if (!completed) await _close();
    client.close();
    return text;
  }

  Future<void> _close() async {
    if (id.isEmpty) return;
    try {
      await client.post(url('cancel')).timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  void cancel() {
    cancelled = true;
    _stopUpdates();
    buffer.clear();
    unawaited(
      queue.then((_) async {
        await _close();
        client.close();
      }),
    );
  }
}
