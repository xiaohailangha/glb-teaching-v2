import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:snow_speaks/features/lesson/presentation/adult_course_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/ipa_text.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';

import 'teaching_trial_test.dart' show TrialFixture, content;

Future<void> loadTrialFonts() async {
  for (final f in {
    'NotoSansSC': 'assets/fonts/NotoSansSC-ui.ttf',
    'NotoSansIPA': 'assets/fonts/NotoSans-IPA.ttf',
  }.entries) {
    await (FontLoader(f.key)..addFont(rootBundle.load(f.value))).load();
  }
}

Widget trialFrame(
  TrialFixture f,
  Size size, {
  EdgeInsets safe = EdgeInsets.zero,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: size, padding: safe),
    child: Scaffold(
      backgroundColor: const Color(0xFF55595B),
      body: Stack(
        children: [
          Positioned.fromRect(
            rect: LessonLayout(size, safe: safe, teachingTrial: true).reading,
            child: AnimatedBuilder(
              animation: f.c,
              builder: (context, _) => AdultCoursePanel(controller: f.c),
            ),
          ),
        ],
      ),
    ),
  ),
);
void main() {
  testWidgets('vocabulary pagination is measured before summary so progress does not jump', (tester) async {
    await loadTrialFonts();tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(844,390);
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    for(final lesson in content['lessons'] as List){
      final f=TrialFixture(lesson['id']);await f.c.initialize();
      await tester.pumpWidget(trialFrame(f,const Size(844,390),safe:const EdgeInsets.fromLTRB(47,0,47,21)));await tester.pump();
      final pageSize=f.c.reviewPageSize;
      f.c.coursePosition=f.c.steps.length-1;f.c.prepareStage();f.c.notifyListeners();await tester.pump();await tester.pump();
      final progress=f.c.courseProgress;expect(progress,lessThan(1));
      f.c.navigateCourse(1);await tester.pump();await tester.pump();
      expect(f.c.reviewPageSize,pageSize,reason:lesson['id']);
      expect(f.c.courseProgress,greaterThan(progress));
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());f.close();
    }
  });
  testWidgets('complex correction phrases fit the minimum safe landscape', (tester) async {
    await loadTrialFonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final id in ['N26-U057-L06','N26-U071-L03','N26-U084-L08']) {
      final f = TrialFixture(id);
      await f.c.initialize();
      f.c.courseMode = true;
      for (var i = 0; i < f.c.steps.length; i++) {
        final card = f.c.steps[i];
        f.c.coursePosition = i;
        f.c.prepareStage();
        for (final rule in card['correctionRules'] as List) {
          f.c.repair = {'target':rule['target'],'original':card['display'],
            'type':rule['type'],'word':rule['expectedWord'],'index':0};
          f.c.automaticFeedback = content['messages'][rule['messageKey']] as String;
          await tester.pumpWidget(trialFrame(f, const Size(844,390),
            safe: const EdgeInsets.fromLTRB(47,0,47,21)));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$id ${card['id']} ${rule['target']}');
          expect(find.byType(Scrollable), findsNothing);
        }
      }
      await tester.pumpWidget(const SizedBox());
      f.close();
    }
  });
  testWidgets('every vocabulary page keeps each word class on its word line', (
    tester,
  ) async {
    await loadTrialFonts();
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final course in (content['lessons'] as List).map((l) => l['id'] as String)) {
      final f = TrialFixture(course);
      await f.c.initialize();
      f.c.courseMode = true;
      f.c.coursePosition = f.c.steps.length - 1;
      f.c.prepareStage();
      for (final size in [const Size(844, 390), const Size(1440, 810)]) {
        tester.view.physicalSize = size;
        final seen = <String>{};
        f.c.reviewPage = 1;
        await tester.pumpWidget(trialFrame(f, size));
        await tester.pump();
        for (var page = 1; page < f.c.reviewPageCount; page++) {
          f.c.reviewPage = page;
          f.c.notifyListeners();
          await tester.pump();
          expect(tester.takeException(), isNull);
          for (final e in find.byType(LearningText).evaluate()) {
            final word = e.widget as LearningText;
            seen.add(word.text);
            final label = f.c.teachingWordClass(word.text);
            expect(label, isNotNull, reason: word.text);
            final paragraph = tester.renderObject<RenderParagraph>(
              find
                  .descendant(
                    of: find.byWidget(word),
                    matching: find.byType(RichText),
                  )
                  .first,
            );
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: word.text.length),
            );
            final labelRect = tester.getRect(
              find.descendant(
                of: find.byWidget(word),
                matching: find.text(label!),
              ),
            );
            expect(
              labelRect.top,
              lessThan(
                paragraph.localToGlobal(Offset.zero).dy + boxes.first.bottom,
              ),
              reason: '$course ${word.text} at $size',
            );
          }
        }
        expect(seen, containsAll(f.c.courseReviewWords));
      }
      await tester.pumpWidget(const SizedBox());
      f.close();
    }
  });
  testWidgets(
    'all authored boards and after examples fit real landscape fonts with no reading scrollbar',
    (tester) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final failures = <String>[];
      for (final id in (content['lessons'] as List).map((l) => l['id'] as String)) {
        final f = TrialFixture(id);
        await f.c.initialize();
        f.c.courseMode = true;
        for (final size in [
          const Size(844, 390),
          const Size(1180, 820),
          const Size(1920, 1080),
        ]) {
          tester.view.physicalSize = size;
          for (var i = 0; i < f.c.steps.length; i++) {
            f.c.coursePosition = i;
            f.c.prepareStage();
            for (final after in [
              false,
              if (f.c.currentCard['afterBoard'] != null) true,
            ]) {
              if (after) f.c.board = List.of(f.c.currentCard['afterBoard']);
              await tester.pumpWidget(
                trialFrame(
                  f,
                  size,
                  safe: size.width == 844
                      ? const EdgeInsets.fromLTRB(47, 0, 47, 21)
                      : EdgeInsets.zero,
                ),
              );
              await tester.pump();
              final error = tester.takeException();
              if (error != null) {
                failures.add(
                  '$id ${f.c.currentCard['id']} $size after=$after: $error',
                );
              }
              if (f.c.currentCard['summary'] == true) {
                expect(find.byKey(const ValueKey('lesson-summary-scroll')), findsOneWidget);
              } else {
                expect(find.byType(Scrollable), findsNothing);
              }
              // SVG uses a FittedBox internally to fit its illustration. No
              // enclosing board, text or interactive control may be scaled.
              final imageFitters = find.descendant(
                of: find.byType(SvgPicture), matching: find.byType(FittedBox),
              ).evaluate().toSet();
              expect(find.byType(FittedBox).evaluate().where((e) => !imageFitters.contains(e)), isEmpty);
              for (final e in find.byType(LearningText).evaluate()) {
                final word = e.widget as LearningText;
                final label = f.c.teachingWordClass(word.text);
                if (label == null) continue;
                expect(
                  word.trailing,
                  isNotNull,
                  reason:
                      '${f.c.currentCard['id']} ${word.text}: missing word class',
                );
                final paragraph = tester.renderObject<RenderParagraph>(
                  find
                      .descendant(
                        of: find.byWidget(word),
                        matching: find.byType(RichText),
                      )
                      .first,
                );
                final boxes = paragraph.getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: word.text.length),
                );
                final labelRect = tester.getRect(
                  find.descendant(
                    of: find.byWidget(word),
                    matching: find.text(label),
                  ),
                );
                final origin = paragraph.localToGlobal(Offset.zero);
                final matchingIpa = find.byWidgetPredicate((w) => w is IpaText &&
                    w.text == f.c.reviewIpa(word.text));
                if (matchingIpa.evaluate().isNotEmpty) {
                  final ipaSize = tester.widget<IpaText>(matchingIpa.first).style?.fontSize;
                  if (ipaSize != null) expect(paragraph.text.style?.fontSize,
                    greaterThan(ipaSize), reason: '${f.c.currentCard['id']} ${word.text}: English must stay larger than IPA');
                }
                expect(
                  labelRect.top,
                  lessThan(origin.dy + boxes.first.bottom),
                  reason:
                      '${f.c.currentCard['id']} ${word.text}: class label wrapped',
                );
              }
              for (final removed in [
                '例句',
                '关键词',
                '已认识',
                '当前重点',
                '名词短语',
                '完整小句',
              ]) {
                expect(find.text(removed), findsNothing);
              }
              if (f.c.currentCard['summary'] != true) {
                final header = tester.getRect(
                  find.byKey(const ValueKey('trial-course-header')),
                );
                final original = jsonEncode(f.c.teachingCard!['board']);
                f.c.playing = true;
                f.c.activeAudioLanguage = 'en';
                f.c.activeAudioText = 'another clip';
                f.c.notifyListeners();
                await tester.pump();
                expect(
                  tester.getRect(
                    find.byKey(const ValueKey('trial-course-header')),
                  ),
                  header,
                );
                expect(jsonEncode(f.c.teachingCard!['board']), original);
                f.c.playing = false;
              }
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
        f.close();
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
  );
  testWidgets(
    'word and IPA are always vertically separated, including focus and the complete vocabulary',
    (tester) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = TrialFixture('N26-U006-L04');
      await f.c.initialize();
      f.c.courseMode = true;
      for (final id in ['A01', 'A02', 'A03', 'A08']) {
        f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == id);
        f.c.prepareStage();
        await tester.pumpWidget(trialFrame(f, const Size(844, 390)));
        await tester.pump();
        for (final element in find.byType(IpaText).evaluate()) {
          final widget = element.widget as IpaText,
              ipaRect = tester.getRect(find.byWidget(widget));
          expect(ipaRect.height, greaterThanOrEqualTo(35.99));
          if (widget.singleLine) {
            for (final chip
                in find
                    .descendant(
                      of: find.byWidget(widget),
                      matching: find.byType(DecoratedBox),
                    )
                    .evaluate()) {
              expect(
                tester.getRect(find.byWidget(chip.widget)).center.dy,
                closeTo(ipaRect.center.dy, .1),
                reason: 'IPA chip padding must be symmetric above and below',
              );
            }
          }
          final word = f.c.courseReviewWords
              .where((w) => f.c.reviewIpa(w) == widget.text)
              .firstOrNull;
          if (word == null) continue;
          final labels = <Rect>[];
          for (final e in find.byType(LearningText).evaluate()) {
            final w = e.widget as LearningText;
            if (w.text == word) labels.add(tester.getRect(find.byWidget(w)));
          }
          for (final e in find.text(word).evaluate()) {
            labels.add(tester.getRect(find.byWidget(e.widget)));
          }
          expect(
            labels.any((r) => r.bottom <= ipaRect.top + .5),
            true,
            reason: '$id $word must be above its pronunciation',
          );
        }
      }
      await tester.pumpWidget(const SizedBox());
      f.close();
    },
  );
  test(
    'trial landscape grid keeps equal outside margins and a readable text lane',
    () {
      for (final size in [const Size(844, 390), const Size(1920, 1080)]) {
        final l = LessonLayout(size);
        final trial = LessonLayout(size, teachingTrial: true);
        expect(trial.reading.top, greaterThanOrEqualTo(size.height < 450 ? 56 : 76));
        expect(l.avatar.left, closeTo(size.width - l.reading.right, .01));
        expect(l.reading.left, greaterThan(l.avatar.right));
        expect(l.reading.width, greaterThan(330));
        expect(
          l.reading.bottom,
          lessThan(size.height - LessonLayout.controlSize(size)),
        );
      }
    },
  );
  testWidgets(
    'comparison meanings stay below English, long words stay whole and focus labels remain readable',
    (tester) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = TrialFixture('N26-U084-L01');
      await f.c.initialize();
      f.c.courseMode = true;
      Finder english(String text) =>
          find.byWidgetPredicate((w) => w is LearningText && w.text == text);
      Future<void> show(String id) async {
        f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == id);
        f.c.prepareStage();
        await tester.pumpWidget(
          trialFrame(
            f,
            const Size(844, 390),
            safe: const EdgeInsets.fromLTRB(47, 0, 47, 21),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      await show('B05');
      for (final entry in {
        'difficult': '困难的',
        'difficulty': '困难',
        'the difficulty': '这个困难',
      }.entries) {
        expect(
          tester.getRect(find.text(entry.value)).top,
          greaterThanOrEqualTo(tester.getRect(english(entry.key)).bottom),
        );
      }
      expect(find.text('形容词'), findsOneWidget);
      expect(find.text('名词'), findsOneWidget);
      expect(
        tester.getRect(find.text('形容词')).bottom,
        lessThanOrEqualTo(tester.getRect(english('difficult')).bottom),
      );
      expect(
        tester.getRect(find.text('名词')).bottom,
        lessThanOrEqualTo(tester.getRect(english('difficulty')).bottom),
      );
      expect(
        tester.getRect(english('difficult')).top,
        closeTo(tester.getRect(english('difficulty')).top, .1),
      );
      final ipa = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is IpaText && w.text == f.c.reviewIpa('difficulty'),
        ),
      );
      expect(
        ipa.top,
        greaterThanOrEqualTo(tester.getRect(english('difficulty')).bottom),
      );
      expect(
        ipa.bottom,
        lessThanOrEqualTo(tester.getRect(find.text('困难')).top),
      );

      await show('B11');
      final rich = find.descendant(
        of: english('nonetheless'),
        matching: find.byType(RichText),
      );
      final paragraph = tester.renderObject<RenderParagraph>(rich.first);
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 11),
      );
      expect(boxes, isNotEmpty);
      expect(
        boxes.every((b) => (b.top - boxes.first.top).abs() < .1),
        isTrue,
        reason: 'The final s must stay on the same line as nonetheless.',
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(boxes.last.right, lessThanOrEqualTo(paragraph.size.width));

      await show('B03');
      final focus = tester.widget<LearningText>(english('although'));
      final sentence = tester.widget<LearningText>(
        english('Although this is difficult, I can try.'),
      );
      expect(focus.size, greaterThanOrEqualTo(sentence.size));
      await show('B01');
      expect(find.text('连接两层意思'), findsOneWidget);
      expect(find.text('换一种转折'), findsOneWidget);
      expect(find.text('说明关系'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      f.close();
    },
  );
}
