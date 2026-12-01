import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/presentation/live_speech_caption.dart';
import 'package:snow_speaks/features/lesson/presentation/trial_presentation.dart';
import 'package:snow_speaks/features/lesson/presentation/teaching_status_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';

import 'teaching_trial_test.dart' show TrialFixture;
import 'classroom_layout_rules_test.dart' show trialFrame, loadTrialFonts;

void main() {
  testWidgets('label shares transcript typography and first baseline while wrapped lines retain their indent', (tester) async {
    await loadTrialFonts();
    const text = 'We made a commitment to send the report on Friday.';
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 240, height: 64, child: LiveSpeechCaption(
        key: ValueKey('caption-bounds'), text: text, active: true, fontSize: 14,
      )),
    ))));
    await tester.pump(const Duration(milliseconds: 200));
    final label = find.byKey(const ValueKey('live-caption-label'));
    final body = find.byKey(const ValueKey('live-caption-text'));
    final labelWidget = tester.widget<Text>(label);
    final bodyWidget = tester.widget<Text>(body);
    expect(labelWidget.style!.fontSize, bodyWidget.style!.fontSize);
    expect(labelWidget.style!.fontFamily, bodyWidget.style!.fontFamily);
    expect(labelWidget.style!.height, bodyWidget.style!.height);
    expect(labelWidget.strutStyle, bodyWidget.strutStyle);
    RenderParagraph paragraph(Finder finder) => tester.renderObject<RenderParagraph>(find.descendant(of: finder, matching: find.byType(RichText)));
    final labelRender = paragraph(label);
    final bodyRender = paragraph(body);
    double baseline(RenderParagraph render) => render.localToGlobal(Offset(0, render.getDryBaseline(render.constraints, TextBaseline.alphabetic)!)).dy;
    expect(baseline(labelRender), closeTo(baseline(bodyRender), .01));
    expect(tester.getRect(body).left - tester.getRect(label).right, closeTo(8, .01));
    final boxes = bodyRender.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: text.length));
    final lineStarts = <double, double>{};
    for (final box in boxes) {
      lineStarts.update(box.top, (left) => left < box.left ? left : box.left, ifAbsent: () => box.left);
    }
    expect(lineStarts.length, 2);
    for (final left in lineStarts.values) {
      expect(left, closeTo(0, .5)); // Glyph bearings may be fractional; layout indentation stays zero.
    }
    final caret = tester.getRect(find.byKey(const ValueKey('live-caption-caret')));
    final bounds = tester.getRect(find.byKey(const ValueKey('caption-bounds')));
    expect(caret.left, greaterThanOrEqualTo(tester.getRect(body).left));
    expect(caret.right, lessThanOrEqualTo(bounds.right));
    expect(caret.top, greaterThanOrEqualTo(bounds.top));
    expect(caret.bottom, lessThanOrEqualTo(bounds.bottom));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'live text occupies its own reserved lane and stays visible during correction playback',
    (tester) async {
      await loadTrialFonts();
      const size = Size(844, 390);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final id in ['N26-U006-L04', 'N26-U084-L01']) {
        final f = TrialFixture(id);
        await f.c.initialize();
        f.c.courseMode = true;
        for (var i = 0; i < f.c.steps.length; i++) {
          f.c.coursePosition = i;
          f.c.prepareStage();
          if (!f.c.hasSpeechTarget) continue;
          f.c.playing = false;
          f.c.automaticReading = true;
          f.c.liveTranscript = 'I want an apple and a banana.';
          final layout = LessonLayout(size, safe: const EdgeInsets.fromLTRB(47, 0, 47, 21), teachingTrial: true);
          await tester.pumpWidget(MaterialApp(home: Scaffold(body: Stack(children: [
            trialFrame(f, size, safe: const EdgeInsets.fromLTRB(47, 0, 47, 21)),
            Positioned(
              left: layout.reading.left,
              right: layout.margin + LessonLayout.controlSize(size) * 2.2 + 12,
              bottom: layout.navigationBottom,
              height: 64,
              child: AnimatedBuilder(animation: f.c, builder: (context, _) => TeachingStatusPanel(controller: f.c)),
            ),
          ]))));
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull, reason: f.c.currentCard['id']);
          final caption = find.byKey(const ValueKey('trial-live-caption'));
          expect(caption, findsOneWidget);
          expect(
            tester.getRect(caption).bottom,
            lessThanOrEqualTo(369),
            reason: f.c.currentCard['id'],
          );
          expect(
            find.descendant(
              of: find.byKey(ValueKey('trial-board-${f.c.currentCard['id']}')),
              matching: caption,
            ),
            findsNothing,
          );
          expect(find.descendant(of: find.byKey(const ValueKey('teaching-status-lane')), matching: caption), findsOneWidget);
          f.c.playing = true;
          f.c.notifyListeners();
          await tester.pump();
          expect(
            find.descendant(
              of: caption,
              matching: find.text('I want an apple and a banana.'),
            ),
            findsOneWidget,
          );
        }
        await tester.pumpWidget(const SizedBox());
        f.close();
      }
    },
  );
  test('groups have stronger separation and English leads IPA', () {
    for (final size in [
      const Size(350, 230),
      const Size(600, 500),
      const Size(1000, 700),
    ]) {
      final t = TrialType(size);
      expect(t.sectionGap, t.gap * (t.compact ? 2 : 3.5));
      expect(t.sectionGap, greaterThan(t.gap));
      expect(t.word, greaterThan(t.ipa));
      expect(t.context, greaterThan(t.ipa));
    }
  });
  testWidgets(
    'captions type actual partial text, accept revisions, and dispose cleanly',
    (tester) async {
      Widget frame(String text, {bool reduced = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Scaffold(
            body: LiveSpeechCaption(text: text, active: true, fontSize: 18),
          ),
        ),
      );
      await tester.pumpWidget(frame('I can'));
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text('I can'), findsOneWidget);
      await tester.pumpWidget(frame('I can try.'));
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text('I can try.'), findsOneWidget);
      await tester.pumpWidget(frame('I could try.', reduced: true));
      expect(find.text('I could try.'), findsOneWidget);
      await tester.pumpWidget(frame('A longer unfinished recognition update'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    },
  );
}
