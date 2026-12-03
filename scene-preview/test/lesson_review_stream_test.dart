import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/lesson_review_stream.dart';

const _review =
    '莉莉，今天你用 Hi, I’m May. 练了初次见面的介绍，也在对话里试着回答了对方。'
    "下次可以再练 What's your name?，说完后稍微停一下，留时间听见对方的回答。"
    '平时遇到一位新同学，可以先微笑着说出自己的名字，再用这句英文问对方。'
    '如果一个人练习，就对着镜子完成这两句话，或先跟熟悉的朋友试一次，把开头说得更自然。'
    '说慢一点也没关系，先把意思自然地表达出来就好。';

const _offline =
    '辛苦了，今天可以先选一句印象最深的英语，照着课里的说法慢慢念一遍。'
    '接下来想象身边有一位新朋友，先和对方打个招呼，留一小会儿听听对方的回应。'
    '平时也可以在出门前给自己一点时间，把这个小对话轻轻说一遍，不用追求一口气说很长。'
    '等第一句顺口了，再把下一个表达接上去，一次练一小步就很好。';
const _serverFallback = '我们下次就从最顺口的那一句继续。$_offline';

void main() {
  for (final mode in ['complete', 'fallback', 'disconnect']) {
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
