import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';
import 'package:snow_speaks/features/lesson/application/step_address_prefix.dart';

void main() {
  test(
    'one caption and one continuous viseme track use the actual decoded offset',
    () {
      final prefix = StepAddressPrefix('小雪', 'nick', Uint8List(5), [
        {'time': 0.0, 'id': 0},
        {'time': 0.125, 'id': 2},
        {'time': 0.53, 'id': 4},
        {'time': 0.55, 'id': 0},
      ]);
      final body = <String, dynamic>{
        'id': 'praise-04',
        'audio': {'sha256': 'public-body'},
        'speech': {'lang': 'zh', 'text': '太棒了！'},
        'captionTimeline': [
          [0, '太棒了！'],
        ],
        'visemes': [
          {'time': 0.0, 'id': 6},
          {'time': .17, 'id': 3},
          {'time': .55, 'id': 0},
        ],
      };
      const decodedName = .51;
      const bodyStart = decodedName + stepAddressGapSeconds;
      final composite = prefix.applyTo(
        body,
        nameSeconds: decodedName,
        bodyStart: bodyStart,
      );
      expect(composite['id'], 'praise-04');
      expect(composite['audio'], same(body['audio']));
      expect(composite['captionTimeline'], [
        [0, '小雪，太棒了！'],
      ]);
      expect(composite['speech']['text'], '小雪，太棒了！');
      final cues = (composite['visemes'] as List).cast<Map>();
      expect(cues.map((cue) => cue['id']), [0, 2, 0, 6, 3, 0]);
      expect(cues[2]['time'], decodedName);
      expect(cues[3]['time'], closeTo(.59, 1e-9));
      expect(cues[4]['time'], closeTo(.76, 1e-9));
      expect(cues[5]['time'], closeTo(1.14, 1e-9));
      expect(body['speech']['text'], '太棒了！');
    },
  );
}
