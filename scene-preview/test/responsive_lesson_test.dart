import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_scene/src/widgets/scene_tick_clock.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/domain/course_catalog.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';
import 'package:snow_speaks/features/lesson/presentation/ipa_text.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_navigation.dart';

class LayoutController extends LessonController {
  final sounds = <String>[];
  @override
  void previewIpa(String symbol) => sounds.add(symbol);
  @override
  String reviewIpa(String word) => word == 'apple' ? '/ˈæp.əl/' : '';
}

void main() {
  test('resumed scene renders immediately after several minutes and repeated ticker restarts', () {
    final clock = SceneTickClock();
    var elapsed = clock.normalize(const Duration(minutes: 5));
    expect(clock.isDue(elapsed, 60), true);
    expect(clock.isDue(elapsed, 60), false);
    clock.restart(); // autoTick off on leaving the page.
    clock.restart(); // autoTick on on returning.
    elapsed = clock.normalize(Duration.zero);
    expect(elapsed, const Duration(minutes: 5));
    expect(clock.isDue(elapsed, 60), true);
    elapsed = clock.normalize(const Duration(milliseconds: 17));
    expect(clock.isDue(elapsed, 60), true);
    clock.restart();
    expect(clock.isDue(clock.normalize(Duration.zero), 30), true);
    expect(
      clock.normalize(const Duration(seconds: 1)),
      greaterThan(const Duration(minutes: 5)),
    );
  });
  test(
    'unexpected raw ticker rollback also clears the old pacing deadline',
    () {
      final clock = SceneTickClock();
      clock.isDue(clock.normalize(const Duration(minutes: 2)), 60);
      expect(clock.isDue(clock.normalize(Duration.zero), 60), true);
    },
  );
  testWidgets(
    'IPA colors separate whole diphthongs and each playable target is at least 44 pixels',
    (tester) async {
      final c = LayoutController();
      addTearDown(c.dispose);
      for (final compact in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: IpaText(
                '/aɪ/ /eɪ/ /əʊ/ /tʃ/',
                controller: c,
                compact: compact,
                minimumTargetHeight: 44,
                style: const TextStyle(fontSize: 24),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final symbol in ['aɪ', 'eɪ', 'əʊ']) {
          await tester.tap(find.text(symbol));
          expect(c.sounds.last, symbol);
          expect(
            tester
                .getSize(
                  find
                      .ancestor(
                        of: find.text(symbol),
                        matching: find.byType(InkWell),
                      )
                      .first,
                )
                .height,
            greaterThanOrEqualTo(44),
          );
        }
        expect(find.text('a'), findsNothing);
        expect(find.text('ɪ'), findsNothing);
        expect(find.text('tʃ'), findsOneWidget);
        expect(find.text('ʃ'), findsNothing);
        final colors = ['aɪ', 'eɪ', 'əʊ']
            .map(
              (symbol) => tester.widget<Text>(find.text(symbol)).style!.color,
            )
            .toSet();
        expect(
          colors.length,
          greaterThan(1),
          reason:
              'Compact teaching IPA must retain multiple sound-unit colors.',
        );
      }
    },
  );
  testWidgets(
    'navigation targets grow with the viewport and stay clear of the text',
    (tester) async {
      final c = LayoutController()..coursePosition = 4;
      addTearDown(c.dispose);
      for (final size in [const Size(390, 844), const Size(1920, 1080)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomRight,
                  child: LessonNavigation(controller: c),
                ),
              ),
            ),
          ),
        );
        final control = find.bySemanticsLabel('跳过当前小段');
        final actual = tester.getSize(control);
        expect(actual.width, greaterThanOrEqualTo(56));
        expect(actual.height, greaterThanOrEqualTo(56));
        expect(actual.width, LessonLayout.controlSize(size));
        final layout = LessonLayout(size);
        expect(
          size.height - layout.reading.bottom,
          greaterThanOrEqualTo(actual.height + 16),
        );
      }
    },
  );
}
