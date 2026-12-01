import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:web/web.dart' as web;

extension type _StepNavigator(JSObject _) implements JSObject {
  external _StepAudioSession? get audioSession;
}

extension type _StepAudioSession(JSObject _) implements JSObject {
  external String get type;
  external set type(String value);
}

/// One playback context per course. Downloads and decoding finish before play.
/// A new lightweight source node reuses a decoded buffer on every navigation.
class StepAudioPlayer {
  final web.AudioContext _context = web.AudioContext();
  final _buffers = <String, web.AudioBuffer>{};
  final _decoding = <String, Future<void>>{};
  final _states = StreamController<ProcessingState>.broadcast();
  web.AudioBufferSourceNode? _source;
  JSFunction? _ended;
  String? _selected, _previousSessionType;
  double _offset = 0, _startedAt = 0;
  int _generation = 0;
  bool _playing = false, _closed = false;

  Future<void> prepareMedia(Uint8List bytes, String hash) =>
      _decoding.putIfAbsent(hash, () async {
        try {
          final buffer = await _context
              .decodeAudioData(Uint8List.fromList(bytes).buffer.toJS)
              .toDart;
          if (_closed) throw StateError('课程声音已释放');
          _buffers[hash] = buffer;
        } catch (_) {
          _decoding.remove(hash);
          rethrow;
        }
      });

  Future<void> unlockFromGesture() async {
    if (_closed) return;
    await _context.resume().toDart;
  }

  Future<void> setVerifiedMedia(Uint8List bytes, String hash) async {
    if (_closed || !_buffers.containsKey(hash)) {
      throw StateError('本课声音尚未准备完成');
    }
    await pause();
    _selected = hash;
    _offset = 0;
  }

  Duration get position => Duration(
    microseconds:
        ((_playing ? _context.currentTime - _startedAt : _offset) * 1000000)
            .round(),
  );
  Stream<ProcessingState> get processingStateStream => _states.stream;

  Future<void> seek(Duration position) async {
    await pause();
    final length = _buffers[_selected]?.duration ?? 0;
    _offset = (position.inMicroseconds / 1000000).clamp(0, length).toDouble();
  }

  Future<void> play() async {
    if (_closed) return;
    final generation = ++_generation;
    await _context.resume().toDart;
    if (_closed || generation != _generation) return;
    final buffer = _buffers[_selected];
    if (buffer == null) throw StateError('本课声音尚未准备完成');
    final source = _context.createBufferSource()..buffer = buffer;
    source.connect(_context.destination);
    _source = source;
    _startedAt = _context.currentTime - _offset;
    _playing = true;
    final ended = ((web.Event _) {
      if (_closed || generation != _generation || !identical(source, _source))
        return;
      _offset = buffer.duration;
      _playing = false;
      source.disconnect();
      _source = null;
      _states.add(ProcessingState.completed);
    }).toJS;
    _ended = ended;
    source.addEventListener('ended', ended);
    source.start(0, _offset);
  }

  Future<void> pause() async {
    if (_playing)
      _offset = (_context.currentTime - _startedAt)
          .clamp(0, _buffers[_selected]?.duration ?? double.infinity)
          .toDouble();
    _playing = false;
    ++_generation;
    final source = _source;
    _source = null;
    if (source != null) {
      if (_ended != null) source.removeEventListener('ended', _ended!);
      try {
        source.stop();
      } catch (_) {}
      source.disconnect();
    }
    _ended = null;
  }

  void useDuplexSession() {
    if (_previousSessionType != null) return;
    try {
      final session = _StepNavigator(web.window.navigator).audioSession;
      if (session == null) return;
      _previousSessionType = session.type;
      session.type = 'play-and-record';
    } catch (_) {}
  }

  void restoreAudioSession() {
    final previous = _previousSessionType;
    _previousSessionType = null;
    if (previous == null) return;
    try {
      final session = _StepNavigator(web.window.navigator).audioSession;
      if (session?.type == 'play-and-record') session!.type = previous;
    } catch (_) {}
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    await pause();
    restoreAudioSession();
    _buffers.clear();
    _decoding.clear();
    await _context.close().toDart;
    await _states.close();
  }
}
