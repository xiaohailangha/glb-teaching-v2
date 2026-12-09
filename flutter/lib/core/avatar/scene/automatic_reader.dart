import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import 'live_transcript.dart';
import 'speech_client.dart' show pcmToWav;

/// Local endpoint detector. No speech/no target means no upload.
class UtteranceGate {
  UtteranceGate({this.threshold = .018, this.preRollBytes = 6400});
  final double threshold;
  final int preRollBytes;
  BytesBuilder buffer = BytesBuilder(copy: false);
  Uint8List lead = Uint8List(0);
  int voiced = 0, quiet = 0, total = 0;
  int pauseBytes = 25600;
  void reset() {
    buffer = BytesBuilder(copy: false);
    lead = Uint8List(0);
    voiced = quiet = total = 0;
  }

  Uint8List? add(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    double sum = 0;
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final v = data.getInt16(i, Endian.little) / 32768;
      sum += v * v;
    }
    final speech =
        bytes.isNotEmpty && math.sqrt(sum / (bytes.length / 2)) > threshold;
    if (voiced == 0 && !speech) {
      final history = Uint8List.fromList([...lead, ...bytes]);
      lead = history.length <= preRollBytes
          ? history
          : Uint8List.sublistView(history, history.length - preRollBytes);
      return null;
    }
    if (voiced == 0) buffer.add(lead);
    buffer.add(bytes);
    total += bytes.length;
    if (speech) {
      voiced += bytes.length;
      quiet = 0;
    } else {
      quiet += bytes.length;
    }
    if ((voiced >= 3200 && quiet >= pauseBytes) || total >= 384000) {
      final out = buffer.takeBytes();
      final enough = voiced >= 3200;
      reset();
      return enough ? out : null;
    }
    if (quiet >= pauseBytes + 6400) reset();
    return null;
  }
}

class AutomaticReader {
  factory AutomaticReader.classroom(
    Uri Function(String) endpoint,
    void Function(String, String) onState, {
    void Function(double)? onSignal,
    void Function(String)? onTranscript,
    void Function(String)? onRecognized,
    Future<void> Function(Uint8List)? onUtterance,
    Future<void> Function(Uint8List, Future<String>)? onGuidedUtterance,
    bool Function()? acceptsFrame,
    void Function()? onSpeechStart,
  }) => AutomaticReader(
    endpoint,
    onState,
    (_, _) {},
    onSignal: onSignal,
    onTranscript: onTranscript,
    onRecognized: onRecognized,
    onUtterance: onUtterance,
    onGuidedUtterance: onGuidedUtterance,
    acceptsFrame: acceptsFrame,
    onSpeechStart: onSpeechStart,
    liveTranscriptPath: '/api/auth/learning/live-transcript',
    wordPauseMs: 350,
    sentencePauseMs: 650,
    utteranceGate: UtteranceGate(threshold: .010, preRollBytes: 12800),
  );

  AutomaticReader(
    this.endpoint,
    this.onState,
    this.onResult, {
    http.Client? httpClient,
    AudioRecorder? audioRecorder,
    this.onSignal,
    this.onTranscript,
    this.onRecognized,
    this.onUtterance,
    this.onGuidedUtterance,
    this.acceptsFrame,
    this.onSpeechStart,
    this.wordPauseMs = 800,
    this.sentencePauseMs = 1200,
    this.liveTranscription = true,
    this.liveTranscriptPath = '/api/speech/recognize',
    UtteranceGate? utteranceGate,
  }) : gate = utteranceGate ?? UtteranceGate(),
       _recorder = audioRecorder,
       client = httpClient ?? http.Client();
  final Uri Function(String) endpoint;
  final void Function(String, String) onState;
  final void Function(String, Map<String, dynamic>) onResult;
  final void Function(double)? onSignal;
  final void Function(String)? onTranscript;
  final void Function(String)? onRecognized;

