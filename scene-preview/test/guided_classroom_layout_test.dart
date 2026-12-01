import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/guided_track_controller.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/domain/course_catalog.dart';
import 'package:snow_speaks/features/lesson/domain/guided_word_focus.dart';
import 'package:snow_speaks/features/lesson/presentation/guided_classroom_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';
import 'package:snow_speaks/features/lesson/presentation/live_speech_caption.dart';

import 'classroom_layout_rules_test.dart' show loadTrialFonts;

class BoardFixture extends LessonController implements GuidedTrackController {
  Map<String, dynamic> cue = {};
  Map<String, String> ipaByWord = {};
  Map<String, String> classesByWord = {};
  bool speechStarted = false;
  String _wordKey(String word) => word
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ');
  @override
  bool get showingSpeech => speechStarted || super.showingSpeech;
  @override
  String? teachingWordClass(String word) => classesByWord[_wordKey(word)];
  @override
  String lessonTitle = '';
  @override
  CourseInfo get activeCourse => CourseInfo('test', '', lessonTitle, '');
  @override
  String sectionTitle = '';
  @override
  int lessonIndex = 0;
  @override
  int sectionIndex = 0;
  @override
  int sectionCount = 3;
  @override
  bool practice = false;
  @override
  bool reviewing = false;
  @override
  bool manualNavigation = false;
  @override
  bool get previewing => false;
  @override
  bool get resumingNarration => false;
  @override
  bool get showingCourseResult => cue['isResult'] == true;
  @override
  int? get highlightOccurrence => null;
  @override
  String get displayedEnglish =>
      practice && !ended && !showingCourseResult && prompt.isNotEmpty
      ? prompt
      : boardText;
  @override
  bool canPreviewSentence(String text) =>
      RegExp(r'[.!?]$').hasMatch(text) && !text.endsWith('...');
  @override
  List<String> courseReviewWords = [];
  @override
  int get reviewPageCount => super.reviewPageCount + 1;
  @override
  String reviewIpa(String word) => '/${ipaByWord[_wordKey(word)] ?? 'neɪm'}/';
  @override
  Map<String, dynamic>? get teachingCard => reviewing
      ? {
          'summary': true,
          'board': [],
          'learningSummary': {
            'counts': {'follow': 1, 'supported': 0, 'transfer': 0},
            'sentences': ['Sorry, could you say that again?'],
            'review': ['sorry'],
            'skipped': 1,
          },
        }
      : null;
  @override
  bool get waitingForReading => practice;
  @override
  bool get recording => false;
  @override
  String get feedbackText => practice ? '没有匹配上。先听示范，留意重音和结尾，再读一次。' : '';
  @override
  bool get canNavigateBackward => false;
  @override
  bool get canNavigateForward => true;
  @override
  String get backwardNavigationLabel => '返回上一小段';
  @override
  String get forwardNavigationLabel => '跳过当前小段';
  @override
  void continueReading() {}
  @override
  void retryReading() {}
  @override
  bool get ended => false;
  @override
  bool get loading => false;
  @override
  bool running = true;
  @override
  bool get canPracticeTarget => true;
  @override
  double get courseProgress => .5;
  @override
  String? get failure => null;
  @override
  String get boardText => cue['board']['en'];
  @override
  String get boardMeaning => cue['board']['zh'];
  @override
  String get boardIpa => cue['board']['ipa'] ?? '';
  @override
  String modelAnswer = '';
  @override
  String authoredModelAnswer = '';
  @override
  int courseNumber(int index) => index + 1;
  @override
  String get prompt =>
      cue['practice']?['question'] ?? cue['practice']?['en'] ?? '';
  @override
  String get promptMeaning => cue['practice']?['zh'] ?? '';
  @override
  String get caption => cue['caption'] ?? cue['text'];
  @override
  String get highlight => cue['highlight'] ?? '';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('formal lesson and summary keep courses in the top right', (
    tester,
  ) async {
    const size = Size(844, 390);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = BoardFixture()
      ..lessonTitle = '课堂示范'
      ..cue = {
        'board': {'en': 'Tea, please.', 'zh': '请给我茶。'},
        'caption': '',
      };
    addTearDown(model.dispose);
    var selections = 0;
    Widget page() => MaterialApp(
      home: Scaffold(
        body: GuidedClassroomPanel(
          controller: model,
          layout: LessonLayout(size),
          startedFromLink: false,
          showCoursePicker: false,
          classroomActions: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: '课程',
                onPressed: () => selections++,
                icon: const Icon(Icons.auto_stories_outlined),
              ),
              IconButton(
                tooltip: '设置',
                onPressed: () {},
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final courses = find.byTooltip('课程');
    final location = tester.getTopLeft(courses);
    expect(location.dx, greaterThan(size.width * .7));
    expect(location.dy, lessThan(24));
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.byTooltip('设置'), findsOneWidget);
    await tester.tap(courses);
    await tester.pump();
    expect(selections, 1);

    model.reviewing = true;
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(courses), location);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    await tester.tap(courses);
    await tester.pump();
    expect(selections, 2);
  });

  test('guided focus uses intact words and the authored occurrence', () {
    ({int start, int end})? match(
      String text,
      String phrase, [
      int? occurrence,
    ]) => guidedFocusRange(text, phrase, occurrence);
    expect(match('No, thanks. Just water, please.', 'no thanks', 0), (
      start: 0,
      end: 10,
    ));
    expect(match('Today’s lesson is today.', 'today', 0), (start: 18, end: 23));
    expect(match('Did you say yes, or say no?', 'say', 1), (
      start: 20,
      end: 23,
    ));
    expect(match('Did you say yes, or say no?', 'say'), isNull);
    expect(match('What’s the total?', "what's", 0), (start: 0, end: 6));
  });

  test(
    'audio focus follows short windows and clears before and after sound',
    () {
      const timeline = [
        [0.54, 'behind', 0],
        [1.14, 'the', 0],
        [1.21, 'table', 0],
      ];
      expect(guidedFocusAt(timeline, 0.53, fallback: 'behind'), ('', null));
      expect(guidedFocusAt(timeline, 1.13), ('behind', 0));
      expect(guidedFocusAt(timeline, 1.14), ('the', 0));
      expect(guidedFocusAt(timeline, 1.2), ('the', 0));
      expect(guidedFocusAt(timeline, 1.21), ('table', 0));
      expect(guidedFocusAt(timeline, 1.5, end: 1.5), ('', null));
      expect(guidedFocusAt(const [], .2, fallback: 'lesson'), ('lesson', null));
    },
  );

  testWidgets('word waves clear descenders at narrow line widths', (
    tester,
  ) async {
    await loadTrialFonts();
    const sentence = 'quick gap figures report quickly';
    const boundaryKey = ValueKey('wave-test');
    final model = BoardFixture();
    addTearDown(model.dispose);
    Widget board(String focus) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: boundaryKey,
            child: SizedBox(
              width: 210,
              child: LearningText(
                sentence,
                controller: model,
                focusPhrase: focus,
                animate: false,
                animateFocus: true,
                waveWordMarks: true,
                size: 28,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(board(''));
    // The wave must already be visible while the word color is still easing.
    await tester.pumpWidget(board('gap'));
    final finder = find.byKey(const ValueKey('learning-shaped-text'));
    final text = tester.widget<Text>(finder);
    final spans = (text.textSpan as TextSpan).children!.whereType<TextSpan>();
    expect(
      spans.singleWhere((span) => span.text == 'gap').style!.decoration,
      TextDecoration.none,
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)),
    );
    final glyph = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 6, extentOffset: 9),
        )
        .single;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundaryKey),
    );
    final offset = paragraph.localToGlobal(Offset.zero, ancestor: boundary);
    final pixels = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final waveRows = <int>{};
      final firstRow = (glyph.bottom + offset.dy + 1).ceil();
      final lastRow = (glyph.bottom + offset.dy + 8).floor();
      for (var y = firstRow; y <= lastRow && y < image.height; y++) {
        for (
          var x = (glyph.left + offset.dx + 1).ceil();
          x < (glyph.right + offset.dx - 1).floor();
          x++
        ) {
          final pixel = (y * image.width + x) * 4;
          if (bytes.getUint8(pixel + 3) > 70 &&
              bytes.getUint8(pixel) - bytes.getUint8(pixel + 2) > 25) {
            waveRows.add(y);
          }
        }
      }
      image.dispose();
      return waveRows;
    });
    expect(pixels, isNotNull);
    expect(pixels!.length, greaterThanOrEqualTo(2));
    expect(
      pixels.reduce((a, b) => a < b ? a : b),
      greaterThan(glyph.bottom + offset.dy + 2),
    );
  });

  testWidgets(
    'teacher word focus eases in and clears for whole-sentence practice',
    (tester) async {
      final model = BoardFixture();
      addTearDown(model.dispose);
      Widget board(String focus) => MaterialApp(
        home: Scaffold(
          body: LearningText(
            'How much rice is left?',
            controller: model,
            focusPhrase: focus,
            animate: false,
            animateFocus: true,
          ),
        ),
      );
      Color? ink(String word) {
        final text = tester.widget<Text>(
          find.byKey(const ValueKey('learning-shaped-text')),
        );
        final spans = (text.textSpan! as TextSpan).children!
            .whereType<TextSpan>();
        return spans.singleWhere((span) => span.text == word).style!.color;
      }

      await tester.pumpWidget(board('rice'));
      expect(ink('rice'), const Color(0xffffd4a3));
      final sentenceBounds = tester.getRect(
        find.byKey(const ValueKey('learning-shaped-text')),
      );
      await tester.pumpWidget(board('left'));
      expect(ink('rice'), Colors.white);
      expect(ink('left'), isNot(Colors.white));
      expect(ink('left'), isNot(const Color(0xffffd4a3)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(ink('left'), const Color(0xffffd4a3));
      expect(
        tester.getRect(find.byKey(const ValueKey('learning-shaped-text'))),
        sentenceBounds,
      );
      await tester.pumpWidget(board(''));
      expect(ink('left'), Colors.white);
    },
  );

  testWidgets('guided classroom only shows actual speech transcripts', (
    tester,
  ) async {
    final model = BoardFixture()
      ..cue = {
        'board': {'en': 'tea', 'zh': '茶', 'ipa': '/tiː/'},
        'caption': '',
      }
      ..practice = true
      ..running = false
      ..speechStarted = true;
    addTearDown(model.dispose);
    const size = Size(844, 390);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Future<void> render({bool reduceMotion = true}) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: reduceMotion),
          child: Scaffold(
            body: GuidedClassroomPanel(
              controller: model,
              layout: LessonLayout(size),
              onBack: () {},
              startedFromLink: false,
            ),
          ),
        ),
      ),
    );
    final caption = find.byKey(const ValueKey('live-caption-text'));
    model.automaticState = 'processing';
    await render();
    expect(find.text('正在判断…'), findsNothing);
    expect(find.text('正在识别…'), findsNothing);
    expect(find.byKey(const ValueKey('live-caption-label')), findsNothing);
    expect(find.text(model.feedbackText), findsNothing);

    model.liveTranscript = 'Tea.';
    await render();
    expect(tester.widget<Text>(caption).data, 'Tea.');
    expect(find.text('正在识别…'), findsNothing);
    expect(find.text('正在判断…'), findsNothing);

    model.liveTranscript = '';
    model.automaticState = 'correction';
    await render();
    expect(caption, findsNothing);
    expect(find.text(model.feedbackText), findsOneWidget);

    model.automaticState = 'listening';
    await render();
    expect(find.text('正在听…'), findsNothing);
    expect(find.byKey(const ValueKey('live-caption-label')), findsNothing);
    expect(find.text('正在识别…'), findsNothing);

    model.authoredModelAnswer = 'Could I have some tea, please?';
    await render();
    final expression = find.byKey(const ValueKey('learning-shaped-text')).first;
    final beforeHint = tester.getRect(expression);
    model.modelAnswer = model.authoredModelAnswer;
    await render();
    final support = find.byKey(const ValueKey('guided-model-answer'));
    expect(support, findsOneWidget);
    expect(tester.widget<Text>(support).data, 'Could I have some tea, please?');
    expect(tester.widget<Text>(support).style?.color, const Color(0xffa8efb1));
    expect(tester.getRect(expression), beforeHint);
    expect(caption, findsNothing);
    expect(
      tester.getRect(support).top,
      greaterThan(
        tester
            .getRect(find.byKey(const ValueKey('learning-shaped-text')).first)
            .bottom,
      ),
    );

    model.liveTranscript = 'Could I have some tea?';
    await render();
    expect(
      tester.getRect(support).bottom,
      lessThan(tester.getRect(caption).top),
    );

    await render(reduceMotion: false);
    await tester.pump(const Duration(seconds: 6));
    final color = tester.widget<Text>(support).style?.color;
    await tester.pump(const Duration(milliseconds: 950));
    expect(tester.widget<Text>(support).style?.color, isNot(color));

    model.modelAnswer = '';
    await render(reduceMotion: false);
    expect(support, findsNothing);
  });

  testWidgets('guided footer keeps captions and arrows on the same line', (
    tester,
  ) async {
    await loadTrialFonts();
    final model = BoardFixture()
      ..lessonTitle = '第一次见面'
      ..cue = {
        'board': {'en': 'name', 'zh': '名字'},
        'caption': '听一下这个词，留意结尾。',
      };
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(model.dispose);
    const safe = EdgeInsets.fromLTRB(47, 0, 47, 21);
    for (final size in [
      const Size(832, 364),
      const Size(844, 390),
      const Size(1600, 900),
    ]) {
      tester.view.physicalSize = size;
      final layout = LessonLayout(size, safe: safe);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: safe,
                disableAnimations: true,
              ),
              child: GuidedClassroomPanel(
                controller: model,
                layout: layout,
                onBack: () {},
                startedFromLink: false,
              ),
            ),
          ),
        ),
      );
      final narration = find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is LearningText && widget.singleLineCaption,
        ),
        matching: find.byType(RichText),
      );
      final speech = find.descendant(
        of: find.byKey(const ValueKey('live-caption-text')),
        matching: find.byType(RichText),
      );
      double baseline(Finder finder) {
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        return paragraph
            .localToGlobal(
              Offset(
                0,
                paragraph.getDryBaseline(
                  paragraph.constraints,
                  TextBaseline.alphabetic,
                )!,
              ),
            )
            .dy;
      }

      final previous = find.byIcon(Icons.west_rounded);
      final next = find.byIcon(Icons.east_rounded);
      final arrowSize = LessonLayout.controlSize(size) * .5;
      double? firstBaseline;
      for (final words in [
        'I said my name.',
        List.filled(12, 'I said my name.').join(' '),
      ]) {
        model.liveTranscript = words;
        model.notifyListeners();
        await tester.pump();
        final narrationStyle = tester.widget<RichText>(narration).text.style!;
        final speechStyle = tester.widget<RichText>(speech).text.style!;
        expect(narrationStyle.fontSize, speechStyle.fontSize);
        expect(narrationStyle.fontFamily, speechStyle.fontFamily);
        expect(baseline(narration), closeTo(baseline(speech), .1));
        firstBaseline ??= baseline(speech);
        expect(baseline(speech), closeTo(firstBaseline, .1));
        expect(tester.widget<Icon>(previous).size, arrowSize);
        expect(tester.widget<Icon>(next).size, arrowSize);
        expect(
          tester.getCenter(previous).dy,
          closeTo(tester.getCenter(next).dy, .1),
        );
        expect(
          tester.getCenter(next).dy,
          closeTo(
            tester.getTopLeft(narration).dy +
                narrationStyle.fontSize! * narrationStyle.height! / 2,
            1,
          ),
        );
        expect(
          tester.renderObject<RenderParagraph>(narration).didExceedMaxLines,
          isFalse,
        );
        expect(
          tester.getRect(narration).right,
          lessThan(tester.getRect(speech).left),
        );
        expect(
          tester.getRect(speech).bottom,
          lessThanOrEqualTo(size.height - safe.bottom),
        );
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'every guided board and speaking invitation fits the landscape classroom',
    (tester) async {
      await loadTrialFonts();
      const planPath = String.fromEnvironment(
        'GUIDED_LAYOUT_PLAN',
        defaultValue: 'assets/guided/first-three.json',
      );
      final plan = jsonDecode(File(planPath).readAsStringSync()) as Map;
      final model = BoardFixture();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final size in [const Size(832, 364), const Size(844, 390)]) {
        tester.view.physicalSize = size;
        const safe = EdgeInsets.fromLTRB(47, 0, 47, 21);
        final layout = LessonLayout(size, safe: safe);
        final captionType = LessonType(layout.reading.size);
        for (final item in (plan['auditCaptions'] as List? ?? const [])) {
          final paragraph = TextPainter(
            text: TextSpan(
              text: item['text'] as String,
              style: LiveSpeechCaption.typography(captionType.caption),
            ),
            maxLines: 1,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: layout.avatar.width);
          expect(paragraph.didExceedMaxLines, isFalse, reason: '$size: $item');
          paragraph.dispose();
        }
        Future<void> pumpClassroom() => tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'NotoSansSC'),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: safe,
                disableAnimations: true,
              ),
              child: Scaffold(
                body: GuidedClassroomPanel(
                  key: UniqueKey(),
                  controller: model,
                  layout: layout,
                  onBack: () {},
                  startedFromLink: false,
                ),
              ),
            ),
          ),
        );

        final seen = <String>{};
        final lessons = plan['lessons'] as List;
        const reviewWords = [
          [
            'i',
            'hi',
            "i'm",
            'jo',
            'am',
            'name',
            'my',
            'lin',
            'is',
            "name's",
            'your',
            "what's",
            'what',
          ],
          [
            'sorry',
            "i'm",
            'my',
            "name's",
            'pat',
            'again',
            'could',
            'you',
            'say',
            'that',
          ],
          [
            'ben',
            'was',
            'that',
            'yes',
            'no',
            'my',
            "name's",
            'bev',
            'thanks',
            'for',
            'saying',
            'again',
            'say',
          ],
        ];
        for (var i = 0; i < lessons.length; i++) {
          final lesson = lessons[i];
          model.lessonIndex = i;
          model.lessonTitle = lesson['title'];
          final opening =
              (lesson['sections'] as List).first['cues'][0]['board'] as Map;
          expect(opening['en'], isNotEmpty, reason: model.lessonTitle);
          model.classesByWord =
              (lesson['wordClasses'] as Map?)?.cast<String, String>() ??
              const {};
          model.ipaByWord = {
            ...?(plan['pronunciations'] as Map?)?.cast<String, String>(),
            ...?(lesson['pronunciations'] as Map?)?.cast<String, String>(),
          };
          for (final section in lesson['sections']) {
            model.sectionTitle = section['title'];
            final authoredCues = (section['cues'] as List)
                .cast<Map<String, dynamic>>();
            for (final cue in [
              ...authoredCues,
              for (final source in authoredCues)
                for (final path
                    in (source['practice']?['followUp']?['paths'] as Map? ??
                            const {})
                        .values)
                  {
                    ...source,
                    'practice': {...source['practice'] as Map, ...path as Map},
                  },
              for (final source in authoredCues)
                if (source['practice']?['resultBoard'] != null)
                  {
                    ...source,
                    'isResult': true,
                    'practice': null,
                    'board': source['practice']['resultBoard'],
                  },
            ]) {
              model.cue = cue;
              for (final wait in [false, if (cue['practice'] != null) true]) {
                model.practice = wait;
                model.modelAnswer = wait
                    ? cue['practice']['modelAnswer'] ?? ''
                    : '';
                model.authoredModelAnswer = model.modelAnswer;
                model.liveTranscript = wait
                    ? 'This is what I said as I was speaking.'
                    : '';
                final text = wait ? model.prompt : model.boardText;
                if (!seen.add(
                  '${model.sectionTitle}/$text/${model.boardIpa}/$wait/${model.modelAnswer}',
                ))
                  continue;
                await pumpClassroom();
                final reason = '$size: $text';
                expect(tester.takeException(), isNull, reason: reason);
                final board = find.byWidgetPredicate(
                  (w) =>
                      w is LearningText &&
                      !w.singleLineCaption &&
                      w.text == text,
                );
                final rect = tester.getRect(board);
                expect(
                  layout.reading.contains(rect.topLeft),
                  isTrue,
                  reason: reason,
                );
                expect(
                  rect.bottom,
                  lessThanOrEqualTo(layout.reading.bottom),
                  reason: reason,
                );
                expect(find.textContaining('小节 ·'), findsNothing);
                expect(find.byTooltip('重听当前示范'), findsNothing);
                expect(find.byTooltip('跳过本次跟读'), findsNothing);
                expect(find.byTooltip('跳过当前小段'), findsNothing);
                expect(find.byTooltip('返回上一小段'), findsNothing);
                expect(find.byType(FilledButton), findsNothing);
                if (text == model.boardText &&
                    model.boardIpa.isNotEmpty &&
                    model.classesByWord.isNotEmpty) {
                  final part = model.teachingWordClass(text);
                  if (part == null) {
                    final singleWord = RegExp(
                      r"^[a-z]+(?:['’][a-z]+)?$",
                      caseSensitive: false,
                    );
                    expect(
                      singleWord.hasMatch(text.trim()),
                      isFalse,
                      reason: reason,
                    );
                  } else {
                    final tag = find.descendant(
                      of: board,
                      matching: find.text(part),
                    );
                    expect(tag, findsOneWidget, reason: reason);
                    expect(
                      layout.reading.contains(tester.getCenter(tag)),
                      isTrue,
                      reason: reason,
                    );
                  }
                }
                if (wait) {
                  final live = find.byKey(const ValueKey('live-caption-text'));
                  expect(live, findsOneWidget);
                  if (model.modelAnswer.isNotEmpty) {
                    final support = find.byKey(
                      const ValueKey('guided-model-answer'),
                    );
                    expect(
                      tester.widget<Text>(support).data,
                      model.modelAnswer,
                    );
                    final supportRect = tester.getRect(support);
                    expect(
                      supportRect.top,
                      greaterThanOrEqualTo(rect.bottom),
                      reason: reason,
                    );
                    expect(
                      supportRect.bottom,
                      lessThan(tester.getRect(live).top),
                      reason: reason,
                    );
                  }
                }
                if (model.canPreviewSentence(text)) {
                  expect(find.byTooltip('复读整句'), findsOneWidget);
                }
                if (!wait && model.caption.trim().isNotEmpty) {
                  final line = model.caption.trim().replaceAll(
                    RegExp(r'[\r\n]+'),
                    ' ',
                  );
                  final expected =
                      line.endsWith('。') ||
                          (line.endsWith('.') && !line.endsWith('..'))
                      ? line.substring(0, line.length - 1)
                      : line;
                  final caption = find.byWidgetPredicate(
                    (widget) =>
                        widget is Text &&
                        widget.textSpan?.toPlainText() == expected &&
                        widget.textAlign == TextAlign.center,
                  );
                  expect(caption, findsOneWidget);
                  final subtitle = tester.widget<Text>(caption);
                  expect(subtitle.maxLines, 1);
                  expect(subtitle.softWrap, isFalse);
                  final paragraph = tester.renderObject<RenderParagraph>(
                    find.descendant(
                      of: caption,
                      matching: find.byType(RichText),
                    ),
                  );
                  if (plan['auditCaptions'] != null) {
                    expect(
                      paragraph.didExceedMaxLines,
                      isFalse,
                      reason: reason,
                    );
                  }
                  expect(
                    tester.getCenter(caption).dx,
                    closeTo(layout.subtitleCenter, .01),
                  );
                }
              }
            }
          }
          model.reviewing = true;
          model.practice = false;
          model.modelAnswer = '';
          model.authoredModelAnswer = '';
          model.liveTranscript = '';
          model.running = false;
          final vocabulary =
              (lesson['vocabulary'] as List?)?.cast<String>() ?? reviewWords[i];
          model.courseReviewWords = vocabulary;
          model.reviewPage = 0;
          await pumpClassroom();
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('本次实际表现'), findsOneWidget);
          expect(
            find.text('完整 ${vocabulary.length} 词词表 · 用右箭头查看'),
            findsOneWidget,
          );
          final rendered = <String>[];
          for (var page = 1; page < model.reviewPageCount; page++) {
            model.reviewPage = page;
            await pumpClassroom();
            expect(tester.takeException(), isNull);
            expect(
              find.text('本课完整词表 · ${vocabulary.length} 词'),
              findsOneWidget,
            );
            expect(
              find.text('$page / ${model.reviewPageCount - 1}'),
              findsOneWidget,
            );
            for (final word in vocabulary) {
              final label = find.byWidgetPredicate(
                (widget) => widget is LearningText && widget.text == word,
              );
              if (label.evaluate().isEmpty) continue;
              expect(label, findsOneWidget);
              expect(layout.reading.contains(tester.getCenter(label)), isTrue);
              if (model.classesByWord.isNotEmpty) {
                final part = model.teachingWordClass(word);
                expect(part, isNotNull, reason: '${model.lessonTitle} · $word');
                final tag = find.descendant(
                  of: label,
                  matching: find.text(part!),
                );
                expect(tag, findsOneWidget, reason: word);
                expect(
                  layout.reading.contains(tester.getCenter(tag)),
                  isTrue,
                  reason: word,
                );
              }
              rendered.add(word);
            }
          }
          expect(rendered, vocabulary);
          model.reviewing = false;
          model.running = true;
        }
      }
    },
  );
}
