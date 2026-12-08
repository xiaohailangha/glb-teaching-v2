import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/features/lesson/application/trial_wake_listener.dart';

void main() {
  final origin = Uri.parse('https://example.test');
  final frame = Uint8List(1024);
  void push(TrialWakeListener wake, int frames, double probability) {
    for (var i = 0; i < frames; i++) {
      wake.add(frame, probability);
    }
  }

  test('automatic wake waits for speech and 450 ms of silence', () async {
    final requests = <http.Request>[], received = <String>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{"egg":"snow"}', 200);
    });
    final wake = TrialWakeListener(
      origin: origin,
      client: client,
      onEgg: received.add,
      manualOnly: false,
    );
    addTearDown(wake.dispose);
    push(wake, 200, .1);
    push(wake, 14, .9);
    push(wake, 15, .1);
    expect(requests, isEmpty);
    push(wake, 20, .9);
    push(wake, 14, .1);
    expect(requests, isEmpty);
    push(wake, 1, .1);
    await Future<void>.delayed(Duration.zero);
    expect(received, ['snow']);
    expect(requests.single.url.path, '/api/auth/guided/trial-wake');
    expect(requests.single.headers['Content-Type'], 'application/octet-stream');
    expect(requests.single.bodyBytes.length, 20480);
    push(wake, 126, .9);
    push(wake, 100, .1);
    expect(requests, hasLength(1));
  });

  test(
    'manual wake needs a hold and clears on pause or teacher playback',
    () async {
      var now = DateTime(2026, 12, 8), posted = 0;
      final result = Completer<http.Response>(), received = <String>[];
      final client = MockClient((_) {
        posted++;
        return result.future;
      });
      final wake = TrialWakeListener(
        origin: origin,
        client: client,
        onEgg: received.add,
        manualOnly: true,
        clock: () => now,
      );
      addTearDown(wake.dispose);
      push(wake, 30, .9);
      expect(posted, 0);
      expect(wake.beginHold(), isTrue);
      push(wake, 20, .9);
      wake.setTeacherPlaying(true);
      wake.endHold(submit: true);
      expect(posted, 0);
      wake.setTeacherPlaying(false);
      expect(wake.beginHold(), isFalse);
      now = now.add(const Duration(milliseconds: 300));
      expect(wake.beginHold(), isTrue);
      push(wake, 20, .9);
      wake.endHold(submit: true);
      await Future<void>.delayed(Duration.zero);
      expect(posted, 1);
      wake.setPaused(true);
      result.complete(http.Response('{"egg":"snow"}', 200));
      await Future<void>.delayed(Duration.zero);
      expect(received, isEmpty);
    },
  );
}
