import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/core/avatar/scene/automatic_reader.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/speaking_session.dart';

const open = <String, dynamic>{
  'mode': 'open',
  'modelAnswers': ['A pen, please.'],
  'replyKeys': ['hand_over_pen'],
};
const repeat = <String, dynamic>{'mode': 'repeat', 'target': 'pen'};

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
  int starts = 0, stops = 0, disposals = 0;
  Completer<void>? startBarrier;

  @override
  Future<void> start() async {
    starts++;
    await startBarrier?.future;
    if (disposals > 0) return;
    enabled = !failStart;
    onState(failStart ? 'error' : 'listening', failStart ? '请允许麦克风' : '');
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

void main() {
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

  testWidgets(
    'speech already in flight at the narration boundary delays the hint',
    (tester) async {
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
        expect(h.session.modelAnswer.value, '');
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
        expect(h.results, isEmpty);
      } finally {
        h.dispose();
      }
    },
  );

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
          h.session.resumeAfterModel(tokens.last);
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
        h.session.resumeAfterModel(token);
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
    'raw assessment without authoritative repeat judgement cannot advance',
    (tester) async {
      final h = Harness((request) async => reply(request, {'result': null}));
      try {
        await h.begin(fixed: true);
        await h.reader.speak('pen');
        expect(h.results, isEmpty);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, '这次暂时没确认，再说一次。');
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
        expect(h.results, isEmpty);
        expect(h.session.active.value, isTrue);
        expect(h.session.feedback.value, contains('暂时没确认'));
      } finally {
        h.dispose();
      }
    });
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
}
