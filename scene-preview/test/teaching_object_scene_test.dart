import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';
import 'package:snow_speaks/features/lesson/presentation/teaching_engine_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/teaching_status_panel.dart';

import 'classroom_layout_rules_test.dart' show loadTrialFonts, trialFrame;
import 'teaching_trial_test.dart' show TrialFixture;

void main() {
  testWidgets('spoken focus changes without shifting the paired sentences', (
    tester,
  ) async {
    await loadTrialFonts();
    const size = Size(832, 364);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final f = TrialFixture('N26-U001-L04');
    await f.c.initialize();
    f.c.courseMode = true;
    f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == 'F401');
    f.c.prepareStage();
    final cues = f.c.currentCard['audioFocus'] as Map;
    final sentences = find.byWidgetPredicate(
      (w) => w is LearningText && w.text.startsWith('I want '),
    );
    f.c.playing = true;
    await tester.pumpWidget(
      trialFrame(f, size, safe: const EdgeInsets.fromLTRB(47, 0, 47, 21)),
    );
    List<Rect>? firstRects;
    for (final entry in cues.entries) {
      f.c.activeAudioId = entry.key;
      f.c.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(sentences, findsNWidgets(2));
      final rects = [
        for (var i = 0; i < 2; i++) tester.getRect(sentences.at(i)),
      ];
      expect(rects.first.left, rects.last.left);
      if (firstRects != null) expect(rects, firstRects);
      firstRects = rects;
      final highlighted = <String>{};
      for (var i = 0; i < 2; i++) {
        final text = tester.widget<Text>(
          find.descendant(
            of: sentences.at(i),
            matching: find.byKey(const ValueKey('learning-shaped-text')),
          ),
        );
        for (final span
            in (text.textSpan as TextSpan).children!.whereType<TextSpan>()) {
          if (span.style?.decoration == TextDecoration.underline) {
            highlighted.add(span.text!.toLowerCase());
          }
        }
      }
      expect(highlighted, Set<String>.from(entry.value as List));
    }
    expect(cues.length, greaterThanOrEqualTo(2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    f.close();
  });

  testWidgets(
    'both choices and the correction show the configured objects; recording indicator follows capture',
    (tester) async {
      await loadTrialFonts();
      final f = TrialFixture('N26-U001-L04');
      await f.c.initialize();
      f.c.courseMode = true;
      for (final id in ['F402', 'F403']) {
        f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == id);
        f.c.prepareStage();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(child: TeachingEnginePanel(controller: f.c)),
                  SizedBox(
                    height: 64,
                    child: TeachingStatusPanel(controller: f.c),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        final fruit = (String name) =>
            find.byKey(ValueKey('teaching-object-$name'));
        expect(fruit('apple'), findsOneWidget);
        if (id == 'F402') expect(fruit('banana'), findsOneWidget);
        if (id == 'F403') expect(fruit('banana'), findsNothing);
        for (final branch in f.c.currentCard['responseBranches']) {
          f.c.board = List.of(branch['afterBoard']);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: TeachingEnginePanel(controller: f.c)),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          final row = f.c.board.firstWhere((b) => b['kind'] == 'objects');
          final selected =
              row['selected'] ?? (row['objects'] as List).single['asset'];
          expect(fruit(selected), findsOneWidget);
          expect(fruit(selected == 'apple' ? 'banana' : 'apple'), findsNothing);
        }
      }
      final mic = find.byKey(const ValueKey('answer-microphone'));
      f.c.automaticState = 'waiting';
      f.c.reader.enabled = false;
      f.c.reader.playing = false;
      f.c.playing = false;
      Future<void> status() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TeachingStatusPanel(controller: f.c)),
          ),
        );
      }

      await status();
      expect(mic, findsNothing);
      f.c.reader.enabled = true;
      await status();
      expect(mic, findsOneWidget);
      f.c.automaticFeedback = '我拿的是苹果。你想换成什么水果？';
      await status();
      expect(find.text(f.c.automaticFeedback), findsOneWidget);
      f.c.automaticState = 'processing';
      await status();
      expect(mic, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      f.c.reader.enabled = false;
      await f.c.runQueue([], 'listen', f.c.epoch);
      await status();
      expect(find.byKey(const ValueKey('retry-speech-input')), findsOneWidget);
      expect(mic, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      f.close();
    },
  );
}
