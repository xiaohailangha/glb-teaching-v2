import 'course_resources.dart';

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:web/web.dart' as web;

extension type _AudioSessionNavigator(JSObject _) implements JSObject {
  external _PageAudioSession? get audioSession;
}

extension type _PageAudioSession(JSObject _) implements JSObject {
  external String get type;
  external set type(String value);
}

/// Keep one audio element for the whole lesson. Safari's gesture permission
/// belongs to that element, so stopping a session must not replace it.
class SpeechPlayer {
  Future<void> setVerifiedMedia(Uint8List bytes, String hash) async {
    final key = 'mp3:$hash';
    _assetBlobs.putIfAbsent(
      key,
      () => web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'audio/mpeg')),
      ),
    );
    final url = _assetBlobs[key]!;
    if (_audio.src == url) {
      _cancelSeek();
      ++_sourceGeneration;
      _audio.pause();
    } else {
      await setUrl(url);
    }
    while (_assetBlobs.length > 8) {
      final oldest = _assetBlobs.keys.firstWhere((entry) => entry != key);
      final url = _assetBlobs.remove(oldest)!;
      if (url.startsWith('blob:')) web.URL.revokeObjectURL(url);
    }
  }

  Future<void> setVerifiedBytes(Uint8List bytes, String hash) async {
    final key = 'verified:$hash';
    _assetBlobs.putIfAbsent(
      key,
      () => web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'audio/wav')),
      ),
    );
    await setUrl(_assetBlobs[key]!);
    // Keep the current source plus a bounded working set across course changes.
    while (_assetBlobs.length > 64) {
      final oldest = _assetBlobs.keys.firstWhere((k) => k != key);
      final url = _assetBlobs.remove(oldest)!;
      if (url.startsWith('blob:')) web.URL.revokeObjectURL(url);
    }
  }

  SpeechPlayer() {
    _audio
      ..preload = 'auto'
      ..src = _assetUrl('assets/bootstrap/silence.wav');
    _audio.addEventListener('ended', _onEnded);
    _audio.load();
  }

  final _audio = web.HTMLAudioElement();
  String? _previousSessionType;

  void useDuplexSession() {
    if (_previousSessionType != null) return;
    try {
      final session = _AudioSessionNavigator(web.window.navigator).audioSession;
      if (session == null) return;
      final previous = session.type;
      session.type = 'play-and-record';
      _previousSessionType = previous;
    } catch (_) {
      // Keep default playback on browsers that expose a read-only session.
    }
  }

  void restoreAudioSession() {
    final previous = _previousSessionType;
    if (previous == null) return;
    _previousSessionType = null;
    try {
      final session = _AudioSessionNavigator(web.window.navigator).audioSession;
      if (session?.type == 'play-and-record') session!.type = previous;
    } catch (_) {}
  }

  final _states = StreamController<ProcessingState>.broadcast();
  late final JSFunction _onEnded = ((web.Event _) {
    // Discard an ended event queued for a source that has been replaced.
    if (_audio.ended) _states.add(ProcessingState.completed);
  }).toJS;
  bool _unlocked = false;
  bool _disposed = false;
  int _sourceGeneration = 0;
  Completer<void>? _pendingSeek;
  JSFunction? _pendingSeekListener;
  void _cancelSeek() {
    final listener = _pendingSeekListener;
    if (listener != null)
      _audio.removeEventListener('loadedmetadata', listener);
    _pendingSeekListener = null;
    final pending = _pendingSeek;
    _pendingSeek = null;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  final _assetBlobs = <String, String>{};

  Future<void> preloadAssets(
    List<String> paths, {
    bool strict = false,
    void Function(int, int)? onProgress,
  }) async {
    var cursor = 0, completed = 0;
    Future<void> worker() async {
      while (cursor < paths.length) {
        final path = paths[cursor++];
        if (_disposed) return;
        try {
          if (!_assetBlobs.containsKey(path)) {
            final response = await web.window
                .fetch(_assetUrl(path).toJS)
                .toDart
                .timeout(const Duration(seconds: 30));
            if (!response.ok) throw StateError('Audio unavailable');
            final blob = await response.blob().toDart.timeout(
              const Duration(seconds: 30),
            );
            if (_disposed) return;
            _assetBlobs[path] = web.URL.createObjectURL(blob);
          }
        } catch (_) {
          if (strict) throw StateError('课程声音暂时未能准备完成，请重试');
        }
        completed++;
        onProgress?.call(completed, paths.length);
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));
  }

  Stream<ProcessingState> get processingStateStream => _states.stream;
  Duration get position => Duration(
    microseconds: (_audio.currentTime * Duration.microsecondsPerSecond).round(),
  );
  Duration? get duration => _audio.duration.isFinite
      ? Duration(
          microseconds: (_audio.duration * Duration.microsecondsPerSecond)
              .round(),
        )
      : null;

  String _assetUrl(String path) =>
      Uri.parse(web.document.baseURI).resolve('assets/$path').toString();

  /// Called synchronously from the original tap, before any network request.
  Future<void> unlockFromGesture() {
    if (_unlocked) return Future.value();
    // A new tap gets a new play promise, even if a previous tap was cancelled
    // before playback began. Reusing an aborted promise would reject it too.
    return _audio.play().toDart.then((_) {
      _unlocked = true;
    });
  }

  Future<void> setCourseAsset(String path) async {
    final generation = ++_sourceGeneration;
    if (!_assetBlobs.containsKey(path)) {
      final data = await CourseResources.instance.load(path);
      if (_disposed || generation != _sourceGeneration) return;
      _assetBlobs[path] = Uri.dataFromBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        mimeType: 'audio/wav',
      ).toString();
    }
    if (_disposed || generation != _sourceGeneration) return;
    await setUrl(_assetBlobs[path]!);
  }

  Future<void> setAsset(String path) =>
      setUrl(_assetBlobs[path] ?? _assetUrl(path));
  Future<void> setUrl(String url) async {
    _cancelSeek();
    ++_sourceGeneration;
    _audio.pause();
    _audio.src = url;
    _audio.load();
    // play() waits for buffering itself; leaving this synchronous keeps rapid
    // replacement ordered without a late load future resetting a newer clip.
  }

  Future<void> setSpeed(double rate) async {
    _audio.playbackRate = rate;
  }

  Future<void> play() async {
    await _audio.play().toDart;
  }

  Future<void> seek(Duration position) async {
    _cancelSeek();
    final generation = _sourceGeneration;
    if (_audio.readyState == 0) {
      final ready = Completer<void>();
      final listener = ((web.Event _) {
        if (!ready.isCompleted) ready.complete();
      }).toJS;
      _pendingSeek = ready;
      _pendingSeekListener = listener;
      _audio.addEventListener('loadedmetadata', listener);
      try {
        if (_audio.readyState == 0)
          await ready.future.timeout(const Duration(seconds: 10));
      } finally {
        _audio.removeEventListener('loadedmetadata', listener);
        if (identical(_pendingSeek, ready)) {
          _pendingSeek = null;
          _pendingSeekListener = null;
        }
      }
    }
    if (_disposed || generation != _sourceGeneration) return;
    _audio.currentTime = position.inMicroseconds / 1000000;
  }

  Future<void> pause() async {
    _audio.pause();
  }

  void cancelPendingSeek() {
    ++_sourceGeneration;
    _cancelSeek();
  }

  Future<void> stop() async {
    _cancelSeek();
    ++_sourceGeneration;
    _audio.pause();
    _audio.currentTime = 0;
  }

  Future<void> dispose() async {
    _cancelSeek();
    _disposed = true;
    ++_sourceGeneration;
    _audio.pause();
    _audio.removeEventListener('ended', _onEnded);
    _audio.removeAttribute('src');
    _audio.load();
    for (final url in _assetBlobs.values) {
      web.URL.revokeObjectURL(url);
    }
    _assetBlobs.clear();
    await _states.close();
  }
}
