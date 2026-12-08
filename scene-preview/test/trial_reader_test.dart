import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:snow_speaks/core/avatar/scene/trial_capture_contract.dart';
import 'package:snow_speaks/core/avatar/scene/trial_reader.dart';

String hex(String value, [int count = 48]) => List.filled(count, value).join();

class Recorder implements AudioRecorder {
  int starts = 0, stops = 0, disposals = 0;
  final stream = StreamController<Uint8List>.broadcast();
  @override
  Future<bool> hasPermission({bool request = true}) async => true;
  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    starts++;
    return stream.stream;
  }

  @override
  Future<void> cancel() async {
    stops++;
  }

  @override
  Future<void> dispose() async {
    disposals++;
    await stream.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Vad implements TrialNeuralVad {
  Vad(this.frame, this.clock, this.error);
  final NeuralFrame frame;
  final DateTime Function() clock;
  final void Function(String) error;
  int sampleCursor = 0;
  bool deferFrames = false;
  int serial = 0;
  double probability = .9;
  @override
  Future<void> start() async {}
  @override
  void reset(int generation) {
    serial = generation;
    sampleCursor = 0;
  }

  @override
  void protectThrough(int generation, int endSample) {}
  final rearms = <String>[];
  @override
  void rearm(int generation, int capturedBoundarySamples, String reason) {
    rearms.add(reason);
  }

  @override
  void add(Uint8List pcm, int generation) {
    sampleCursor += pcm.length ~/ 2;
    if (!deferFrames) frame(pcm, probability, generation, sampleCursor);
  }

  void emit(int marker, double probability) {
    clock();
    sampleCursor += 512;
    frame(
      Uint8List(1024)..fillRange(0, 1024, marker),
      probability,
      serial,
      sampleCursor,
    );
  }

  @override
  Future<void> dispose() async {}
}

class Transport implements TrialSpeechTransport {
  Transport(this.event, this.error);
  final void Function(Map<String, dynamic>) event;
  final void Function(String) error;
  @override
  bool connected = false;
  int failedConnects = 0;
  bool readyOnStart = true;
  bool sendSealedReceipt = true;
  @override
  void invalidate() {
    connected = false;
  }

  final controls = <Map<String, dynamic>>[], packets = <Uint8List>[];
  final writes = <Map<String, dynamic>>[];
  int connects = 0, disposes = 0;
  @override
  Future<void> connect() async {
    connects++;
    if (failedConnects > 0) {
      failedConnects--;
      throw StateError('test network offline');
    }
    connected = true;
  }

  Map<String, dynamic> get identity => {
    'generation': controls.lastWhere((m) => m['type'] == 'start')['generation'],
    'turnId': controls.lastWhere((m) => m['type'] == 'start')['turnId'],
  };
  @override
  void control(Map<String, dynamic> message) {
    if (!connected) throw StateError('test socket closed');
    writes.add({'connection': connects, ...message});
    controls.add(message);
    if (message['type'] == 'start' && readyOnStart)
      event({
        'type': 'ready',
        ...identity,
        if (message['protocol'] == 2) ...{
          'sessionId': hex('a'),
          'serverTurnId': hex('b'),
          'captureId': hex('c'),
        },
      });
    if (message['type'] == 'end')
      event({
        'type': 'ended',
        ...identity,
        'text': '',
        'captureId': 'verified-test-capture',
        if (sendSealedReceipt &&
            controls.lastWhere((m) => m['type'] == 'start')['protocol'] == 2)
          'receipt': {
            'protocol': 2,
            'sessionId': hex('a'),
            'serverTurnId': hex('b'),
            'captureId': hex('c'),
            'lessonVersion': hex('d', 64),
            'bytes': 9600,
            'pcmSha256': hex('e', 64),
            'asrStatus': 'final',
          },
      });
  }

  void asr(String text, int slice) =>
      event({'type': 'asr', ...identity, 'text': text, 'slice_type': slice});
  @override
  void pcm(Uint8List bytes) {
    if (!connected) throw StateError('test socket closed');
    writes.add({'connection': connects, 'type': 'binary'});
    packets.add(Uint8List.fromList(bytes));
  }

  @override
  Future<void> dispose() async {
    disposes++;
  }
}

class Harness {
  Harness({bool typed = false}) {
    reader = TrialReader(
      (p) => Uri.parse('https://example.test$p'),
      (a, b) => states.add(a),
      audioRecorder: recorder,
      onTranscript: transcripts.add,
      onSpeechStart: () => starts++,
      onGuidedUtterance: (wav, text) async {
        utterances.add({'wav': wav, 'text': await text});
      },
      onTrialUtterance: typed
          ? (utterance) async {
              utterances.add({
                'receipt': await utterance.receipt,
                'text': await utterance.transcript,
                'lesson': utterance.lessonId,
                'step': utterance.stepId,
                'generation': utterance.answerGeneration,
              });
            }
          : null,
      vadFactory: (frame, error) => vad = Vad(frame, () {
        now = now.add(const Duration(milliseconds: 32));
        return now;
      }, error),
      transportFactory: (uri, event, error) =>
          transport = Transport(event, error),
      now: () => now,
    );
  }
  final recorder = Recorder();
  late TrialReader reader;
  late Vad vad;
  late Transport transport;
  DateTime now = DateTime(2026);
  int starts = 0;
  final states = <String>[], transcripts = <String>[], utterances = <Map>[];
  Future<void> start() async {
    reader.setTrialContext(lessonVersion: hex('d', 64), answerGeneration: 5);
    reader.target('A pen, please.', 'lesson:step:1');
    reader.playing = false;
    reader.resumeCapture();
    await reader.start();
  }

  void voice(int count) {
    for (var i = 0; i < count; i++) vad.emit(7, .9);
  }

  void quiet(int count) {
    for (var i = 0; i < count; i++) vad.emit(0, .01);
  }
}

void main() {
  test('wake uses the muted lease without sending grading PCM and yields to capture', () async {
    final h = Harness();
    addTearDown(h.reader.dispose);
    final wakeFrames = <int>[];
    h.reader.onWakeFrame = (pcm, _) => wakeFrames.add(pcm.first);
    await h.start();
    h.reader.playing = true;
    h.vad.emit(33, .9);
    expect(wakeFrames, [33]);
    expect(h.transport.packets, isEmpty);
    expect(
      h.transport.controls.where((row) => row['type'] == 'start'),
      isEmpty,
    );
    h.reader.setTeacherPlaying(true);
    h.vad.emit(44, .9);
    expect(wakeFrames, [33]);
    h.reader.setTeacherPlaying(false);
    h.reader.resumeCapture();
    h.vad.emit(55, .9);
    expect(wakeFrames, [33]);
    expect(h.recorder.starts, 1);
  });
  test('neural onset sends full half-second lead; cloud mid-pause does not cut the phrase', () async {
    final h = Harness();
    await h.start();
    for (var i = 0; i < 20; i++) h.vad.emit(i, .01);
    h.voice(4);
    h.transport.asr('A pen', 2);
    h.quiet(16);
    expect(h.utterances, isEmpty);
    h.voice(3);
    h.transport.asr('A pen, please.', 1);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(h.utterances.single['text'], 'A pen, please.');
    final wav = h.utterances.single['wav'] as Uint8List;
    expect(wav[44], 3);
    expect(h.transport.packets.first.length, 3200);
    expect(h.reader.lastCaptureTimings['preRollMs'], 500);
    expect(h.reader.lastCaptureTimings['exactTargetEnd'], 1);
    await h.reader.dispose();
  });
  test('rapid target changes use one microphone and one socket; stale generations cannot contaminate', () async {
    final h = Harness();
    await h.start();
    h.voice(4);
    final old = {...h.transport.identity};
    for (var i = 0; i < 40; i++) {
      h.reader.playing = true;
      h.reader.target('Thank you.', 'lesson:s$i:$i');
      h.reader.resumeCapture();
    }
    expect(h.recorder.starts, 1);
    expect(h.transport.connects, 1);
    expect(h.recorder.stops, 0);
    h.transport.event({'type': 'error', ...old, 'error': 'old cancel'});
    expect(h.reader.enabled, isTrue);
    h.voice(4);
    h.transport.event({
      'type': 'asr',
      ...old,
      'text': 'OLD WRONG',
      'slice_type': 2,
    });
    expect(h.transcripts, isNot(contains('OLD WRONG')));
    h.transport.asr('Thank you.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(h.utterances.single['text'], 'Thank you.');
    await h.reader.dispose();
    expect(h.recorder.stops, 1);
    expect(h.transport.disposes, 1);
  });
  test('teacher playback admits no onset, cloud control or PCM and the first post-end voice starts immediately', () async {
    final h = Harness();
    await h.start();
    h.reader.setTeacherPlaying(true);
    for (var i = 0; i < 100; i++) h.vad.emit(91, .99);
    expect(h.starts, 0);
    expect(h.transport.controls, isEmpty);
    expect(h.transport.packets, isEmpty);
    expect(h.reader.neuralGate.bufferedBytes, 0);
    h.reader.setTeacherPlaying(false);
    h.voice(1);
    expect(h.starts, 0); // Existing two-frame neural voice requirement only.
    h.voice(1);
    expect(h.starts, 1);
    h.transport.asr('A pen, please.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(
      (h.utterances.single['wav'] as Uint8List).sublist(44),
      isNot(contains(91)),
    );
    expect(h.recorder.starts, 1);
    expect(h.recorder.stops, 0);
    expect(h.transport.connects, 1);
    await h.reader.dispose();
  });
  test('teacher start cancels an existing utterance and later playback frames cannot upload or survive into another answer', () async {
    final h = Harness();
    await h.start();
    h.voice(2);
    expect(h.starts, 1);
    final old = {...h.transport.identity}, packets = h.transport.packets.length;
    h.reader.setTeacherPlaying(true);
    expect(h.transport.controls.last['type'], 'cancel');
    for (var i = 0; i < 20; i++) h.vad.emit(88, .99);
    expect(h.starts, 1);
    expect(h.transport.packets.length, packets);
    h.transport.event({
      'type': 'asr',
      ...old,
      'text': 'Water.',
      'slice_type': 2,
    });
    expect(h.transcripts, isNot(contains('Water.')));
    expect(h.utterances, isEmpty);
    h.reader.setTeacherPlaying(false);
    h.voice(2);
    expect(h.starts, 2);
    h.transport.asr('A pen, please.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(
      (h.utterances.single['wav'] as Uint8List).sublist(44),
      isNot(contains(88)),
    );
    expect(h.recorder.starts, 1);
    expect(h.transport.connects, 1);
    await h.reader.dispose();
  });
  test('teacher feedback drops all playback-period history before the same question resumes', () async {
    final h = Harness();
    await h.start();
    h.reader.playing = true;
    h.reader.target('', 'model:1');
    h.reader.setTeacherPlaying(true);
    for (var i = 0; i < 12; i++) h.vad.emit(0, .01);
    h.vad.emit(
      91,
      .8,
    ); // The learner starts the initial p before feedback ends.
    expect(h.starts, 0);
    expect(h.transport.controls.where((c) => c['type'] == 'start'), isEmpty);
    h.reader.setTeacherPlaying(false);
    h.reader.target('pen', 'lesson:step:2');
    h.reader.resumeCapture();
    for (var i = 0; i < 7; i++) h.vad.emit(92, .9);
    expect(h.starts, 1);
    h.transport.asr('pen', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    final wav = h.utterances.single['wav'] as Uint8List;
    expect(wav.sublist(44), isNot(contains(91)));
    expect(wav.sublist(44), contains(92));
    await h.reader.dispose();
  });
  test(
    'a different question excludes the previous question processed history',
    () async {
      final h = Harness();
      await h.start();
      h.reader.playing = true;
      h.vad.emit(88, .9);
      h.reader.target('Thank you.', 'lesson:other-step:2');
      h.reader.resumeCapture();
      h.voice(4);
      h.transport.asr('Thank you.', 2);
      h.quiet(5);
      await Future<void>.delayed(Duration.zero);
      expect(h.utterances, hasLength(1));
      final wav = h.utterances.single['wav'] as Uint8List;
      expect(wav.sublist(44), isNot(contains(88)));
      await h.reader.dispose();
    },
  );
  test('teacher-end sample fence excludes delayed playback inference without a time-based guard', () async {
    final h = Harness();
    await h.start();
    h.reader.setTeacherPlaying(true);
    h.vad.deferFrames = true;
    h.reader.ingestPcm(Uint8List(8192));
    h.reader.setTeacherPlaying(false);
    h.now = h.now.subtract(const Duration(days: 365));
    h.vad.frame(
      Uint8List(1024)..fillRange(0, 1024, 88),
      .99,
      h.vad.serial,
      4096,
    );
    expect(h.starts, 0);
    expect(h.reader.neuralGate.bufferedBytes, 0);
    h.vad.deferFrames = false;
    h.voice(2);
    expect(h.starts, 1);
    h.now = h.now.add(const Duration(days: 730));
    h.transport.asr('A pen, please.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(
      (h.utterances.single['wav'] as Uint8List).sublist(44),
      isNot(contains(88)),
    );
    await h.reader.dispose();
  });
  test('pending old samples are excluded by the submitted-sample question boundary', () async {
    final h = Harness();
    await h.start();
    // A worker may return these frames much later than their PCM submission.
    h.vad.deferFrames = true;
    h.reader.ingestPcm(Uint8List(8192));
    h.reader.target('Thank you.', 'lesson:new:2');
    h.reader.resumeCapture();
    h.vad.frame(
      Uint8List(1024)..fillRange(0, 1024, 88),
      .99,
      h.vad.serial,
      4096,
    );
    expect(h.starts, 0);
    h.vad.deferFrames = false;
    h.voice(4);
    h.transport.asr('Thank you.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(
      (h.utterances.single['wav'] as Uint8List).sublist(44),
      isNot(contains(88)),
    );
    await h.reader.dispose();
  });
  test('feedback and active-window socket losses reconnect without restarting the microphone', () async {
    final h = Harness();
    await h.start();
    h.voice(3);
    final stale = {...h.transport.identity};
    h.reader.playing = true;
    h.reader.target('', 'model:3');
    h.transport.invalidate();
    h.transport.error('test socket closed during feedback');
    expect(h.reader.enabled, isTrue);
    await h.reader.ensureReady();
    h.reader.target('Thank you.', 'lesson:step:3');
    h.reader.resumeCapture();
    await h.reader.ensureReady();
    h.transport.event({'type': 'error', ...stale, 'error': 'late old socket'});
    h.voice(4);
    h.transport.asr('Thank you.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(h.recorder.starts, 1);
    expect(h.recorder.stops, 0);
    expect(h.transport.connects, 2);
    h.transport.invalidate();
    h.transport.error('test active disconnect');
    await h.reader.ensureReady();
    expect(h.reader.ready, isTrue);
    expect(h.transport.connects, 3);
    expect(h.recorder.starts, 1);
    await h.reader.dispose();
  });
  test('socket health loss before onclose always starts a fresh ASR turn on the replacement', () async {
    final h = Harness();
    await h.start();
    h.voice(4);
    final old = {...h.transport.identity};
    // Model Safari readyState=CLOSED arriving before its onclose callback.
    h.transport.connected = false;
    h.voice(1);
    await h.reader.ensureReady();
    expect(h.transport.connects, 2);
    expect(h.transport.writes.where((m) => m['connection'] == 2), isEmpty);
    h.voice(4);
    final replacement = h.transport.writes
        .where((m) => m['connection'] == 2)
        .toList();
    expect(replacement.first['type'], 'start');
    expect(replacement.first['turnId'], isNot(old['turnId']));
    h.transport.event({
      'type': 'asr',
      ...old,
      'text': 'OLD WRONG',
      'slice_type': 2,
    });
    expect(h.transcripts, isNot(contains('OLD WRONG')));
    h.transport.asr('A pen, please.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(h.recorder.starts, 1);
    expect(h.recorder.stops, 0);
    final commands = h.transport.writes
        .where((m) => m['connection'] == 2 && m['type'] != 'binary')
        .toList();
    expect(commands.first['type'], 'start');
    expect(commands.last['type'], 'end');
    expect(commands.last['turnId'], commands.first['turnId']);
    await h.reader.dispose();
  });
  test(
    'exhausted socket recovery is visible and a later resume heals it',
    () async {
      final h = Harness();
      await h.start();
      h.transport.failedConnects = 3;
      h.transport.invalidate();
      h.transport.error('test offline');
      await expectLater(h.reader.ensureReady(), throwsStateError);
      expect(h.states.last, 'error');
      expect(h.reader.enabled, isTrue);
      expect(h.reader.ready, isFalse);
      h.reader.resumeCapture();
      await h.reader.ensureReady();
      expect(h.reader.ready, isTrue);
      expect(h.recorder.starts, 1);
      await h.reader.dispose();
    },
  );
  test('a hard capture restart resets every sample floor and guard', () async {
    final h = Harness();
    await h.start();
    h.vad.sampleCursor = 16000 * 60 * 30;
    h.quiet(1);
    h.reader.setTeacherPlaying(true);
    h.reader.setTeacherPlaying(false);
    h.vad.error('test worklet stopped');
    expect(h.reader.enabled, isFalse);
    h.now = h.now.add(const Duration(days: 100));
    await h.reader.ensureReady();
    h.voice(4);
    h.transport.asr('A pen, please.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, hasLength(1));
    expect(h.recorder.starts, 2);
    expect(h.reader.lastCaptureTimings['recordedMs'], lessThan(2000));
    await h.reader.dispose();
  });
  test(
    'a 32ms false onset never opens a cloud turn or poisons a later word',
    () async {
      final h = Harness();
      await h.start();
      h.voice(1);
      h.quiet(3);
      expect(h.starts, 0);
      expect(h.transport.controls.where((c) => c['type'] == 'start'), isEmpty);
      h.voice(2);
      expect(h.starts, 1);
      h.transport.asr('A pen, please.', 2);
      h.quiet(5);
      await Future<void>.delayed(Duration.zero);
      expect(h.utterances, hasLength(1));
      await h.reader.dispose();
    },
  );
  test('foreground checks actual new PCM and inference, including complete silence', () async {
    final h = Harness();
    await h.start();
    h.vad.probability = .01;
    final recovery = h.reader.resumeFromBackground(
      freshnessTimeout: const Duration(milliseconds: 120),
    );
    await Future<void>.delayed(const Duration(milliseconds: 15));
    h.reader.ingestPcm(Uint8List(2048));
    await recovery;
    expect(h.recorder.starts, 1);
    expect(h.starts, 0);
    expect(h.reader.ready, isTrue);
    await h.reader.dispose();
  });
  test('foreground stale Worklet gets one hard recovery and then a visible failure', () async {
    final h = Harness();
    await h.start();
    await expectLater(
      h.reader.resumeFromBackground(
        freshnessTimeout: const Duration(milliseconds: 25),
      ),
      throwsStateError,
    );
    expect(h.recorder.starts, 2);
    expect(h.reader.enabled, isFalse);
    expect(h.states, contains('error'));
    await h.reader.dispose();
  });
  test('fresh quiet PCM never causes microphone restart', () async {
    final h = Harness();
    await h.start();
    h.vad.probability = .01;
    final quiet = Timer.periodic(const Duration(milliseconds: 40), (_) {
      h.reader.ingestPcm(Uint8List(1280));
    });
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    quiet.cancel();
    expect(h.recorder.starts, 1);
    expect(h.reader.enabled, isTrue);
    expect(h.starts, 0);
    await h.reader.dispose();
  });
  test(
    'missing PCM retires the old turn but keeps healthy input usable',
    () async {
      final h = Harness();
      await h.start();
      h.voice(3);
      h.vad.sampleCursor += 4096;
      h.voice(1);
      expect(h.reader.neuralGate.speaking, isFalse);
      expect(h.transport.controls.last['type'], 'cancel');
      h.voice(2);
      h.transport.asr('A pen, please.', 2);
      h.quiet(5);
      await Future<void>.delayed(Duration.zero);
      expect(h.utterances, hasLength(1));
      expect(h.recorder.starts, 1);
      await h.reader.dispose();
    },
  );
  test(
    'an open socket without application turn-ready cannot wait forever',
    () async {
      final h = Harness();
      await h.start();
      h.transport.readyOnStart = false;
      h.voice(2);
      expect(h.starts, 1);
      // Use the same real-async recorder harness as the other Reader tests.
      // Keep healthy quiet PCM flowing while only application readiness stalls.
      h.vad.probability = .01;
      final quiet = Timer.periodic(const Duration(milliseconds: 40), (_) {
        h.reader.ingestPcm(Uint8List(1280));
      });
      await Future<void>.delayed(const Duration(milliseconds: 3050));
      quiet.cancel();
      expect(h.transport.controls.last['type'], 'cancel');
      expect(h.reader.neuralGate.speaking, isFalse);
      expect(h.states, contains('unclear'));
      h.transport.readyOnStart = true;
      h.voice(2);
      expect(h.starts, 2);
      await h.reader.dispose();
    },
  );
  test('a disposed worker error cannot stop the replacement capture', () async {
    final h = Harness();
    await h.start();
    final oldVad = h.vad;
    await h.reader.stop();
    await h.reader.start();
    oldVad.error('late error from the previous worker');
    expect(h.reader.enabled, isTrue);
    h.voice(2);
    expect(h.starts, 1);
    await h.reader.dispose();
  });
  test(
    'protocol2 callback carries immutable sealed evidence without a WAV upload',
    () async {
      final h = Harness(typed: true);
      await h.start();
      h.voice(3);
      h.transport.asr('A pen, please.', 2);
      h.quiet(5);
      await Future<void>.delayed(Duration.zero);
      expect(h.utterances, hasLength(1));
      final result = h.utterances.single;
      expect(result.containsKey('wav'), isFalse);
      expect(result['receipt'], isA<TrialCaptureReceipt>());
      expect((result['receipt'] as TrialCaptureReceipt).sessionId, hex('a'));
      expect(result['generation'], 5);
      expect(result['step'], 'step');
      expect(
        h.transport.controls.firstWhere(
          (m) => m['type'] == 'start',
        )['protocol'],
        2,
      );
      expect(h.reader.serverSessionId, hex('a'));
      await h.reader.dispose();
    },
  );
  test('ready IDs alone are never a sealed receipt and cancel cannot leak to another question', () async {
    final h = Harness(typed: true);
    await h.start();
    h.transport.sendSealedReceipt = false;
    h.voice(3);
    h.transport.asr('A pen, please.', 2);
    h.quiet(5);
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, isEmpty);
    h.reader.target('Thank you.', 'lesson:next:6');
    h.reader.resumeCapture();
    await Future<void>.delayed(Duration.zero);
    expect(h.utterances, isEmpty);
    await h.reader.dispose();
  });
  test('a replaced account lease stops old-tab automatic reconnect', () async {
    final h = Harness();
    await h.start();
    h.transport.invalidate();
    h.transport.error(trialConnectionReplacedMessage);
    await Future<void>.delayed(Duration.zero);
    expect(h.reader.enabled, isFalse);
    expect(h.transport.connects, 1);
    expect(h.states, contains('error'));
    await h.reader.dispose();
  });
}
