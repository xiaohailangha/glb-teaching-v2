import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/core/avatar/scene/automatic_reader.dart';
import 'package:snow_speaks/core/avatar/scene/trial_capture_contract.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/speaking_session.dart';

const open = <String, dynamic>{
  'mode': 'open',
  'modelAnswers': ['A pen, please.'],
  'replyKeys': ['hand_over_pen'],
};
const repeat = <String, dynamic>{'mode': 'repeat', 'target': 'pen'};
const trialVersion =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const trialServerSession = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

TrialCaptureReceipt receipt({
  String? captureId,
  String? session,
  String? version,
}) => TrialCaptureReceipt.fromJson({
  'protocol': 2,
  'captureId': captureId ?? 'cccccccccccccccccccccccccccccccccccccccccccccccc',
  'sessionId': session ?? trialServerSession,
  'serverTurnId': 'dddddddddddddddddddddddddddddddddddddddddddddddd',
  'lessonVersion': version ?? trialVersion,
  'bytes': 16000,
  'pcmSha256':
      'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
  'asrStatus': 'partial',
});

http.Response reply(http.Request request, Map<String, dynamic> body) {
  final input = jsonDecode(request.body) as Map;
  return http.Response(
    jsonEncode({
      for (final key in ['attemptId', 'sessionId', 'generation'])
        key: input[key],
      ...body,
    }),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

class FakeReader extends AutomaticReader {
  FakeReader(
    super.endpoint,
    super.onState,
    super.onResult, {
    super.onTranscript,
    super.onGuidedUtterance,
    super.onSpeechStart,
    super.acceptsFrame,
  }) : super(httpClient: MockClient((_) async => http.Response('', 500)));
  bool failStart = false;
  String startFailureHint = '请允许麦克风';
  int starts = 0, stops = 0, disposals = 0;
  Completer<void>? startBarrier;

  @override
  Future<void> start() async {
    starts++;
    await startBarrier?.future;
    if (disposals > 0) return;
    enabled = !failStart;
    onState(
      failStart ? 'error' : 'listening',
      failStart ? startFailureHint : '',
    );
    // Like the real reader, a denied permission resolves rather than throws.
  }

  Future<void> speak(String heard) async {
    if (!enabled || acceptsFrame?.call() == false) return;
    onSpeechStart?.call();
    await onGuidedUtterance!(Uint8List(44), Future.value(heard));
  }

  Future<void> speakPending(
    String partial,
    Future<String> finalTranscript,
  ) async {
    if (!enabled || acceptsFrame?.call() == false) return;
    onSpeechStart?.call();
    onTranscript?.call(partial);
    await onGuidedUtterance!(Uint8List(44), finalTranscript);
  }

  @override
  Future<void> stop() async {
    stops++;
    enabled = false;
  }

  @override
  Future<void> dispose() async {
    disposals++;
    await stop();
    client.close();
  }
}

class Harness {
  Harness(
    Future<http.Response> Function(http.Request) respond, {
    void Function(SpeakingResult, SpeakingSession)? afterResult,
  }) {
    api = AuthApi(
      client: MockClient(respond),
      origin: Uri.parse('https://example.test'),
    );
    session = SpeakingSession(
      api: api,
      onResult: (result) {
        results.add(result);
        afterResult?.call(result, session);
      },
      onInputError: errors.add,
      readerFactory: (state, transcript, utterance, speechStart, acceptsFrame) {
        return reader = FakeReader(
          (path) => api.origin.resolve(path),
          state,
          (_, _) {},
          onTranscript: transcript,
          onGuidedUtterance: utterance,
          onSpeechStart: speechStart,
          acceptsFrame: acceptsFrame,
        );
      },
    );
  }
  late final AuthApi api;
  late final SpeakingSession session;
  late final FakeReader reader;
  final results = <SpeakingResult>[];
  final errors = <String>[];
  Future<void> begin({bool early = false, bool fixed = false}) => session.begin(
    'sample-borrow-a-pen',
    's43',
    fixed ? repeat : open,
    early: early,
  );
  void dispose() {
    session.dispose();
    api.dispose();
  }
}

class ReceiptHarness {
  ReceiptHarness(
    Future<http.Response> Function(http.Request) respond, {
    bool enableSnowEasterEgg = false,
  }) {
    api = AuthApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient(respond),
    );
    session = SpeakingSession(
      api: api,
      lessonVersion: trialVersion,
      enableSnowEasterEgg: enableSnowEasterEgg,
      onResult: results.add,
      trialReaderFactory: (state, transcript, utterance, start, accepts) {
        onUtterance = utterance;
        return reader = FakeReader(
          (path) => api.origin.resolve(path),
          state,
          (_, _) {},
          onTranscript: transcript,
          onSpeechStart: start,
          acceptsFrame: accepts,
          onGuidedUtterance: (_, _) async =>
              throw StateError('V2 must not create WAV'),
        );
      },
    );
  }
  late final AuthApi api;
  late final SpeakingSession session;
  late final FakeReader reader;
  late final Future<void> Function(TrialUtterance) onUtterance;
  final results = <SpeakingResult>[];
  Future<void> begin({bool fixed = true, String step = 'turn'}) =>
      session.begin('sample-borrow-a-pen', step, fixed ? repeat : open);
  TrialUtterance utterance({
    Future<TrialCaptureReceipt>? capture,
    String display = 'forged client text',
    int? generation,
  }) => TrialUtterance(
    receipt: capture ?? Future.value(receipt()),
    transcript: Future.value(display),
    lessonId: 'sample-borrow-a-pen',
    stepId: reader.key.split(':')[1],
    answerGeneration: generation ?? int.parse(reader.key.split(':').last),
    target: reader.text,
    timings: {'endpoint': 123},
  );
  Future<void> speak(TrialUtterance value) {
    reader.onSpeechStart?.call();
    return onUtterance(value);
  }

  void dispose() {
    session.dispose();
    api.dispose();
  }
}

void main() {
  testWidgets(
    'repeating the other speaker immediately reveals the persistent model answer',
    (tester) async {
      final h = Harness(
        (request) async => reply(request, {
          'passed': false,
          'confirmed': true,
          'source': 'context_echo',
          'showModelAnswer': true,
          'hint': '这是我刚才说的话，试着向我道谢。',
          'replyKey': null,
        }),
      );
      try {
        await h.begin();
        await h.reader.speak('Here you are.');
        expect(h.results.single.passed, isFalse);
        expect(h.session.feedback.value, '这是我刚才说的话，试着向我道谢。');
        expect(h.session.modelAnswer.value, 'A pen, please.');
        await tester.pump(const Duration(milliseconds: 100));
        h.reader.onSpeechStart?.call();
        expect(h.session.modelAnswer.value, 'A pen, please.');
      } finally {
        h.dispose();
      }
    },
  );
  for (final fixed in [true, false]) {
    testWidgets(
      'V2 ${fixed ? 'fixed' : 'open'} judgement uploads only immutable receipt metadata',
      (tester) async {
        final requests = <Map<String, dynamic>>[];
        final h = ReceiptHarness((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          requests.add(body);
          expect(
            request.url.path,
            fixed
                ? '/api/auth/guided/step-oral'
                : '/api/auth/guided/judge-open',
          );
          return reply(
            request,
            fixed
                ? {
                    'asrTranscript': 'pen',
                    'asrStatus': 'final',
                    'redPositions': [],
                    'judgement': {
                      'passed': true,
                      'confirmed': true,
                      'redWords': [],
                      'hint': '',
                      'source': 'soe',
                    },
                  }
                : {
                    'passed': true,
                    'confirmed': true,
                    'replyKey': 'hand_over_pen',
                    'hint': '',
                    'asrTranscript': 'A pen, please.',
                    'asrStatus': 'final',
                  },
          );
        });
        try {
          await h.begin(fixed: fixed);
          h.reader.onTranscript?.call('the client display is not evidence');
          await h.speak(h.utterance());
          final data = requests.single;
          expect(data.keys.toSet(), {
            'protocol',
            'lessonId',
            'lessonVersion',
            'stepId',
            'sessionId',
            'serverTurnId',
            'captureId',
            'generation',
            'attemptId',
            'supported',
          });
          expect(data['protocol'], 2);
          expect(data['sessionId'], trialServerSession);
          expect(data['lessonVersion'], trialVersion);
          expect(data['captureId'], receipt().captureId);
          expect(h.results.single.passed, isTrue);
          expect(h.results.single.transcript, fixed ? 'pen' : 'A pen, please.');
          expect(h.session.trialSessionId, trialServerSession);
        } finally {
          h.dispose();
        }
      },
    );
  }

  testWidgets(
    'V2 fixed empty client ASR reaches backend acoustic rescue without a second audio upload',
    (tester) async {
      var calls = 0;
      final h = ReceiptHarness((request) async {
        calls++;
        final body = jsonDecode(request.body) as Map;
        expect(body.containsKey('audio'), isFalse);
        expect(body.containsKey('asrTranscript'), isFalse);
        return reply(request, {
          'asrTranscript': '',
          'asrStatus': 'final',
          'judgement': {
            'passed': true,
            'confirmed': true,
            'source': 'acoustic-rescue',
            'redWords': [],
            'hint': '',
          },
        });
      });
      try {
        await h.begin();
        await h.speak(h.utterance(display: ''));
        expect(calls, 1);
        expect(h.results.single.passed, isTrue);
        expect(h.results.single.transcript, isEmpty);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'Repeat and open captions preserve the recognizer transcript without Han filtering',
    (tester) async {
      final h = ReceiptHarness(
        (request) async => throw StateError('No scoring requested'),
      );
      try {
        await h.begin();
        h.reader.onTranscript?.call('哎');
        expect(h.session.transcript.value, '哎');
        h.reader.onTranscript?.call('pen');
        expect(h.session.transcript.value, 'pen');
        await h.begin(fixed: false);
        h.reader.onTranscript?.call('哎');
        expect(h.session.transcript.value, '哎');
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'V2 delayed old receipt cannot bind a new question or replace its server session',
    (tester) async {
      final requests = <Map>[];
      final h = ReceiptHarness((request) async {
        requests.add(jsonDecode(request.body) as Map);
        return reply(request, {
          'asrTranscript': 'pen',
          'judgement': {
            'passed': true,
            'confirmed': true,
            'source': 'soe',
            'redWords': [],
            'hint': '',
          },
        });
      });
      final old = Completer<TrialCaptureReceipt>();
      try {
        await h.begin(step: 'old');
        final scoring = h.speak(h.utterance(capture: old.future));
        await tester.pump();
        await h.begin(step: 'new');
        old.complete(
          receipt(session: 'ffffffffffffffffffffffffffffffffffffffffffffffff'),
        );
        await scoring;
        expect(requests, isEmpty);
        expect(h.session.trialSessionId, isNull);
        await h.speak(h.utterance());
        expect(requests.single['stepId'], 'new');
        expect(requests.single['sessionId'], trialServerSession);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'V2 transport retry reuses the exact attempt and receipt instead of recording or charging twice',
    (tester) async {
      final bodies = <String>[];
      final h = ReceiptHarness((request) async {
        bodies.add(request.body);
        if (bodies.length == 1)
          throw http.ClientException('isolated lost response');
        return reply(request, {
          'asrTranscript': 'pen',
          'judgement': {
            'passed': true,
            'confirmed': true,
            'source': 'soe',
            'redWords': [],
            'hint': '',
          },
        });
      });
      try {
        await h.begin();
        final scoring = h.speak(h.utterance());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await scoring;
        expect(bodies, hasLength(2));
        expect(bodies.first, bodies.last);
        expect(h.results, hasLength(1));
      } finally {
        h.dispose();
      }
    },
  );
  for (final throwsRequest in [false, true]) {
    testWidgets(
      'early ${throwsRequest ? 'request error' : 'red-word failure'} after teacher tail is delivered for the current answer',
      (tester) async {
        final pending = Completer<http.Response>();
        late http.Request request;
        final h = Harness((value) {
          request = value;
          return pending.future;
        });
        try {
          await h.begin(early: true, fixed: true);
          final scoring = h.reader.speak('pan');
          await tester.pump();
          h.session.waitForAnswer();
          if (throwsRequest) {
            pending.completeError(StateError('isolated unavailable provider'));
          } else {
            pending.complete(
              reply(request, {
                'redPositions': [0],
                'judgement': {
                  'passed': false,
                  'confirmed': true,
                  'redWords': ['pen'],
                  'hint': '留意这个词。',
                  'source': 'soe',
                },
              }),
            );
          }
          await scoring;
          expect(h.results, hasLength(1));
          expect(h.results.single.passed, isFalse);
          expect(h.results.single.early, isFalse);
          expect(h.results.single.confirmed, !throwsRequest);
          expect(h.results.single.deferred, isFalse);
          expect(h.session.active.value, isTrue);
          expect(
            h.session.wordFeedback.value,
            throwsRequest
                ? isEmpty
                : [
                    {'word': 'pen', 'status': 'wrong', 'position': 0},
                  ],
          );
        } finally {
          h.dispose();
        }
      },
    );
  }

  testWidgets(
    'a submitted verdict waits behind a soft pause without losing confirmed failures',
    (tester) async {
      final pending = Completer<http.Response>();
      http.Request? held;
      final failure = {
        'redPositions': [0],
        'judgement': {
          'passed': false,
          'confirmed': true,
          'redWords': ['pen'],
          'hint': '留意这个词。',
          'source': 'soe',
        },
      };
      final h = Harness((request) {
        if (held == null) {
          held = request;
          return pending.future;
        }
        return Future.value(reply(request, failure));
      });
      try {
        await h.begin(fixed: true);
        final scoring = h.reader.speak('pan');
        await tester.pump();
        await h.session.pause();
        pending.complete(reply(held!, failure));
        await tester.pump();
        expect(h.results, isEmpty);
        expect(h.session.active.value, isFalse);
        await h.session.resume();
        await scoring;
        expect(h.results, hasLength(1));
        expect(h.results.single.confirmed, isTrue);
        expect(h.session.wordFeedback.value.single['word'], 'pen');
        for (var i = 0; i < 2; i++) await h.reader.speak('pan');
        expect(h.results.last.deferred, isFalse);
        await h.reader.speak('pan');
        expect(h.results.last.deferred, isTrue);
        expect(h.reader.starts, 1);
        expect(h.reader.stops, 0);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'soft pause retires an unsubmitted recording but keeps the same practice retry count',
    (tester) async {
      var requests = 0;
      final h = Harness((request) async {
        requests++;
        return reply(request, {
          'judgement': {
            'passed': true,
            'confirmed': true,
            'redWords': [],
            'hint': '',
            'source': 'soe',
          },
        });
      });
      final captured = Completer<String>();
      try {
        await h.begin(fixed: true);
        final old = h.reader.speakPending('p', captured.future);
        await tester.pump();
        await h.session.pause();
        await h.session.resume();
        captured.complete('pen');
        await old;
        expect(requests, 0);
        expect(h.results, isEmpty);
        await h.reader.speak('pen');
        expect(requests, 1);
        expect(h.results.single.passed, isTrue);
        expect(h.reader.starts, 1);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'two seconds of silence reveal only the answer and retain support evidence',
    (tester) async {
      final h = Harness(
        (request) async => reply(request, {
          'passed': true,
          'confirmed': true,
          'hint': '',
          'replyKey': 'hand_over_pen',
        }),
      );
      try {
        await h.begin();
        await tester.pump(const Duration(milliseconds: 1999));
        expect(h.session.modelAnswer.value, '');
        await tester.pump(const Duration(milliseconds: 1));
        expect(h.session.modelAnswer.value, 'A pen, please.');
        await h.reader.speak('A pen, please.');
        expect(h.results.single.passed, isTrue);
        expect(h.results.single.supported, isTrue);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'an early failed answer never counts and restores the silence hint',
    (tester) async {
      final h = Harness(
        (request) async => reply(request, {
          'passed': false,
          'confirmed': true,
          'hint': '请说要笔',
          'replyKey': null,
        }),
      );
      try {
        await h.begin(early: true);
        for (var i = 0; i < 4; i++) {
          await h.reader.speak('Coffee.');
        }
        expect(h.results, isEmpty);
        h.session.waitForAnswer();
        await tester.pump(const Duration(seconds: 2));
        expect(h.session.modelAnswer.value, 'A pen, please.');
        expect(h.session.active.value, isTrue);
        await h.reader.speak('Coffee.');
        expect(h.results.single.deferred, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets('speech in flight cannot suppress open dialogue help forever', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    late http.Request request;
    final h = Harness((incoming) {
      request = incoming;
      return pending.future;
    });
    try {
      await h.begin(early: true);
      final answer = h.reader.speak('Coffee.');
      await tester.pump();
      h.session.waitForAnswer();
      await tester.pump(const Duration(seconds: 2));
      expect(h.session.modelAnswer.value, 'A pen, please.');
      pending.complete(
        reply(request, {
          'passed': false,
          'confirmed': true,
          'hint': '',
          'replyKey': null,
        }),
      );
      await answer;
      await tester.pump(const Duration(seconds: 2));
      expect(h.session.modelAnswer.value, 'A pen, please.');
      expect(h.results, hasLength(1));
      expect(h.results.single.passed, isFalse);
    } finally {
      h.dispose();
    }
  });

  testWidgets('an early correct answer is returned once without help', (
    tester,
  ) async {
    final h = Harness(
      (request) async => reply(request, {
        'passed': true,
        'confirmed': true,
        'hint': '',
        'replyKey': 'hand_over_pen',
      }),
    );
    try {
      await h.begin(early: true);
      await h.reader.speak('May I borrow your pen?');
      expect(h.results.single.passed, isTrue);
      expect(h.results.single.supported, isFalse);
      h.session.waitForAnswer();
      await tester.pump(const Duration(seconds: 3));
      expect(h.session.modelAnswer.value, '');
      expect(h.results.length, 1);
    } finally {
      h.dispose();
    }
  });

  testWidgets(
    'VAD onset before teacher end keeps early credit when endpoint comes later',
    (tester) async {
      final h = Harness(
        (request) async => reply(request, {
          'passed': true,
          'confirmed': true,
          'hint': '',
          'replyKey': 'hand_over_pen',
        }),
      );
      try {
        await h.begin(early: true);
        h.reader.onSpeechStart!
            .call(); // Real VAD onset while Leo still speaks.
        expect(h.session.voiceDetected.value, isTrue);
        h.session.waitForAnswer(); // Leo ends before the learner's endpoint.
        await h.reader.onGuidedUtterance!(
          Uint8List(44),
          Future.value('A pen, please.'),
        );
        expect(h.results, hasLength(1));
        expect(h.results.single.passed, isTrue);
        expect(h.results.single.early, isTrue);
        expect(h.results.single.transcript, 'A pen, please.');
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'a later answer cannot inherit the preceding early utterance flag',
    (tester) async {
      var pass = false;
      final h = Harness(
        (request) async => reply(request, {
          'passed': pass,
          'confirmed': true,
          'hint': '',
          'replyKey': pass ? 'hand_over_pen' : null,
        }),
      );
      try {
        await h.begin(early: true);
        h.reader.onSpeechStart!.call();
        h.session.waitForAnswer();
        await h.reader.onGuidedUtterance!(
          Uint8List(44),
          Future.value('Coffee.'),
        );
        expect(h.results, hasLength(1));
        expect(h.results.single.confirmed, isTrue);
        expect(h.results.single.early, isFalse);
        pass = true;
        await h.reader.speak('A pen, please.');
        expect(h.results, hasLength(2));
        expect(h.results.last.early, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets('cancelled results cannot pass or overwrite a later turn', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    late http.Request request;
    final h = Harness((incoming) {
      request = incoming;
      return pending.future;
    });
    try {
      await h.begin();
      final old = h.reader.speak('A pen please');
      await tester.pump();
      h.session.cancel();
      await h.begin();
      pending.complete(
        reply(request, {
          'passed': true,
          'confirmed': true,
          'hint': '',
          'replyKey': 'hand_over_pen',
        }),
      );
      await old;
      expect(h.results, isEmpty);
      expect(h.session.active.value, isTrue);
      expect(h.session.transcript.value, '');
    } finally {
      h.dispose();
    }
  });

  testWidgets(
    'final ASR timeout preserves this turn real partial transcript in the oral request',
    (tester) async {
      late Map<String, dynamic> payload;
      final h = Harness((request) async {
        payload = jsonDecode(request.body) as Map<String, dynamic>;
        return reply(request, {
          'result': null,
          'redPositions': <int>[],
          'judgement': {
            'passed': true,
            'confirmed': true,
            'redWords': <String>[],
            'hint': '',
            'source': 'llm',
            'route': 'review',
          },
        });
      });
      try {
        await h.session.begin('sample-borrow-a-pen', 's43', {
          'mode': 'repeat',
          'target': 'A pen, please.',
        });
        final scoring = h.reader.speakPending(
          'A pen.',
          Completer<String>().future,
        );
        expect(h.session.transcript.value, 'A pen.');
        await tester.pump(const Duration(seconds: 3));
        await scoring;
        expect(payload['asrTranscript'], 'A pen.');
        expect(payload['asrTranscript'], isNot('A pen, please.'));
        expect(h.results.single.passed, isTrue);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'an old turn partial timeout cannot submit after the generation changes',
    (tester) async {
      var requests = 0;
      final h = Harness((request) async {
        requests++;
        return reply(request, {});
      });
      try {
        await h.begin(fixed: true);
        final old = h.reader.speakPending('A pen.', Completer<String>().future);
        expect(h.session.transcript.value, 'A pen.');
        await h.session.begin('sample-borrow-a-pen', 'new-step', {
          'mode': 'repeat',
          'target': 'water',
        });
        expect(h.session.transcript.value, '');
        h.reader.onTranscript?.call('Water.');
        await tester.pump(const Duration(seconds: 3));
        await old;
        expect(requests, 0);
        expect(h.results, isEmpty);
        expect(h.session.transcript.value, 'Water.');
        expect(h.session.active.value, isTrue);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'only four confirmed failures defer; uncertain attempts do not count',
    (tester) async {
      var confirmed = false;
      final h = Harness(
        (request) async => reply(request, {
          'passed': false,
          'confirmed': confirmed,
          'hint': '再试一次',
          'replyKey': null,
        }),
      );
      try {
        await h.begin();
        for (var i = 0; i < 5; i++) {
          await h.reader.speak('Something else');
        }
        expect(
          h.results.every((result) => !result.deferred && !result.confirmed),
          isTrue,
        );
        confirmed = true;
        for (var i = 0; i < 3; i++) {
          await h.reader.speak('Coffee');
        }
        expect(h.session.active.value, isTrue);
        await h.reader.speak('Coffee');
        expect(h.results.last.deferred, isTrue);
        expect(h.session.active.value, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'reliable recording with uncertain pronunciation is not a confirmed error',
    (tester) async {
      final h = Harness(
        (request) async => reply(request, {
          'result': {
            'PronAccuracy': 80,
            'PronCompletion': 1,
            'Words': [
              {'Word': 'pen', 'MatchTag': 0, 'PronAccuracy': 60},
            ],
          },
          'redPositions': <int>[],
          'judgement': {
            'passed': false,
            'confirmed': false,
            'redWords': <String>[],
            'hint': '这次没听清，再说一次。',
            'source': 'fallback',
            'route': 'fallback',
          },
        }),
      );
      try {
        await h.begin(fixed: true);
        for (var i = 0; i < 5; i++) {
          await h.reader.speak('');
        }
        expect(h.results.length, 5);
        expect(
          h.results.every((result) => !result.confirmed && !result.deferred),
          isTrue,
        );
        expect(h.session.active.value, isTrue);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'repeat submits the actual ASR transcript and accepts backend gray-area review',
    (tester) async {
      late Map<String, dynamic> payload;
      final h = Harness((request) async {
        expect(request.url.path, '/api/auth/guided/step-oral');
        payload = jsonDecode(request.body) as Map<String, dynamic>;
        return reply(request, {
          'result': null,
          'redPositions': <int>[],
          'judgement': {
            'passed': true,
            'confirmed': true,
            'redWords': <String>[],
            'hint': '',
            'source': 'llm',
            'route': 'review',
          },
        });
      });
      try {
        await h.begin(fixed: true);
        await h.reader.speak('Pan.');
        expect(payload['asrTranscript'], 'Pan.');
        expect(payload['audio'], base64Encode(Uint8List(44)));
        expect(payload.containsKey('target'), isFalse);
        expect(h.results.single.passed, isTrue);
        expect(h.results.single.confirmed, isTrue);
        expect(h.session.active.value, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'repeat red words are limited to target positions and hint is shown directly',
    (tester) async {
      var requests = 0;
      final h = Harness((request) async {
        requests++;
        return reply(request, {
          'result': null,
          'redPositions': [1, 2, -1, 99],
          'judgement': {
            'passed': false,
            'confirmed': true,
            'redWords': ['pen', 'coffee', 'PEN', 42, 'please', 'please'],
            'hint': '把笔这个词补上。',
            'source': 'llm',
            'route': 'review',
          },
        });
      });
      try {
        await h.session.begin('sample-borrow-a-pen', 's43', {
          'mode': 'repeat',
          'target': 'A pen, please.',
        });
        await h.reader.speak('A please.');
        expect(h.session.wordFeedback.value, [
          {'word': 'pen', 'status': 'wrong', 'position': 1},
          {'word': 'please', 'status': 'wrong', 'position': 2},
        ]);
        expect(h.session.feedback.value, '把笔这个词补上。');
        expect(h.results.single.hint, '把笔这个词补上。');
        expect(
          requests,
          1,
          reason: 'The correction must not trigger a TTS request',
        );
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets('four repeat fallback failures never become confirmed errors', (
    tester,
  ) async {
    final h = Harness(
      (request) async => reply(request, {
        'result': null,
        'redPositions': [0],
        // A fallback must remain unconfirmed even if a malformed response says otherwise.
        'judgement': {
          'passed': false,
          'confirmed': true,
          'redWords': ['pen'],
          'hint': '这次没听清，再说一次。',
          'source': 'fallback',
          'route': 'fallback',
        },
      }),
    );
    try {
      await h.begin(fixed: true);
      for (var i = 0; i < 4; i++) {
        await h.reader.speak('Pan.');
      }
      expect(h.results.length, 4);
      expect(
        h.results.every((result) => !result.confirmed && !result.deferred),
        isTrue,
      );
      expect(h.session.active.value, isTrue);
    } finally {
      h.dispose();
    }
  });

  testWidgets(
    'four backend-confirmed repeat failures defer on the fourth answer',
    (tester) async {
      final h = Harness(
        (request) async => reply(request, {
          'result': null,
          'redPositions': [0],
          'judgement': {
            'passed': false,
            'confirmed': true,
            'redWords': ['pen'],
            'hint': '先听一遍，再试一次。',
            'source': 'sse',
            'route': 'clear-fail',
          },
        }),
      );
      try {
        await h.begin(fixed: true);
        for (var i = 0; i < 3; i++) {
          await h.reader.speak('Water.');
        }
        expect(
          h.results.every((result) => result.confirmed && !result.deferred),
          isTrue,
        );
        expect(h.session.active.value, isTrue);
        await h.reader.speak('Water.');
        expect(h.results.length, 4);
        expect(h.results.last.deferred, isTrue);
        expect(h.session.active.value, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets('repeat marks only the verified occurrence of a repeated word', (
    tester,
  ) async {
    var includePositions = true;
    final h = Harness(
      (request) async => reply(request, {
        'result': null,
        if (includePositions) 'redPositions': [1],
        'judgement': {
          'passed': false,
          'confirmed': true,
          'redWords': ['pen'],
          'hint': '再读一下后面的词。',
          'source': 'sse',
          'route': 'clear-fail',
        },
      }),
    );
    try {
      await h.session.begin('sample-borrow-a-pen', 's43', {
        'mode': 'repeat',
        'target': 'pen pen',
      });
      await h.reader.speak('pen pan');
      expect(h.session.wordFeedback.value, [
        {'word': 'pen', 'status': 'wrong', 'position': 1},
      ]);
      includePositions = false;
      await h.reader.speak('pen pan');
      expect(h.session.wordFeedback.value, isEmpty);
      expect(h.session.feedback.value, '再读一下后面的词。');
      expect(h.results.every((result) => result.confirmed), isTrue);
    } finally {
      h.dispose();
    }
  });

  testWidgets(
    'cached model playback preserves three failures before the fourth defers',
    (tester) async {
      var requests = 0;
      final tokens = <int>[];
      final h = Harness(
        (request) async {
          requests++;
          expect(request.url.path, '/api/auth/guided/step-oral');
          return reply(request, {
            'result': null,
            'redPositions': [0],
            'judgement': {
              'passed': false,
              'confirmed': true,
              'redWords': ['pen'],
              'hint': '先听一遍，再试一次。',
              'source': 'sse',
              'route': 'clear-fail',
            },
          });
        },
        afterResult: (result, session) {
          if (result.confirmed && !result.passed && result.words.isNotEmpty) {
            tokens.add(session.suspendForModel());
          }
        },
      );
      try {
        await h.begin(fixed: true);
        for (var attempt = 0; attempt < 3; attempt++) {
          await h.reader.speak('pan');
          expect(h.session.active.value, isFalse);
          expect(h.session.feedback.value, '先听一遍，再试一次。');
          expect(h.session.wordFeedback.value.single['word'], 'pen');
          expect(h.reader.text, '');
          // The LessonSession plays an existing cached clip during this interval.
          // Its sound must not get submitted as a fresh student attempt.
          await tester.pump(const Duration(milliseconds: 20));
          await h.reader.speak('pen');
          expect(requests, attempt + 1);
          await h.session.resumeAfterModel(tokens.last);
          expect(h.session.active.value, isTrue);
          expect(h.reader.text, 'pen');
        }
        await h.reader.speak('pan');
        expect(requests, 4);
        expect(tokens.length, 3);
        expect(h.results.last.deferred, isTrue);
        expect(h.session.active.value, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'cancel or disposal cannot be undone by a cached model completion',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        await h.begin(fixed: true);
        final token = h.session.suspendForModel();
        h.session.cancel();
        await h.session.resumeAfterModel(token);
        expect(h.session.active.value, isFalse);
        expect(h.reader.text, '');
        expect(h.results, isEmpty);
        h.session.dispose();
        expect(() => h.session.resumeAfterModel(token), returnsNormally);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'model completion waits for a lost capture to become ready again',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        await h.begin(fixed: true);
        final token = h.session.suspendForModel();
        h.reader.enabled = false;
        h.reader.onState('error', '收音连接中断');
        final barrier = h.reader.startBarrier = Completer<void>();
        final restoring = h.session.resumeAfterModel(token);
        expect(h.session.active.value, isFalse);
        await tester.pump();
        expect(h.reader.starts, 2);
        barrier.complete();
        await restoring;
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, isEmpty);
        expect(h.reader.text, 'pen');
      } finally {
        h.dispose();
      }
    },
  );
  testWidgets(
    'reconnect state is never presented as a live answer microphone',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        await h.begin(fixed: true);
        h.reader.onState('reconnecting', '正在恢复收音连接…');
        expect(h.session.active.value, isFalse);
        expect(h.session.feedback.value, contains('恢复'));
        h.reader.onState('listening', '');
        expect(h.session.active.value, isTrue);
        h.reader.onState('reconnecting', '正在恢复收音连接…');
        h.session.cancel();
        h.reader.onState('listening', '');
        expect(h.session.active.value, isFalse);
        expect(h.reader.text, isEmpty);
      } finally {
        h.dispose();
      }
    },
  );
  testWidgets(
    'a fast reconnect during pending assessment restores the answer after stale scoring cleanup',
    (tester) async {
      final first = Completer<http.Response>();
      http.Request? firstRequest;
      var calls = 0;
      final pass = {
        'redPositions': <int>[],
        'judgement': {
          'passed': true,
          'confirmed': true,
          'redWords': <String>[],
          'source': 'sse',
          'hint': '',
        },
      };
      final h = Harness((request) async {
        calls++;
        if (calls == 1) {
          firstRequest = request;
          return first.future;
        }
        return reply(request, pass);
      });
      try {
        await h.begin(fixed: true);
        final scoring = h.reader.speak('pen');
        await tester.pump();
        expect(firstRequest, isNotNull);
        h.reader.onState('reconnecting', '正在恢复收音连接…');
        h.reader.onState('listening', '');
        expect(h.session.active.value, isFalse);
        first.complete(reply(firstRequest!, pass));
        await scoring;
        expect(h.results, isEmpty);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, isEmpty);
        await h.reader.speak('pen');
        expect(h.results, hasLength(1));
        expect(h.results.single.passed, isTrue);
      } finally {
        h.dispose();
      }
    },
  );
  testWidgets(
    'failed feedback capture recovery returns a visible network error',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        await h.begin(fixed: true);
        final token = h.session.suspendForModel();
        h.reader.enabled = false;
        h.reader.failStart = true;
        h.reader.startFailureHint = '网络连接未恢复，请点右箭头重试';
        await expectLater(h.session.resumeAfterModel(token), throwsStateError);
        expect(h.session.active.value, isFalse);
        expect(h.session.feedback.value, contains('网络连接'));
        expect(h.session.feedback.value, isNot(contains('允许麦克风')));
      } finally {
        h.dispose();
      }
    },
  );
  testWidgets(
    'cancel during asynchronous feedback restore cannot reopen the old question',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        await h.begin(fixed: true);
        final token = h.session.suspendForModel();
        h.reader.enabled = false;
        final barrier = h.reader.startBarrier = Completer<void>();
        final restoring = h.session.resumeAfterModel(token);
        h.session.cancel();
        barrier.complete();
        await restoring;
        expect(h.session.active.value, isFalse);
        expect(h.reader.text, isEmpty);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'raw assessment without authoritative repeat judgement cannot advance',
    (tester) async {
      final h = Harness((request) async => reply(request, {'result': null}));
      try {
        await h.begin(fixed: true);
        await h.reader.speak('pen');
        expect(h.results, hasLength(1));
        expect(h.results.single.passed, isFalse);
        expect(h.results.single.confirmed, isFalse);
        expect(h.results.single.deferred, isFalse);
        expect(h.results.single.words, isEmpty);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, '再说一遍，我确认一下。');
      } finally {
        h.dispose();
      }
    },
  );

  for (final key in ['attemptId', 'sessionId', 'generation']) {
    testWidgets('mismatched $key echo cannot advance the lesson', (
      tester,
    ) async {
      final h = Harness(
        (request) async => reply(request, {
          'passed': true,
          'confirmed': true,
          'hint': '',
          'replyKey': 'hand_over_pen',
          key: key == 'generation' ? -1 : 'another-attempt',
        }),
      );
      try {
        await h.begin();
        await h.reader.speak('A pen please');
        expect(h.results, hasLength(1));
        expect(h.results.single.passed, isFalse);
        expect(h.results.single.confirmed, isFalse);
        expect(h.results.single.deferred, isFalse);
        expect(h.results.single.replyKey, isNull);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, contains('确认一下'));
      } finally {
        h.dispose();
      }
    });
  }

  for (final failure in ['HTTP503', 'malformed JSON']) {
    testWidgets(
      '$failure offers unconfirmed audible feedback without consuming any confirmed retry',
      (tester) async {
        var uncertain = true;
        final h = Harness((request) async {
          if (uncertain)
            return http.Response(
              failure == 'HTTP503' ? '{}' : '{not-json',
              failure == 'HTTP503' ? 503 : 200,
            );
          return reply(request, {
            'result': null,
            'redPositions': [0],
            'judgement': {
              'passed': false,
              'confirmed': true,
              'redWords': ['pen'],
              'hint': '先听一遍，再试一次。',
              'source': 'sse',
              'route': 'clear-fail',
            },
          });
        });
        try {
          await h.begin(fixed: true);
          for (var i = 0; i < 4; i++) await h.reader.speak('pen');
          expect(h.results, hasLength(4));
          expect(
            h.results.every(
              (result) =>
                  !result.passed && !result.confirmed && !result.deferred,
            ),
            isTrue,
          );
          expect(h.session.active.value, isTrue);
          expect(h.session.feedback.value, contains('确认一下'));
          uncertain = false;
          for (var i = 0; i < 3; i++) await h.reader.speak('pan');
          expect(h.session.active.value, isTrue);
          expect(h.results.any((result) => result.deferred), isFalse);
          await h.reader.speak('pan');
          expect(h.results.last.deferred, isTrue);
          expect(h.session.active.value, isFalse);
        } finally {
          h.dispose();
        }
      },
    );
  }

  testWidgets(
    'denied microphone is surfaced even when reader start swallows it',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        // Instantiate the injected reader before the begin attempt.
        h.session.cancel();
        h.reader.failStart = true;
        await expectLater(h.begin(), throwsStateError);
        expect(h.session.active.value, isFalse);
        expect(h.errors.single, '请允许麦克风');
        expect(h.session.feedback.value, '请允许麦克风');
        await tester.pump(const Duration(seconds: 3));
        expect(h.session.modelAnswer.value, '');
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'step cancellation and overlays keep one classroom microphone stream',
    (tester) async {
      var requests = 0;
      final h = Harness((request) async {
        requests++;
        return reply(request, {});
      });
      try {
        await h.begin(fixed: true);
        for (var i = 0; i < 4; i++) {
          h.session.cancel();
          expect(h.reader.text, '');
          await h.reader.speak('pen');
          await h.begin(fixed: true);
          await h.session.pause();
          await h.reader.speak('pen');
          await h.begin(fixed: true);
        }
        expect(h.reader.starts, 1);
        expect(h.reader.stops, 0);
        expect(h.reader.enabled, isTrue);
        expect(h.session.active.value, isTrue);
        // A lesson summary soft-closes capture and any recognizer target.
        h.session.cancel();
        await h.reader.speak('pen');
        expect(h.reader.enabled, isTrue);
        expect(h.reader.text, '');
        expect(h.reader.playing, isTrue);
        expect(h.session.active.value, isFalse);
        expect(requests, 0);
        h.session.dispose();
        await tester.pump();
        expect(h.reader.disposals, 1);
        expect(h.reader.stops, 1);
        expect(h.reader.enabled, isFalse);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'pending permission startup is shared and only the newest step captures',
    (tester) async {
      late Map<String, dynamic> payload;
      final h = Harness((request) async {
        payload = jsonDecode(request.body) as Map<String, dynamic>;
        return reply(request, {
          'result': null,
          'redPositions': <int>[],
          'judgement': {
            'passed': true,
            'confirmed': true,
            'redWords': <String>[],
            'hint': '',
            'source': 'sse',
            'route': 'clear-pass',
          },
        });
      });
      try {
        h.session.cancel();
        final barrier = h.reader.startBarrier = Completer<void>();
        final first = h.session.begin('lesson', 'old', repeat);
        h.session.cancel();
        final second = h.session.begin('lesson', 'new', {
          'mode': 'repeat',
          'target': 'water',
        });
        await tester.pump();
        expect(h.reader.starts, 1);
        expect(h.reader.stops, 0);
        barrier.complete();
        await first;
        await second;
        expect(h.reader.text, 'water');
        expect(h.session.active.value, isTrue);
        await h.reader.speak('water');
        expect(payload['stepId'], 'new');
        expect(payload['asrTranscript'], 'water');
        expect(h.results.length, 1);
        expect(h.errors, isEmpty);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'a cancelled pending microphone start stays softly closed when it completes',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        h.session.cancel();
        final barrier = h.reader.startBarrier = Completer<void>();
        final starting = h.begin(fixed: true);
        h.session.cancel();
        barrier.complete();
        await starting;
        expect(h.reader.starts, 1);
        expect(h.reader.enabled, isTrue);
        expect(h.reader.text, '');
        expect(h.reader.playing, isTrue);
        expect(h.session.active.value, isFalse);
        expect(h.results, isEmpty);
        await h.begin(fixed: true);
        expect(h.reader.starts, 1);
        expect(h.session.active.value, isTrue);
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'microphone denial can retry without a stale shared startup future',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        h.session.cancel();
        h.reader.failStart = true;
        await expectLater(h.begin(fixed: true), throwsStateError);
        expect(h.reader.starts, 1);
        h.reader.failStart = false;
        await h.begin(fixed: true);
        expect(h.reader.starts, 2);
        expect(h.reader.enabled, isTrue);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, '');
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'a PCM interruption allows a fresh stream instead of waiting forever',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        await h.begin(fixed: true);
        // The real reader emits error before its asynchronous stop finishes.
        h.reader.onState('error', '麦克风中断，请重新开启');
        expect(h.reader.enabled, isTrue);
        expect(h.session.active.value, isFalse);
        expect(h.errors.single, '麦克风中断，请重新开启');
        await h.begin(fixed: true);
        expect(h.reader.starts, 2);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, '');
      } finally {
        h.dispose();
      }
    },
  );

  testWidgets(
    'disposing during permission startup releases once and ignores late completion',
    (tester) async {
      final h = Harness((request) async => reply(request, {}));
      try {
        h.session.cancel();
        final barrier = h.reader.startBarrier = Completer<void>();
        final starting = h.begin(fixed: true);
        h.session.dispose();
        await tester.pump();
        expect(h.reader.disposals, 1);
        expect(h.reader.stops, 1);
        barrier.complete();
        await starting;
        expect(h.reader.enabled, isFalse);
        expect(h.results, isEmpty);
        expect(h.errors, isEmpty);
        expect(h.reader.starts, 1);
      } finally {
        h.dispose();
      }
    },
  );

  for (final (fixed, egg) in [
    (true, 'snow'),
    (false, 'snow'),
    (true, 'comfort'),
    (false, 'comfort'),
    for (final egg in [
      'wish',
      'rain',
      'autumn',
      'lantern',
      'ocean',
      'bloom',
      'fish',
      'puppy',
    ])
      (false, egg),
  ]) {
    testWidgets(
      'V2 $egg result resumes the same microphone window for ${fixed ? 'fixed' : 'open'}',
      (tester) async {
        var calls = 0;
        final h = ReceiptHarness((request) async {
          calls++;
          final data = jsonDecode(request.body) as Map;
          expect(data['snowEasterEgg'], isTrue);
          expect(data['comfortEasterEgg'], isTrue);
          expect(data.keys, isNot(contains('audio')));
          expect(data['stepId'], 'turn');
          return reply(request, {'easterEgg': egg});
        }, enableSnowEasterEgg: true);
        try {
          await h.begin(fixed: fixed);
          h.reader.onTranscript?.call(egg == 'snow' ? 'Let it snow.' : 'noise');
          await h.speak(h.utterance());
          expect(calls, 1);
          final result = h.results.single;
          expect(result.snowEasterEgg, egg == 'snow');
          expect(result.comfortEasterEgg, egg == 'comfort');
          expect(
            result.magicEasterEgg,
            egg == 'snow' || egg == 'comfort' ? null : egg,
          );
          expect(result.stepId, 'turn');
          expect(result.confirmed, isFalse);
          expect(result.deferred, isFalse);
          expect(result.words, isEmpty);
          expect(h.session.transcript.value, isEmpty);
          expect(h.session.feedback.value, isEmpty);
          expect(h.session.active.value, isTrue);
          expect(h.reader.starts, 1);
        } finally {
          h.dispose();
        }
      },
    );
  }
}
