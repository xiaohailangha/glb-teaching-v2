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
  external String? get detail;
  external String? get code;
}

TrialNeuralVad createTrialVad(NeuralFrame frame, void Function(String) error) =>
    _WorkerVad(frame, error);

class _WorkerVad implements TrialNeuralVad, TrialNeuralVadHealth {
  _WorkerVad(this.frame, this.error);
  final NeuralFrame frame;
  final void Function(String) error;
  static final _page = _PageVadWorker();
  Future<void>? _starting;
  int? _generation, _wireGeneration;
  bool _closed = false;

  @override
  bool get hasActiveLease => !_closed && _page.initializedFor(this);

  @override
  Future<void> start() {
    if (_closed) return Future.error(StateError('人声检测已结束'));
    return _starting ??= _page.acquire(this).whenComplete(() {
      _starting = null;
    });
  }

  void _send(int generation, Map<String, Object> message) {
    final wire = _wireGeneration;
    if (_closed || generation != _generation || wire == null) return;
    _page.send(this, {...message, 'generation': wire});
  }

  @override
  void add(Uint8List pcm, int generation) => _send(generation, {
    'type': 'pcm',
    'pcm': pcm.toJS,
    'capturedEndMs': DateTime.now().millisecondsSinceEpoch,
  });

  @override
  void reset(int generation) {
    if (_closed || !_page.owns(this)) return;
    _generation = generation;
    _wireGeneration = _page.nextGeneration();
    _send(generation, {'type': 'reset'});
  }

  @override
  void protectThrough(int generation, int endSample) =>
      _send(generation, {'type': 'protect', 'untilSample': endSample});

  @override
  void rearm(int generation, int capturedBoundarySamples, String reason) =>
      _send(generation, {
        'type': 'rearm',
        'atSample': capturedBoundarySamples,
        'reason': reason,
      });

  void _onFrame(_VadEvent data) {
    final pcm = data.pcm, generation = _generation;
    if (pcm == null || generation == null || _closed) return;
    frame(
      pcm.toDart.asUint8List(),
      data.probability ?? 0,
      generation,
      data.capturedEndSamples,
    );
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _page.release(this);
  }
}

class _VadInitializationError extends StateError {
  _VadInitializationError(super.message, {required this.outOfMemory});
  final bool outOfMemory;
}

/// The document owns the ONNX session. The current capture leases its buffers
/// and maps the reader's generation onto a page-wide generation on the wire.
class _PageVadWorker {
  _PageVadWorker() {
    final leaving = ((web.Event _) => _leavePage()).toJS;
    web.window.addEventListener('pagehide', leaving);
    web.window.addEventListener('beforeunload', leaving);
    web.window.addEventListener(
      'pageshow',
      ((web.Event _) {
        // BFCache may freeze the page before shutdown's message or timer runs.
        _closing?.terminate();
        _hidden = false;
      }).toJS,
    );
  }

  static const _startupFailure = '人声检测未能准备好，请重试';
  static const _cancelled = '本次人声检测已取消';

  web.Worker? _worker;
  _WorkerVad? _owner;
  Completer<void>? _ready;
  Future<void>? _starting;
  _VadWorkerShutdown? _closing;
  int _generation = 0, _pageEpoch = 0;
  bool _initialized = false, _hidden = false;

  bool owns(_WorkerVad owner) => identical(_owner, owner);
  bool initializedFor(_WorkerVad owner) => _initialized && owns(owner);
  int nextGeneration() => ++_generation;

  Future<void> acquire(_WorkerVad owner) async {
    if (_hidden) throw StateError(_cancelled);
    final previous = _owner;
    if (!owns(owner)) {
      _owner = owner;
      if (previous != null) {
        _resetIdle();
        previous.error(_cancelled);
      }
    }
    try {
      await _ensureStarted();
      if (owner._closed || !owns(owner) || _hidden) {
        throw StateError(_cancelled);
      }
    } catch (_) {
      release(owner);
      rethrow;
    }
  }

  void send(_WorkerVad owner, Map<String, Object> message) {
    if (owns(owner) && _initialized) _worker?.postMessage(message.jsify());
  }

  void release(_WorkerVad owner) {
    if (!owns(owner)) return;
    _owner = null;
    _resetIdle();
  }

  void _resetIdle() {
    if (!_initialized) return;
    _worker?.postMessage(
      {'type': 'reset', 'generation': nextGeneration()}.jsify(),
    );
  }

