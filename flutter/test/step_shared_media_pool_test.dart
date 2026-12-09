import 'package:flutter_test/flutter_test.dart';

import '../lib/core/avatar/scene/step_shared_media_pool.dart';

void main() {
  test(
    'shared feedback/IPA retention is byte-bounded and retires on real exit',
    () {
      final pool = StepSharedMediaPool<Object>(maximumBytes: 10);
      final a = Object(), b = Object(), c = Object();
      pool.put('a', a, 4);
      pool.put('b', b, 4);
      expect(pool.get('a'), same(a));
      pool.put('c', c, 4);
      expect(pool.get('b'), isNull);
      expect(pool.get('a'), same(a));
      expect(pool.bytes, 8);
      pool.put('too-large', Object(), 11);
      expect(pool.length, 2);
      pool.clear();
      expect(pool.bytes, 0);
      expect(pool.length, 0);
    },
  );
}
