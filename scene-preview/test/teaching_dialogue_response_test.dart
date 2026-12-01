import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'teaching_trial_test.dart' show TrialFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reopening the microphone stays on the same question', () async {
    final f = TrialFixture('N26-U001-L04');
    addTearDown(f.close);
    await f.c.initialize();
    final step = f.c.steps.firstWhere((s) => s['responseBranches'] is List);
    await f.stage(step['id']);
    await f.c.reader.stop();
    f.c.waitForSpeech(f.c.epoch);
    expect(f.c.teachingCard!['speechInputUnavailable'], true);
    expect(f.c.teachingCard!['capturingSpeech'], false);
    final audioCount = f.avatar.played.length;
    await f.c.retrySpeechInput();
    expect(f.c.teachingCard!['speechInputUnavailable'], false);
    expect(f.c.teachingCard!['capturingSpeech'], true);
    expect(f.c.currentCard['id'], step['id']);
    expect(f.avatar.played.length, audioCount);
  });
  test(
    'each accepted answer plays and displays only its authored response',
    () async {
      final f = TrialFixture('N26-U001-L04');
      addTearDown(f.close);
      final c = f.c;
      await c.initialize();
      final steps = c.steps.where((s) => s['responseBranches'] is List);
      expect(steps, isNotEmpty);
      for (final step in steps) {
        for (final branch in step['responseBranches']) {
          await f.stage(step['id']);
          expect(c.teachingCard!['capturingSpeech'], true);
          final turnsPlayed = f.avatar.played.length;
          f.responses.add({
            'status': 'passed',
            'heard': branch['answers'].first,
            'responseBranch': branch['id'],
            'attempt': 'recorded-turn',
          });
          final gate = f.avatar.audio = Completer<void>();
          final turn = c.acceptUtterance(Uint8List(100));
          for (
            var n = 0;
            n < 100 && f.avatar.played.length == turnsPlayed;
            n++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          expect(c.teachingCard!['capturingSpeech'], false);
          expect(c.board, branch['afterBoard']);
          expect(c.liveTranscript, branch['answers'].first);
          expect(f.avatar.played.last['id'], branch['afterAudio'].first);
          f.avatar.audio = null;
          gate.complete();
          await turn;
          final responseCount = (branch['afterAudio'] as List).length;
          expect(
            f.avatar.played
                .skip(turnsPlayed)
                .take(responseCount)
                .map((a) => a['id']),
            branch['afterAudio'],
          );
        }
      }
    },
  );

  test(
    'uncertain and stale results cannot choose an object or advance',
    () async {
      final f = TrialFixture('N26-U001-L04');
      addTearDown(f.close);
      await f.c.initialize();
      final step = f.c.steps.firstWhere((s) => s['responseBranches'] is List);
      await f.stage(step['id']);
      for (final result in [
        {'status': 'unclear', 'heard': 'apple or banana?', 'message': '请再说一次。'},
        {
          'status': 'passed',
          'heard': step['answers'].first,
          'responseBranch': 'missing',
        },
      ]) {
        f.responses.add(result);
        await f.c.acceptUtterance(Uint8List(100));
        expect(f.c.currentCard['id'], step['id']);
        expect(f.c.teachingCard!['capturingSpeech'], true);
        expect(f.c.board, step['board']);
        expect(f.c.achievements, isEmpty);
        expect(f.saves.where((s) => s['outcome'] == 'passed'), isEmpty);
      }
      final nextBoard = f.c.steps[f.c.coursePosition + 1]['board'];
      final branch = (step['responseBranches'] as List).firstWhere(
        (branch) => !equals(nextBoard).matches(branch['afterBoard'], {}),
      );
      f.oralGate = Completer<void>();
      f.responses.add({
        'status': 'passed',
        'responseBranch': branch['id'],
        'attempt': 'late-turn',
        'heard': branch['answers'].first,
      });
      final late = f.c.acceptUtterance(Uint8List(100));
      f.c.navigateCourse(1);
      f.oralGate!.complete();
      await late;
      expect(f.c.board, equals(nextBoard));
      expect(f.c.board, isNot(equals(branch['afterBoard'])));
      expect(f.c.achievements, isEmpty);
    },
  );
}
