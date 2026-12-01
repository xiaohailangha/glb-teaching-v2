import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/core/avatar/scene/live_transcript.dart';

void main() {
  test(
    'partial text bypasses a slow upload and stale replies cannot erase it',
    () async {
      final firstChunk = Completer<void>(),
          release = Completer<void>(),
          partial = Completer<void>();
      final heard = <String>[], sizes = <int>[];
      final client = MockClient((r) async {
        expect(r.url.path, '/api/auth/learning/live-transcript');
        final action = r.url.queryParameters['live'];
        expect(
          r.url.queryParameters['language'],
          action == 'start' ? 'en' : null,
        );
        if (action == 'start')
          return http.Response('{"id":"test-session"}', 200);
        if (action == 'chunk') {
          sizes.add(r.bodyBytes.length);
          if (sizes.length == 1) {
            firstChunk.complete();
            await release.future;
          }
          return http.Response('{"text":"","revision":0}', 200);
        }
        if (action == 'poll')
          return http.Response('{"text":"I want","revision":1}', 200);
        if (action == 'end')
          return http.Response('{"text":"I want an apple.","revision":2}', 200);
        return http.Response('{}', 200);
      });
      final live = LiveTranscript(
        (p) => Uri.parse('https://test.invalid$p'),
        (text) {
          heard.add(text);
          if (!partial.isCompleted) partial.complete();
        },
        httpClient: client,
        path: '/api/auth/learning/live-transcript',
        language: 'en',
        pollInterval: const Duration(milliseconds: 10),
      );
      live.add(Uint8List(6400));
      await firstChunk.future;
      for (var i = 0; i < 10; i++) {
        live.add(Uint8List(6400));
      }
      await partial.future.timeout(const Duration(seconds: 1));
      expect(heard, [
        'I want',
      ]); // Still recording/uploading; finish has not been called.
      release.complete();
      expect(await live.finish(), 'I want an apple.');
      expect(heard, ['I want', 'I want an apple.']);
      expect(sizes.reduce((a, b) => a + b), 70400);
      expect(sizes.length, 3);
    },
  );
  test(
    'cancel drops pending poll results and stops scheduling requests',
    () async {
      final pending = Completer<http.Response>(), entered = Completer<void>();
      var polls = 0;
      final heard = <String>[];
      final client = MockClient((r) async {
        if (r.url.queryParameters['live'] == 'start')
          return http.Response('{"id":"test"}', 200);
        if (r.url.queryParameters['live'] == 'poll') {
          polls++;
          entered.complete();
          return pending.future;
        }
        return http.Response('{}', 200);
      });
      final live = LiveTranscript(
        (p) => Uri.parse('https://test.invalid$p'),
        heard.add,
        httpClient: client,
        pollInterval: const Duration(milliseconds: 10),
      );
      await entered.future;
      live.cancel();
      pending.complete(
        http.Response(jsonEncode({'text': 'late', 'revision': 1}), 200),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(heard, isEmpty);
      expect(polls, 1);
    },
  );
}
