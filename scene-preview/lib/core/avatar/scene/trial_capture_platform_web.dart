import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;
import 'package:record/record.dart';

import 'trial_capture_contract.dart';

AudioRecorder createTrialRecorder() => _TrialWebRecorder();

/// Trial-only PCM adapter. Ownership starts immediately after getUserMedia,
/// before Worklet initialization, so every failed or cancelled startup cleans
/// the actual stream as well as its context. Formal record_web is unchanged.
class _TrialWebRecorder implements AudioRecorder, TrialCaptureHealth {
  static _TrialWebRecorder? _owner;
  static Future<void> _handoff = Future<void>.value();
  web.MediaStream? _stream;
  web.AudioContext? _context;
  web.MediaStreamAudioSourceNode? _source;
  web.AudioWorkletNode? _worklet;
  StreamController<Uint8List>? _pcm;
  int _epoch = 0;
  bool _closed = false;

  @override
  bool get captureHealthy =>
      !_closed &&
      _context?.state == 'running' &&
      _stream?.getAudioTracks().toDart.any(
            (track) =>
                track.readyState == 'live' && !track.muted && track.enabled,
          ) ==
          true;

  @override
  Future<bool> hasPermission({bool request = true}) async => !_closed;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) {
    final result = Completer<Stream<Uint8List>>();
    _handoff = _handoff.catchError((Object _) {}).then((_) async {
      try {
        if (_closed) throw StateError('麦克风已结束');
        await _owner?.cancel();
        _owner = this;
        result.complete(await _start(config));
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  Future<Stream<Uint8List>> _start(RecordConfig config) async {
    final epoch = ++_epoch;
    final output = _pcm = StreamController<Uint8List>.broadcast();
    try {
      final streamFuture = web.window.navigator.mediaDevices
          .getUserMedia(
            web.MediaStreamConstraints(
              audio: {
                'echoCancellation': config.echoCancel,
                'noiseSuppression': config.noiseSuppress,
                'autoGainControl': config.autoGain,
                'channelCount': 1,
                'sampleRate': 16000,
              }.jsify()!,
            ),
          )
          .toDart
          .then((stream) {
            if (_closed || epoch != _epoch) {
              for (final track in stream.getTracks().toDart) {
                track.stop();
              }
              throw StateError('本次收音已取消');
            }
            // A permission result arriving after our deadline must still have
            // a resource owner and be stopped by the stale-epoch branch.
            _stream = stream;
            return stream;
          });
      final stream = await streamFuture.timeout(const Duration(seconds: 12));
      // A cancelled permission dialog may resolve long after navigation.
      if (_closed || epoch != _epoch) {
        for (final track in stream.getTracks().toDart) track.stop();
        throw StateError('本次收音已取消');
      }
      _stream = stream;
      final context = _context = web.AudioContext();
      _source = context.createMediaStreamSource(stream);
      await context.audioWorklet
          .addModule(
            Uri.base
                .resolve(
                  'assets/packages/record_web/assets/js/record.worklet.js',
                )
                .toString(),
          )
          .toDart
          .timeout(const Duration(seconds: 8));
      if (_closed || epoch != _epoch) throw StateError('本次收音已取消');
      final worklet = _worklet = web.AudioWorkletNode(
        context,
        'recorder.worklet',
        web.AudioWorkletNodeOptions(
          parameterData:
              {
                    'numChannels': 1,
                    'sampleRate': 16000,
                    'streamBufferSize': 1024,
                  }.jsify()!
                  as JSObject,
        ),
      );
      worklet.port.onmessage = ((web.MessageEvent event) {
        if (_closed || epoch != _epoch || output.isClosed) return;
        final samples = (event.data as JSInt16Array).toDart;
        output.add(
          Uint8List.fromList(
            samples.buffer.asUint8List(
              samples.offsetInBytes,
              samples.lengthInBytes,
            ),
          ),
        );
      }).toJS;
      worklet.onprocessorerror = ((web.Event _) {
        if (!_closed && epoch == _epoch && !output.isClosed)
          output.addError(StateError('麦克风处理已中断，请重试'));
      }).toJS;
      for (final track in stream.getAudioTracks().toDart) {
        track.onended = ((web.Event _) {
          if (!_closed && epoch == _epoch && !output.isClosed)
            output.addError(StateError('麦克风轨道已结束，请重试'));
        }).toJS;
      }
      _source!.connect(worklet);
      worklet.connect(context.destination);
      await context.resume().toDart.timeout(const Duration(seconds: 2));
      if (_closed || epoch != _epoch) throw StateError('本次收音已取消');
      return output.stream;
    } catch (_) {
      if (epoch == _epoch) await cancel();
      rethrow;
    }
  }

  @override
  Future<void> resumeCaptureDevice() async {
    final context = _context;
    if (context == null || context.state == 'closed')
      throw StateError('麦克风已暂停');
    await context.resume().toDart.timeout(const Duration(seconds: 2));
  }

  @override
  Future<void> cancel() async {
    _epoch++;
    final stream = _stream, context = _context, output = _pcm;
    _stream = null;
    _context = null;
    _pcm = null;
    _worklet?.port.close();
    _worklet?.disconnect();
    _worklet = null;
    _source?.disconnect();
    _source = null;
    if (stream != null)
      for (final track in stream.getTracks().toDart) track.stop();
    if (context != null && context.state != 'closed') {
      try {
        await context.close().toDart;
      } catch (_) {}
    }
    if (output != null && !output.isClosed) unawaited(output.close());
    if (identical(_owner, this)) _owner = null;
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    await cancel();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('独立试课录音只支持 PCM 流和释放');
}

extension type _VadEvent(JSObject _) implements JSObject {
  external String get type;
  external JSArrayBuffer? get pcm;
  external double? get probability;
  external int? get generation;
  external int? get capturedEndSamples;
  external String? get message;
}

TrialNeuralVad createTrialVad(NeuralFrame frame, void Function(String) error) =>
    _WorkerVad(frame, error);

class _WorkerVad implements TrialNeuralVad {
  _WorkerVad(this.frame, this.error);
  final NeuralFrame frame;
  final void Function(String) error;
  web.Worker? _worker;
  Completer<void>? _ready;
  bool _closed = false;
  @override
  Future<void> start() {
    if (_closed) return Future.error(StateError('人声检测已结束'));
    if (_ready != null) return _ready!.future;
    final ready = _ready = Completer<void>();
    const key = String.fromEnvironment('SNOW_TRIAL_VAD_ASSET_KEY');
    final url = Uri.base.resolve(
      'trial-vad/${key.isEmpty ? '' : '$key/'}neural-vad-worker.js',
    );
    final worker = _worker = web.Worker(url.toString().toJS);
    worker.onmessage = ((web.MessageEvent event) {
      if (_closed) return;
      final data = _VadEvent(event.data as JSObject);
      if (data.type == 'ready') {
        if (!ready.isCompleted) ready.complete();
      } else if (data.type == 'frame' && data.pcm != null) {
        frame(
          data.pcm!.toDart.asUint8List(),
          data.probability ?? 0,
          data.generation ?? -1,
          data.capturedEndSamples,
        );
      } else if (data.type == 'error') {
        final message = data.message ?? '人声检测暂时中断，请重试';
        if (!ready.isCompleted) ready.completeError(StateError(message));
        error(message);
      }
    }).toJS;
    worker.onerror = ((web.Event event) {
      if (_closed) return;
      if (!ready.isCompleted) ready.completeError(StateError('人声检测未能准备好，请重试'));
      error('人声检测未能准备好，请重试');
    }).toJS;
    return ready.future.timeout(const Duration(seconds: 120));
  }

  @override
  void add(Uint8List pcm, int generation) {
    if (!_closed)
      _worker?.postMessage(
        {
          'type': 'pcm',
          'pcm': pcm.toJS,
          'generation': generation,
          'capturedEndMs': DateTime.now().millisecondsSinceEpoch,
        }.jsify(),
      );
  }

  @override
  void reset(int generation) {
    if (!_closed)
      _worker?.postMessage({'type': 'reset', 'generation': generation}.jsify());
  }

  @override
  void protectThrough(int generation, int endSample) {
    if (!_closed)
      _worker?.postMessage(
        {
          'type': 'protect',
          'generation': generation,
          'untilSample': endSample,
        }.jsify(),
      );
  }

  @override
  void rearm(int generation, int capturedBoundarySamples, String reason) {
    if (!_closed)
      _worker?.postMessage(
        {
          'type': 'rearm',
          'generation': generation,
          'atSample': capturedBoundarySamples,
          'reason': reason,
        }.jsify(),
      );
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    final ready = _ready;
    if (ready != null && !ready.isCompleted)
      ready.completeError(StateError('人声检测已结束'));
    _worker?.terminate();
    _worker = null;
  }
}

TrialSpeechTransport createTrialTransport(
  Uri endpoint,
  void Function(Map<String, dynamic>) event,
  void Function(String) error,
) => _WebSocketSpeech(endpoint, event, error);

class _WebSocketSpeech implements TrialSpeechTransport {
  _WebSocketSpeech(this.endpoint, this.event, this.error);
  final Uri endpoint;
  final void Function(Map<String, dynamic>) event;
  final void Function(String) error;
  web.WebSocket? _socket;
  Future<void>? _connection;
  Completer<void>? _pendingReady;
  bool _closed = false;
  String? _terminalMessage;
  bool _applicationReady = false;
  @override
  bool get connected =>
      !_closed &&
      _applicationReady &&
      _socket?.readyState == web.WebSocket.OPEN;
  @override
  void invalidate() {
    final previous = _socket;
    _socket = null;
    _applicationReady = false;
    final ready = _pendingReady;
    if (ready != null && !ready.isCompleted)
      ready.completeError(StateError('实时收音连接已重置'));
    previous?.close();
  }

  @override
  Future<void> connect() {
    if (_closed) return Future.error(StateError('实时收音已结束'));
    if (_terminalMessage != null)
      return Future.error(StateError(_terminalMessage!));
    if (connected) return Future<void>.value();
    return _connection ??= _open().whenComplete(() => _connection = null);
  }

  Future<void> _open() async {
    final ready = _pendingReady = Completer<void>();
    _applicationReady = false;
    final socket = _socket = web.WebSocket(endpoint.toString());
    bool current() => !_closed && identical(socket, _socket);
    void lost(String message) {
      if (!current()) return;
      _socket = null;
      _applicationReady = false;
      if (!ready.isCompleted) ready.completeError(StateError(message));
      socket.close();
      error(message);
    }

    socket.binaryType = 'arraybuffer';
    socket.onopen = ((web.Event _) {
      if (!current()) {
        socket.close();
        return;
      }
      // OPEN is a transport handshake, not evidence that the authenticated
      // classroom protocol has admitted this socket.
    }).toJS;
    socket.onmessage = ((web.MessageEvent message) {
      if (!current()) return;
      try {
        final payload = Map<String, dynamic>.from(
          jsonDecode((message.data as JSString).toDart) as Map,
        );
        if (payload['type'] == 'connected') {
          if (payload['sampleRate'] != 16000 ||
              payload['channels'] != 1 ||
              payload['format'] != 'pcm16le' ||
              (payload['protocols'] as List?)?.contains(2) != true) {
            lost('练习连接已更新，请刷新页面后重试');
            return;
          }
          _applicationReady = true;
          if (!ready.isCompleted) ready.complete();
        }
        event(payload);
      } catch (_) {
        lost('实时收音消息未能确认，请重试');
      }
    }).toJS;
    socket.onerror = ((web.Event _) {
      lost('实时收音暂时未连接，请重试');
    }).toJS;
    socket.onclose = ((web.CloseEvent close) {
      if (!current()) return;
      if (close.code == 4001 || close.code == 4401) {
        _terminalMessage = close.code == 4001
            ? trialConnectionReplacedMessage
            : trialLoginExpiredMessage;
      }
      lost(_terminalMessage ?? '实时收音连接中断，请重试');
    }).toJS;
    try {
      await ready.future.timeout(const Duration(seconds: 4));
    } catch (_) {
      if (identical(socket, _socket)) {
        _socket = null;
        _applicationReady = false;
      }
      socket.close();
      rethrow;
    } finally {
      if (identical(_pendingReady, ready)) _pendingReady = null;
    }
  }

  void _send(JSAny data) {
    final socket = _socket;
    if (!connected || socket == null) throw StateError('实时收音尚未连接');
    if (socket.bufferedAmount > 256 * 1024) throw StateError('网络暂时繁忙，请重试');
    socket.send(data);
  }

  @override
  void control(Map<String, dynamic> message) => _send(jsonEncode(message).toJS);
  @override
  void pcm(Uint8List bytes) => _send(bytes.toJS);
  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    invalidate();
  }
}