  /// Account-backed courses may evaluate the same completed utterance on their
  /// evidence endpoint; microphone gating and live transcription stay shared.
  final Future<void> Function(Uint8List)? onUtterance;
  final Future<void> Function(Uint8List, Future<String>)? onGuidedUtterance;
  final bool Function()? acceptsFrame;
  final void Function()? onSpeechStart;
  LiveTranscript? live, finalizingLive;
  bool recognitionOnly = false;
  AudioRecorder? _recorder;
  AudioRecorder get recorder => _recorder ??= AudioRecorder();
  final UtteranceGate gate;
  final int wordPauseMs, sentencePauseMs;
  final bool liveTranscription;
  final String liveTranscriptPath;
  final http.Client client;
  StreamSubscription<Uint8List>? subscription;
  Timer? _firstFrameDeadline;
  bool enabled = false, playing = false, busy = false;
  String text = '', key = '';
  int generation = 0, requestGeneration = 0, captureGeneration = 0;
  int transcriptSerial = 0;
  bool _speechStarted = false;
  Uint8List _idleLead = Uint8List(0);
  Map<String, int> lastCaptureTimings = {};
  void target(String nextText, String nextKey, {bool recognizeOnly = false}) {
    recognitionOnly = recognizeOnly;
    gate.pauseBytes =
        (nextText.trim().contains(' ') ? sentencePauseMs : wordPauseMs) * 32;
    if (nextKey != key || nextText != text) {
      generation++;
      requestGeneration++;
      busy = false;
      live?.cancel();
      finalizingLive?.cancel();
      finalizingLive = null;
      live = null;
      gate.reset();
      _speechStarted = false;
      if (nextText.isEmpty || text.isNotEmpty) _idleLead = Uint8List(0);
    }
    text = nextText;
    key = nextKey;
  }

  /// A new listening turn may begin before the previous callback unwinds.
  /// Retire its cleanup so it cannot reset PCM already arriving for this turn.
  void resumeCapture() {
    requestGeneration++;
    // A final caption from the preceding answer can arrive after its oral
    // decision. It must not replace the new turn's transcript or feedback.
    transcriptSerial++;
    finalizingLive?.cancel();
    finalizingLive = null;
    busy = false;
    playing = false;
    gate.reset();
    if (text.isNotEmpty) gate.lead = _idleLead;
    _idleLead = Uint8List(0);
    _speechStarted = false;
  }

  Future<void> start() async {
    final stopping = stop();
    final token = captureGeneration;
    await stopping;
    if (token != captureGeneration) return;
    onState('starting', '请在浏览器中允许麦克风。');
    try {
      if (!await recorder.hasPermission()) throw StateError('请允许麦克风权限后再开启');
      if (token != captureGeneration) return;
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      if (token != captureGeneration) {
        await recorder.cancel();
        return;
      }
      enabled = true;
      subscription = stream.listen(
        (bytes) {
          if (!enabled || token != captureGeneration) return;
          if (bytes.isNotEmpty) {
            _firstFrameDeadline?.cancel();
            _firstFrameDeadline = null;
          }
          ingestPcm(bytes);
        },
        onError: (Object e) {
          if (token != captureGeneration) return;
          enabled = false;
          onState('error', '麦克风中断，请重新开启');
          unawaited(stop());
        },
      );
      if (onGuidedUtterance != null) {
        _firstFrameDeadline = Timer(const Duration(seconds: 2), () {
          if (!enabled || token != captureGeneration) return;
          onState('error', '麦克风还没有收到声音数据，点一下板书重试。');
          unawaited(stop());
        });
      }
      onState('listening', '自动跟读已开启；说完稍停即可收到反馈。');
    } catch (e) {
      onState('error', '麦克风未能开启，请在浏览器中允许麦克风后重试。');
      await stop();
    }
  }

  double? _lastSignal;
  void _signal(double value) {
    if (_lastSignal == value) return;
    _lastSignal = value;
    onSignal?.call(value);
  }

  void ingestPcm(Uint8List bytes) {
    if (!enabled || busy || text.isEmpty || playing) {
      if (enabled &&
          text.isEmpty &&
          onGuidedUtterance != null &&
          acceptsFrame?.call() != false) {
        const boundaryBytes = 3840;
        final length = (bytes.length + _idleLead.length).clamp(
          0,
          boundaryBytes,
        );
        final copied = bytes.length.clamp(0, length);
        final head = length - copied;
        final lead = Uint8List(length);
        lead.setRange(0, head, _idleLead, _idleLead.length - head);
        lead.setRange(head, length, bytes, bytes.length - copied);
        _idleLead = lead;
      }
      _signal(0);
      // Narration, review overviews and vocabulary have no capture work.
      // Do not scan every PCM sample or rebuild the board for unchanged zero.
      if (gate.total != 0 || gate.lead.isNotEmpty) gate.reset();
      live?.cancel();
      live = null;
      return;
    }
    if (acceptsFrame?.call() == false) return;
    final samples = ByteData.sublistView(bytes);
    double energy = 0;
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final v = samples.getInt16(i, Endian.little) / 32768;
      energy += v * v;
    }
    final rms = bytes.isEmpty ? 0.0 : math.sqrt(energy / (bytes.length / 2));
    // Keep this secondary cue still during playback, assessment and room noise.
    _signal(
      playing || busy || text.isEmpty || rms <= gate.threshold
          ? 0
          : ((rms - gate.threshold) * 6).clamp(0, 1),
    );

