import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/teaching_engine_controller.dart';

import 'support/classroom_doubles.dart' show Reader;
import 'teaching_trial_test.dart' show TrialFixture;

void main() {
  for (final speech in [false, true]) {
    for (final intervention in ['pause', 'ipa']) {
      testWidgets('${speech ? "successful expression" : "narration"} keeps remaining automatic advance after $intervention', (tester) async {
        final f = TrialFixture('N26-U001-L04');
        final c = TeachingEngineController(
          api: f.api, avatar: f.avatar, id: f.id, onSelect: (_) async {},
          readerFactory: (_) => Reader(),
          feedbackDelay: const Duration(milliseconds: 400),
          narrationGap: const Duration(milliseconds: 400),
          now: tester.binding.clock.now,
        );
        addTearDown(() { c.dispose(); f.avatar.dispose(); f.api.dispose(); });
        await c.initialize();
        await c.reader.start();
        c.courseMode = true;
        c.coursePosition = speech ? 1 : 0;
        unawaited(c.enter());
        await tester.pump();
        if (speech) {
          expect(c.automaticState, 'waiting');
          unawaited(c.acceptUtterance(Uint8List(100)));
          await tester.pump();
          expect(c.automaticState, 'success');
        }
        final position = c.coursePosition;
        final spoken = f.answers;
        await tester.pump(const Duration(milliseconds: 100));
        if (intervention == 'pause') {
          c.pauseCourse();
          await tester.pump(const Duration(seconds: 1));
          expect(c.coursePosition, position);
          c.playCourse();
          await tester.pump();
        } else {
          final gate = Completer<void>();
          f.avatar.audio = gate;
          final preview = c.previewPhoneme('æ');
          await tester.pump();
          expect(f.avatar.played.last['symbol'], 'æ');
          await tester.pump(const Duration(seconds: 1));
          expect(c.coursePosition, position);
          f.avatar.audio = null;
          gate.complete();
          await tester.pump();
          // The preview future includes the resumed automatic transition.
          unawaited(preview);
        }
        expect(c.automaticState, isNot('waiting'), reason: 'A completed expression must not be requested again.');
        await tester.pump(const Duration(milliseconds: 299));
        expect(c.coursePosition, position, reason: 'Resume the remaining gap rather than advancing immediately.');
        await tester.pump(const Duration(milliseconds: 2));
        expect(c.coursePosition, position + 1);
        expect(f.answers, spoken);
        expect(c.automaticState, 'waiting');
      });
    }
  }
  testWidgets('manual navigation cancels an old advance and preserves returned listening pages', (tester) async {
    final f = TrialFixture('N26-U001-L04');
    final c = TeachingEngineController(
      api: f.api, avatar: f.avatar, id: f.id, onSelect: (_) async {},
      readerFactory: (_) => Reader(), narrationGap: const Duration(milliseconds: 400),
      now: tester.binding.clock.now,
    );
    addTearDown(() { c.dispose(); f.avatar.dispose(); f.api.dispose(); });
    await c.initialize();
    await c.reader.start();
    c.courseMode = true;
    unawaited(c.enter());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    c.navigateCourse(1);
    await tester.pump();
    c.navigateCourse(-1);
    await tester.pump();
    expect(c.coursePosition, 0);
    expect(c.automaticState, 'rest');
    await tester.pump(const Duration(seconds: 1));
    expect(c.coursePosition, 0);
    c.pauseCourse(); c.playCourse();
    await tester.pump(const Duration(seconds: 1));
    expect(c.coursePosition, 0);
  });
  for (final pair in [['N26-U039-L04', 'M310'], ['N26-U078-L07', 'H606']]) {
    testWidgets('${pair[1]} forward continues through the following listening page', (tester) async {
      final f = TrialFixture(pair[0]);
      final c = TeachingEngineController(
        api: f.api, avatar: f.avatar, id: f.id, onSelect: (_) async {},
        readerFactory: (_) => Reader(), now: tester.binding.clock.now,
        narrationGap: const Duration(milliseconds: 100),
      );
      addTearDown(() { c.dispose(); f.avatar.dispose(); f.api.dispose(); });
      await c.initialize(); await c.reader.start(); c.courseMode = true;
      c.coursePosition = c.steps.indexWhere((s) => s['id'] == pair[1]);
      unawaited(c.enter()); await tester.pump();
      expect(c.automaticState, 'rest');
      final held = c.coursePosition;
      c.navigateCourse(1);
      expect(c.coursePosition, held + 1, reason: 'The arrow immediately enters the adjacent page.');
      expect(c.teachingCard!['manualNavigation'], true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 101));
      expect(c.coursePosition, held + 2, reason: 'A forward listening page continues after its narration.');
      expect(c.currentCard['id'], pair[1] == 'M310' ? 'M312' : 'H608');
    });
    testWidgets('${pair[1]} retains its explicit hold after resume and IPA', (tester) async {
      final f = TrialFixture(pair[0]);
      final c = TeachingEngineController(
        api: f.api, avatar: f.avatar, id: f.id, onSelect: (_) async {},
        readerFactory: (_) => Reader(), now: tester.binding.clock.now,
      );
      addTearDown(() { c.dispose(); f.avatar.dispose(); f.api.dispose(); });
      await c.initialize(); await c.reader.start(); c.courseMode = true;
      c.coursePosition = c.steps.indexWhere((s) => s['id'] == pair[1]);
      expect(c.coursePosition, greaterThanOrEqualTo(0));
      expect(c.currentCard['holdAfter'], true);
      unawaited(c.enter()); await tester.pump();
      final held = c.coursePosition;
      expect(c.automaticState, 'rest');
      c.pauseCourse(); c.playCourse();
      await tester.pump(const Duration(seconds: 1));
      expect(c.coursePosition, held);
      await c.previewPhoneme('æ');
      await tester.pump(const Duration(seconds: 1));
      expect(c.coursePosition, held);
      expect(c.automaticState, 'rest');
    });
  }
}