  Future<void> _ensureStarted() {
    if (_initialized) return Future<void>.value();
    final pending = _starting;
    if (pending != null) return pending;
    late final Future<void> task;
    task = _initialize(_pageEpoch).whenComplete(() {
      if (identical(_starting, task)) _starting = null;
    });
    return _starting = task;
  }

  Future<void> _initialize(int epoch) async {
    for (var attempt = 0; ; attempt++) {
      await _closing?.done;
      if (epoch != _pageEpoch || _hidden) throw StateError(_cancelled);
      try {
        await _launch();
        return;
      } catch (error) {
        if (epoch != _pageEpoch || _hidden) rethrow;
        final retiring = _retire();
        if (attempt != 0 ||
            error is! _VadInitializationError ||
            !error.outOfMemory) {
          await retiring;
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await retiring;
      }
    }
  }

  bool _isOutOfMemory(String text) {
    final error = text.toLowerCase();
    return error.contains('out of memory') ||
        error.contains('out-of-memory') ||
        error.contains('initialization-oom');
  }

  Future<void> _launch() async {
    const key = String.fromEnvironment('SNOW_TRIAL_VAD_ASSET_KEY');
    final directory = key.isEmpty ? 'trial-vad/' : 'trial-vad/$key/';
    final url = Uri.base.resolve('${directory}neural-vad-worker.js');
    final web.Worker worker;
    try {
      worker = _worker = web.Worker(url.toString().toJS);
    } catch (error) {
      throw _VadInitializationError(
        _startupFailure,
        outOfMemory: _isOutOfMemory(error.toString()),
      );
    }
    final ready = _ready = Completer<void>();
    worker.onmessage = ((web.MessageEvent event) {
      if (!identical(worker, _worker)) return;
      final data = _VadEvent(event.data as JSObject);
      final owner = _owner;
      final belongsToOwner =
          data.generation != null && data.generation == owner?._wireGeneration;
      switch (data.type) {
        case 'ready':
          if (ready.isCompleted) return;
          _initialized = true;
          ready.complete();
        case 'frame':
          if (belongsToOwner) owner?._onFrame(data);
        case 'error':
          final message = data.message ?? _startupFailure;
          if (!ready.isCompleted) {
            ready.completeError(
              _VadInitializationError(
                message,
                outOfMemory:
                    data.code == 'oom' ||
                    _isOutOfMemory(data.code ?? '') ||
                    _isOutOfMemory(data.detail ?? message),
              ),
            );
          } else if (_initialized && belongsToOwner) {
            unawaited(_retire());
            owner?.error(message);
          }
      }
    }).toJS;
    worker.onerror = ((web.ErrorEvent event) {
      if (!identical(worker, _worker)) return;
      if (!ready.isCompleted) {
        ready.completeError(
          _VadInitializationError(
            _startupFailure,
            outOfMemory: _isOutOfMemory(event.message),
          ),
        );
      } else if (_initialized) {
        unawaited(_retire());
        _owner?.error(_startupFailure);
      }
    }).toJS;
    try {
      await ready.future.timeout(const Duration(seconds: 120));
    } on TimeoutException {
      throw StateError(_startupFailure);
    }
  }

  void _leavePage() {
    if (_hidden) return;
    _hidden = true;
    _pageEpoch++;
    _starting = null;
    _owner = null;
    unawaited(_retire());
  }

  Future<void> _retire() async {
    final worker = _worker, ready = _ready;
    _worker = null;
    _ready = null;
    _initialized = false;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(StateError(_cancelled));
    }
    if (worker == null) return;
    final closing = _closing = _VadWorkerShutdown(worker);
    await closing.done;
    if (identical(_closing, closing)) _closing = null;
  }
}

class _VadWorkerShutdown {
  _VadWorkerShutdown(this._worker) {
    _worker.onmessage = ((web.MessageEvent event) {
      if (_VadEvent(event.data as JSObject).type == 'disposed') terminate();
    }).toJS;
    _worker.onerror = ((web.ErrorEvent _) => terminate()).toJS;
    _deadline = Timer(const Duration(milliseconds: 120), terminate);
    try {
      _worker.postMessage({'type': 'dispose'}.jsify());
    } catch (_) {
      terminate();
    }
  }

  final web.Worker _worker;
  final _done = Completer<void>();
  Future<void> get done => _done.future;
  Timer? _deadline;

  void terminate() {
    if (_done.isCompleted) return;
    _deadline?.cancel();
    _worker.onmessage = null;
    _worker.onerror = null;
    _worker.terminate();
    _done.complete();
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