    // Hold brief impulses locally. The captured onset is sent once we have
    // enough speech, rather than opening a cloud session for a bump or click.
    final bufferedOnset = !_speechStarted && onSpeechStart != null;
    final pcm = gate.add(bytes);
    if (bufferedOnset && gate.voiced < 3200) return;
    if (bufferedOnset) {
      _speechStarted = true;
      onSpeechStart!();
    }
    if (liveTranscription &&
        onTranscript != null &&
        (pcm != null || gate.voiced > 0 || rms > gate.threshold)) {
      if (live == null) {
        final token = generation, serial = ++transcriptSerial;
        onTranscript?.call('');
        live = LiveTranscript(
          endpoint,
          (value) {
            if (enabled && generation == token && transcriptSerial == serial) {
              onTranscript?.call(value);
            }
          },
          path: liveTranscriptPath,
          language: onGuidedUtterance == null ? null : 'en',
          preferPush: onGuidedUtterance != null,
        );
      }
      live!.add(bufferedOnset ? gate.buffer.toBytes() : bytes);
    }
    if (pcm != null) {
      lastCaptureTimings = {
        'endpointWaitMs': gate.pauseBytes ~/ 32,
        'recordedMs': pcm.length ~/ 32,
      };
      unawaited(_assess(pcm));
    }
  }

  Future<void> _assess(Uint8List pcm) async {
    final token = generation, expectedKey = key, expectedText = text;
    final request = ++requestGeneration;
    busy = true;
    onState('processing', '正在分析刚才这句话…');
    final transcript = live;
    finalizingLive = transcript;
    live = null;
    final recognition = transcript?.finish();
    try {
      if (onGuidedUtterance != null) {
        if (!enabled || token != generation || expectedKey != key) return;
        await onGuidedUtterance!(
          pcmToWav(pcm),
          recognition ?? Future.value(''),
        );
        return;
      }
      if (recognitionOnly) {
        final heard = await recognition ?? '';
        if (enabled && token == generation) onRecognized?.call(heard);
        return;
      }
      if (onUtterance != null) {
        // The account endpoint performs authoritative recognition itself.
        // Live captions must never delay submission of the completed recording.
        if (recognition != null)
          unawaited(recognition.catchError((Object _) => ''));
        if (!enabled || token != generation || expectedKey != key) return;
        await onUtterance!(pcmToWav(pcm));
        return;
      }
      final response = await client
          .post(
            endpoint(
              '/api/speech/assess?text=${Uri.encodeComponent(expectedText)}',
            ),
            headers: {'Content-Type': 'audio/wav'},
            body: pcmToWav(pcm),
          )
          .timeout(const Duration(seconds: 30));
      if (!enabled || token != generation || expectedKey != key) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw StateError(data['error']?.toString() ?? '暂时无法分析');
      }
      // Recognition updates remain tied to this utterance, never to a later stage.
      if (recognition != null) await recognition;
      if (!enabled || token != generation) return;
      onResult(expectedText, data);
    } catch (e) {
      if (enabled && token == generation) onState('error', '这次没有取得可靠结果，请再试一次。');
    } finally {
      if (identical(finalizingLive, transcript)) {
        finalizingLive = null;
      }
      if (request == requestGeneration) {
        busy = false;
        gate.reset();
      }
    }
  }

  Future<void>? _stopping;
  Future<void> stop() {
    captureGeneration++;
    return _stopping ??= _stop().whenComplete(() => _stopping = null);
  }

  Future<void> _stop() async {
    enabled = false;
    _firstFrameDeadline?.cancel();
    _firstFrameDeadline = null;
    _signal(0);
    live?.cancel();
    finalizingLive?.cancel();
    finalizingLive = null;
    live = null;
    generation++;
    requestGeneration++;
    busy = false;
    gate.reset();
    _idleLead = Uint8List(0);
    final activeCapture = subscription;
    subscription = null;
    await activeCapture?.cancel();
    // A recorder waiting on browser permission has no active stream. Some
    // platforms queue cancel behind that unanswered permission request.
    // The generation check in start() retires its eventual result safely.
    if (activeCapture != null) await _recorder?.cancel();
  }

  Future<void> dispose() async {
    await stop();
    await _recorder?.dispose();
    client.close();
  }
}
