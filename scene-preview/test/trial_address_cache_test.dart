import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/trial_address_cache.dart';

void main() {
  final origin = Uri.parse('https://example.test');
  Map<String, dynamic> pack() => {
    'schema': 'snow-speaks.step-address/1',
    'lessonId': 'one',
    'clips': {
      for (final moment in [
        'opening',
        'early',
        'streak',
        'recovery',
        'closing',
      ])
        moment: [
          {
            'audio': {
              'url': '/api/auth/guided/address-audio/${'a' * 64}/$moment.mp3',
              'sha256': sha256.convert(moment.codeUnits).toString(),
              'bytes': moment.length,
            },
          },
        ],
    },
  };
  test('course selection stops queued optional requests; only a complete pack is ready', () async {
    var mayLoad = false;
    final pending = <String, Completer<http.Response>>{};
    final api = AuthApi(
      origin: origin,
      client: MockClient((request) {
        final name = request.url.path.split('/').last.split('.').first;
        return (pending[name] ??= Completer<http.Response>()).future;
      }),
    );
    final cache = TrialAddressCache(api);
    addTearDown(cache.dispose);
    addTearDown(api.dispose);
    cache.remember('one', pack());
    await cache.prefetch('one', mayLoad: () => mayLoad);
    expect(pending, isEmpty);
    expect(cache.ready('one'), isNull);
    mayLoad = true;
    final first = cache.prefetch('one', mayLoad: () => mayLoad);
    await Future<void>.delayed(Duration.zero);
    expect(pending.length, 3);
    mayLoad = false;
    for (final item in pending.entries) {
      item.value.complete(http.Response.bytes(item.key.codeUnits, 200));
    }
    await first;
    expect(pending.length, 3);
    expect(cache.ready('one'), isNull);
    mayLoad = true;
    final second = cache.prefetch('one', mayLoad: () => mayLoad);
    await Future<void>.delayed(Duration.zero);
    for (final item in pending.entries) {
      if (!item.value.isCompleted)
        item.value.complete(http.Response.bytes(item.key.codeUnits, 200));
    }
    await second;
    expect(pending.length, 5);
    expect((cache.ready('one')!['bytes'] as Map).length, 5);
  });
  test(
    'untrusted audio origins cannot receive authenticated nickname requests',
    () async {
      var calls = 0;
      final api = AuthApi(
        origin: origin,
        client: MockClient((_) async {
          calls++;
          return http.Response('', 200);
        }),
      );
      final cache = TrialAddressCache(api);
      addTearDown(cache.dispose);
      addTearDown(api.dispose);
      final source = pack();
      final clips = source['clips'] as Map;
      for (final list in clips.values) {
        ((list as List).single['audio'] as Map)['url'] =
            'https://other.invalid/private.mp3';
      }
      cache.remember('one', source);
      await cache.prefetch('one', mayLoad: () => true);
      expect(calls, 0);
      expect(cache.ready('one'), isNull);
    },
  );
}
