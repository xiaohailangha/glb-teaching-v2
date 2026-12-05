import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/step_asset_reader.dart';
import 'package:snow_speaks/features/lesson/application/trial_feedback_bank.dart';

class _Reader extends StepAssetReader {
  final calls = <String>[];
  final content = <String, Uint8List>{};
  Completer<void>? shardGate;

  @override
  Future<Uint8List> read(String relativePath) async {
    calls.add(relativePath);
    if (relativePath.startsWith('pools/')) await shardGate?.future;
    return content[relativePath]!;
  }

  Map<String, Object> put(String path, Object value) {
    final bytes = content[path] = Uint8List.fromList(
      utf8.encode(jsonEncode(value)),
    );
    return {
      'path': path,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    };
  }
}

Map<String, Object> _clip(String category, int item) => {
  'id': '$category-$item',
  'audio': {'sha256': '$category-$item'},
  'visemes': [0, 0, .125, 7, .25, 0],
};

Map _install(_Reader reader) => reader.put('feedback-pools.json', {
  'schema': 'snow-speaks.step-feedback-pools/2',
  'pools': {
    for (final name in TrialFeedbackBank.coreCategories)
      name: [for (var i = 0; i < 5; i++) _clip(name, i)],
  },
  'lazyPools': {
    for (final name in TrialFeedbackBank.categories.where(
      (name) => !TrialFeedbackBank.coreCategories.contains(name),
    ))
      name: reader.put('pools/$name.json', {
        'schema': 'snow-speaks.step-feedback-category/1',
        'category': name,
        'clips': [_clip(name, 1), _clip(name, 2)],
      }),
  },
});

void main() {
  test('catalog load warms nothing and entry decodes only the eight queued core heads', () async {
    final reader = _Reader();
    final bank = TrialFeedbackBank(reader);
    addTearDown(bank.dispose);
    final index = _install(reader);
    await bank.load(index);
    expect(reader.calls, ['feedback-pools.json']);
    final expected = [
      for (final name in TrialFeedbackBank.warmCategories)
        ...bank.deck!.upcoming(name, 2).map((clip) => clip['id']),
    ];
    final actual = [];
    Future<void> prepare(Map audio) async => actual.add(audio['sha256']);
    await Future.wait([bank.warmCore(prepare), bank.warmCore(prepare)]);
    await bank.warmCore(prepare);
    expect(actual, expected);
    expect(actual, hasLength(8));
    expect(reader.calls, ['feedback-pools.json']);
  });

  test('optional shard downloads only on first use and concurrent callers share the verified result', () async {
    final reader = _Reader();
    final bank = TrialFeedbackBank(reader);
    addTearDown(bank.dispose);
    await bank.load(_install(reader));
    const name = 'wishEasterEgg', file = 'pools/$name.json';
    expect(bank.deck!.reserve(name), isNull);
    reader.shardGate = Completer<void>();
    final first = bank.ensureCategory(name);
    expect(first, isNotNull);
    expect(bank.ensureCategory(name), same(first));
    expect(bank.deck!.reserve('correct'), isNotNull);
    expect(reader.calls, ['feedback-pools.json', file]);
    reader.shardGate!.complete();
    await first;
    expect(bank.ensureCategory(name), isNull);
    final choice = bank.deck!.reserve(name)!;
    expect(choice.clip['visemes'], [
      {'time': 0, 'id': 0},
      {'time': .125, 'id': 7},
      {'time': .25, 'id': 0},
    ]);
    expect(choice.commit(), isTrue);
    expect(bank.deck!.next(name)!['id'], isNot(choice.clip['id']));
    expect(reader.calls, hasLength(2));
  });

  test(
    'corrupt shard is never admitted and the next trigger can retry',
    () async {
      final reader = _Reader();
      final bank = TrialFeedbackBank(reader);
      addTearDown(bank.dispose);
      await bank.load(_install(reader));
      const name = 'leoPoke', file = 'pools/$name.json';
      final valid = reader.content[file]!;
      reader.content[file] = Uint8List(valid.length);
      await bank.ensureCategory(name);
      expect(bank.deck!.next(name), isNull);
      reader.content[file] = valid;
      await bank.ensureCategory(name);
      expect(bank.deck!.next(name), isNotNull);
      expect(reader.calls.where((call) => call == file), hasLength(2));
    },
  );
}
