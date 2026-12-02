import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/presentation/live_speech_caption.dart';
import 'package:snow_speaks/features/lesson/presentation/trial_presentation.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';

import 'support/classroom_fonts.dart';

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
