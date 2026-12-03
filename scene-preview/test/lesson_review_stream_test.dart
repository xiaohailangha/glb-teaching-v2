import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/lesson_review_stream.dart';

const _review =
    '莉莉，今天你用 Hi, I’m May. 练了初次见面的介绍，也在对话里试着回答了对方。'
    "下次再练 What's your name?，先听出示范的重音和语调，再保持同一节奏说一遍。\n\n"
    '遇到新同学时，先报上自己的名字，再用这句英文提问；开口时留意轻读、连读和尾音。'
    '同伴回答后，复述名字确认自己听到的内容。\n\n'
    '练自我介绍时，把名字放在一句的最后，让对方有时间听清。'
    '用课里的提问接着问同伴，问完停一下，听到回应后用英文打声招呼。'
    '如果想复习两句话，请同伴轮流演你和新朋友，让报名字和提问各练一轮。'
    '等听到对方开口再交换角色，把这一轮完整说完。';

const _offline =
    '辛苦了，今天可以先选一句印象最深的英语，照着课里的说法慢慢念一遍。'
    '接下来想象身边有一位新朋友，先和对方打个招呼，留一小会儿听听对方的回应。'
    '平时也可以在出门前给自己一点时间，把这个小对话轻轻说一遍，不用追求一口气说很长。'
    '等第一句顺口了，再把下一个表达接上去，一次练一小步就很好。';
const _serverFallback = '我们下次就从最顺口的那一句继续。$_offline';

void main() {
  for (final mode in ['complete', 'fallback', 'disconnect', 'forbidden']) {
    test(
      'decodes split UTF-8 and types $mode into the visible summary',
      () async {
        final wire = StreamController<List<int>>();
        addTearDown(() {
          if (!wire.isClosed) unawaited(wire.close());
        });
        final api = AuthApi(
          origin: Uri.parse('https://example.test'),
          client: MockClient.streaming((request, body) async {
            expect(request.headers['accept'], 'text/event-stream');
            return http.StreamedResponse(
              wire.stream,
              200,
              headers: {'content-type': 'text/event-stream; charset=utf-8'},
            );
          }),
        );
        addTearDown(api.dispose);
        final stream = LessonReviewStream();
        addTearDown(stream.dispose);
        final pending = stream.load(api, {}, offlineReview: () => _offline);
        void send(Map<String, String?> event) {
          final bytes = utf8.encode('data: ${jsonEncode(event)}\n\n');
          wire.add(bytes.sublist(0, 18));
          wire.add(bytes.sublist(18));
        }

        send({'delta': '莉莉，今天你用 '});
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(stream.value, isEmpty);
        stream.show();
        await Future<void>.delayed(const Duration(milliseconds: 122));
        expect(stream.value, startsWith('莉莉'));
        expect(stream.value, isNot(_review));

        if (mode == 'complete') {
          send({'review': _review, 'source': 'llm'});
        } else if (mode == 'fallback') {
          send({'review': _serverFallback, 'source': 'deterministic'});
        } else if (mode == 'forbidden') {
          send({'delta': '心里先'});
          send({'delta': '过一遍'});
          await Future<void>.delayed(const Duration(milliseconds: 122));
          expect(stream.value, isNot(contains('心里先过一遍')));
          send({
            'review': _review.replaceFirst('复述名字', '心里先过一遍'),
            'source': 'llm',
          });
        }
        unawaited(wire.close());
        await pending.timeout(const Duration(seconds: 2));
        final expected = switch (mode) {
          'complete' => _review,
          'fallback' => _serverFallback,
          _ => _offline,
        };
        final finished = Completer<void>();
        void onText() {
          if (stream.value == expected && !finished.isCompleted) {
            finished.complete();
          }
        }

        stream.addListener(onText);
        onText();
        await finished.future.timeout(const Duration(seconds: 5));
        stream.removeListener(onText);
        expect(stream.value, expected);
      },
    );
  }
}
