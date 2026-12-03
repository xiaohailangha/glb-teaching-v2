import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/application/lesson_review_stream.dart';
import 'package:snow_speaks/features/lesson/application/lesson_session.dart';
import 'package:snow_speaks/features/lesson/application/speaking_session.dart';
import 'package:snow_speaks/features/lesson/application/step_board_state.dart';
import 'package:snow_speaks/features/lesson/domain/course_catalog.dart';
import 'package:snow_speaks/features/lesson/presentation/ipa_text.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/step_trial_page.dart';

import 'support/classroom_fonts.dart';

// Presentation-only doubles: no player, microphone, network or paid services.
class _Speaking extends Fake implements SpeakingSession {
  @override
  final transcript = ValueNotifier<String>('');
  @override
  final modelAnswer = ValueNotifier<String>('');
  @override
  final feedback = ValueNotifier<String>('');
  @override
  final wordFeedback = ValueNotifier<List<Map<String, dynamic>>>(const []);
  @override
  final active = ValueNotifier<bool>(false);
  @override
  final voiceDetected = ValueNotifier<bool>(false);
  @override
  void dispose() {
    transcript.dispose();
    modelAnswer.dispose();
    feedback.dispose();
    wordFeedback.dispose();
    active.dispose();
    voiceDetected.dispose();
  }
}

class _Session extends LessonController implements LessonSession {
  _Session({this.words = const ['pen', 'please', 'thank', 'you']}) {
    boardState.board.value = {
      'en': 'You: "…"',
      'zh': '向我开口借一支笔',
      'context': {'speaker': 'Leo', 'en': 'Here you are.', 'zh': '给你。'},
    };
    boardState.caption.value = '先说说你需要什么，再试着开口借一支笔。';
  }
  @override
  final boardState = StepBoardState();
  @override
  final lessonReview = LessonReviewStream();
  @override
  final speaking = _Speaking();
  @override
  LessonPhase phase = LessonPhase.waiting;
  @override
  String get lessonTitle => '向身边的人借一支笔';
  @override
  String failure = '';
  @override
  double get progress => .5;
  @override
  CourseInfo get activeCourse => CourseInfo('trial-pen', '', '向身边的人借一支笔', '');
  @override
  double get courseProgress => progress;
  @override
  List<String> get courseReviewWords => words;
  final List<String> words;
  int vocabularyLookups = 0;
  @override
  String reviewIpa(String word) {
    vocabularyLookups++;
    return '/pen/';
  }

  @override
  String? teachingWordClass(String word) {
    vocabularyLookups++;
    return word == 'pen' ? '名词' : '感叹词';
  }

  @override
  int get reviewPageCount =>
      1 + (courseReviewWords.length / reviewPageSize).ceil();
  @override
  Map<String, dynamic>? get teachingCard => phase != LessonPhase.complete
      ? null
      : {
          'summary': true,
          'board': <Map>[],
          'learningSummary': {
            'counts': {'follow': 2, 'supported': 1, 'transfer': 0},
            'sentences': ['A pen, please.'],
            'review': ['Thank you.'],
            'skipped': 1,
          },
        };
  @override
  Map<String, dynamic> get currentStep => {
    'practice': {
      'mode': 'open',
      'modelAnswers': ['Could I borrow a pen, please?'],
    },
  };
  @override
  bool get canNavigateBackward =>
      phase != LessonPhase.complete || reviewPage > 0;
  @override
  bool get canNavigateForward =>
      phase != LessonPhase.complete || reviewPage < reviewPageCount - 1;
  @override
  void navigateCourse(int direction) {
    if (phase == LessonPhase.complete) {
      reviewPage = (reviewPage + direction).clamp(0, reviewPageCount - 1);
      notifyListeners();
    }
  }

  void showSummary() {
    phase = LessonPhase.complete;
    boardState.clearAudio();
    notifyListeners();
  }

  @override
  void dispose() {
    boardState.dispose();
    lessonReview.dispose();
    speaking.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _frame(_Session session, Size size, EdgeInsets safe) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: size, padding: safe),
    child: Scaffold(
      backgroundColor: const Color(0xFF484A49),
      body: StepTrialPanel(
        session: session,
        layout: LessonLayout(size, safe: safe),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'compact initiating turns show English slots and delayed Try reference',
    (tester) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 310);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = _Session();
      for (final cue in ['pen', 'water']) {
        session.boardState.board.value = {
          'en': 'You: "… $cue …"',
          'zh': '向我礼貌开口',
        };
        session.speaking.modelAnswer.value = '';
        await tester.pumpWidget(
          _frame(
            session,
            const Size(844, 310),
            const EdgeInsets.fromLTRB(47, 0, 47, 21),
          ),
        );
        await tester.pump();
        expect(find.text(session.lessonTitle), findsOneWidget);
        expect(find.text('AI点评'), findsNothing);
        expect(find.text('Your turn · 自由表达'), findsOneWidget);
        expect(find.text('You: "… $cue …"'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('open-dialogue-context')),
          findsNothing,
        );
        session.speaking.modelAnswer.value = 'Could I borrow a pen, please?';
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Try: "Could I borrow a pen, please?"'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
  for (final size in [
    const Size(844, 310),
    const Size(832, 364),
    const Size(844, 390),
    const Size(1280, 720),
  ]) {
    testWidgets(
      'step trial fits $size and keeps authored caption on one line',
      (tester) async {
        await loadTrialFonts();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final session = _Session();
        const safe = EdgeInsets.fromLTRB(47, 0, 47, 21);
        await tester.pumpWidget(_frame(session, size, safe));
        await tester.pump();
        expect(tester.takeException(), isNull);
        final board = find.byKey(const ValueKey('open-dialogue-prompt'));
        expect(board, findsOneWidget);
        expect(tester.widget<Text>(board).data, 'You: "…"');
        final contextLine = find.byKey(const ValueKey('open-dialogue-context'));
        expect(tester.widget<Text>(contextLine).style!.fontSize, lessThan(28));
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is LearningText && widget.text == 'Here you are.',
          ),
          findsNothing,
        );
        final caption = find.byWidgetPredicate(
          (widget) => widget is LearningText && widget.singleLineCaption,
        );
        expect(caption, findsOneWidget);
        final text = tester.widget<LearningText>(caption);
        expect(text.captionMaxLines, 1);
        final paragraphs = find.descendant(
          of: caption,
          matching: find.byType(RichText),
        );
        for (final element in paragraphs.evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          expect(paragraph.maxLines, 1);
          final bounds = paragraph.localToGlobal(Offset.zero) & paragraph.size;
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(size.width));
        }
        session.boardState.focus.value = ('borrow a pen', 0);
        session.speaking.transcript.value = 'Could I borrow a pen please';
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull);
        expect(find.byType(Scrollable), findsNothing);
        await tester.pumpWidget(const SizedBox());
        session.dispose();
      },
    );
  }

  testWidgets(
    'two second answer appears green and keeps breathing after learner starts speaking',
    (tester) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = _Session();
      await tester.pumpWidget(
        _frame(
          session,
          const Size(844, 390),
          const EdgeInsets.fromLTRB(47, 0, 47, 21),
        ),
      );
      final reveal = Timer(
        const Duration(seconds: 2),
        () => session.speaking.modelAnswer.value =
            'Could I borrow a pen, please?',
      );
      addTearDown(reveal.cancel);
      await tester.pump(const Duration(milliseconds: 1999));
      expect(find.byKey(const ValueKey('guided-model-answer')), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      final answer = find.byKey(const ValueKey('guided-model-answer'));
      expect(answer, findsOneWidget);
      expect(find.text('可以这样说'), findsNothing);
      final first = tester.widget<Text>(answer).style!.color!;
      expect(first.g, greaterThan(first.r));
      session.speaking.transcript.value = 'Could I borrow';
      session.speaking.active.value = true;
      await tester.pump(const Duration(milliseconds: 750));
      final second = tester.widget<Text>(answer).style!.color!;
      expect(second, isNot(first));
      await tester.pump(const Duration(seconds: 4));
      expect(answer, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );

  const longReview =
      '莉莉，今天你把 A pen, please. 用在借笔的对话里，还愿意耐心听清楚，再开口说出自己的需要。'
      '你已经把想借什么说得很明确了，下次可以把 Thank you. 也接在后面，等对方递笔时再自然说出来。'
      '平时想借纸或者借橡皮时，也可以先用这句开头试一次，把要借的东西换成手边的东西。';
  for (final size in [const Size(844, 310), const Size(832, 322)]) {
    testWidgets(
      '$size compact summary shows the full growing review before vocabulary measurement',
      (tester) async {
        await loadTrialFonts();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final session = _Session()..showSummary();
        await tester.pumpWidget(
          _frame(session, size, const EdgeInsets.fromLTRB(47, 0, 47, 21)),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('本次实际表现'), findsNothing);
        expect(find.text('跟读 2 · 提示表达 1 · 变式 0'), findsNothing);
        expect(find.text('待复习：Thank you.'), findsNothing);
        expect(find.text('跳过 1 段，未记作完成。'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('lesson-summary-scroll')),
            matching: find.byType(LearningText),
          ),
          findsNothing,
        );
        expect(find.text('AI点评'), findsOneWidget);
        expect(find.text(session.lessonTitle), findsNothing);
        expect(
          find.byKey(const ValueKey('trial-course-progress')),
          findsOneWidget,
        );
        final footer = find.text('完整 4 词词表 · 用右箭头查看');
        final footerPosition = tester.getTopLeft(footer);
        expect(session.vocabularyLookups, 0);
        const prefix = '莉莉，今天你';
        session.lessonReview.value = prefix;
        await tester.pump();
        expect(find.text(prefix).hitTestable(), findsOneWidget);
        session.lessonReview.value = longReview;
        await tester.pump();
        expect(find.text(longReview), findsOneWidget);
        final summaryScroll = find.byKey(
          const ValueKey('lesson-summary-scroll'),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(longReview),
        );
        expect(paragraph.maxLines, isNull);
        expect(paragraph.didExceedMaxLines, isFalse);
        final painter = TextPainter(
          text: paragraph.text,
          textDirection: paragraph.textDirection,
          textScaler: paragraph.textScaler,
        )..layout(maxWidth: paragraph.size.width);
        expect(painter.computeLineMetrics().length, inInclusiveRange(4, 5));
        painter.dispose();
        final scrollable = find.descendant(
          of: summaryScroll,
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        expect(position.viewportDimension, greaterThan(125));
        expect(
          tester.getRect(find.text(longReview)).bottom,
          lessThanOrEqualTo(tester.getRect(summaryScroll).bottom + 1),
        );
        expect(tester.getTopLeft(footer), footerPosition);
        expect(session.vocabularyLookups, 0);
        expect(find.byIcon(Icons.east_rounded), findsOneWidget);
        expect(find.byIcon(Icons.west_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.east_rounded));
        await tester.pump();
        expect(find.text('本课完整词表 · 4 词'), findsOneWidget);
        expect(find.text('AI点评'), findsNothing);
        expect(find.text(session.lessonTitle), findsOneWidget);
        expect(session.vocabularyLookups, greaterThan(0));
        expect(find.text(longReview), findsNothing);
        expect(find.byIcon(Icons.east_rounded), findsOneWidget);
        expect(find.byIcon(Icons.west_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
        final measuredLookups = session.vocabularyLookups;
        await tester.tap(find.byIcon(Icons.west_rounded));
        await tester.pump();
        expect(footer, findsOneWidget);
        expect(find.text('AI点评'), findsOneWidget);
        expect(find.text(longReview), findsOneWidget);
        expect(session.vocabularyLookups, measuredLookups);
        await tester.pumpWidget(const SizedBox());
        session.dispose();
      },
    );
  }

  testWidgets('an overflowing review scrolls under the fixed footer', (
    tester,
  ) async {
    await loadTrialFonts();
    const size = Size(600, 270);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final session = _Session()..showSummary();
    session.lessonReview.value =
        '$longReview 如果在家练习，就请家人拿着一支笔，等你开口借了再递给你；拿到后再自然道一声谢。';
    await tester.pumpWidget(
      _frame(session, size, const EdgeInsets.fromLTRB(47, 0, 47, 21)),
    );
    await tester.pumpAndSettle();
    final scroll = find.byKey(const ValueKey('lesson-summary-scroll'));
    final footer = find.text('完整 4 词词表 · 用右箭头查看');
    final footerPosition = tester.getTopLeft(footer);
    final review = find.text(session.lessonReview.value);
    final scrollable = find.descendant(
      of: scroll,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(scroll, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);
    expect(
      tester.getRect(review).bottom,
      lessThanOrEqualTo(tester.getRect(scroll).bottom),
    );
    expect(tester.getTopLeft(footer), footerPosition);
    expect(find.byIcon(Icons.east_rounded).hitTestable(), findsOneWidget);
    expect(session.vocabularyLookups, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });

  const vocabulary = [
    'pen',
    'please',
    'thank',
    'you',
    'book',
    'card',
    'desk',
    'chair',
    'paper',
    'cup',
    'note',
    'word',
    'name',
  ];
  for (final size in [
    const Size(844, 310),
    const Size(832, 322),
    const Size(600, 270),
    const Size(1280, 720),
  ]) {
    testWidgets('words, IPA, progress and arrows agree at $size', (
      tester,
    ) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = _Session(words: vocabulary)..showSummary();
      const safe = EdgeInsets.fromLTRB(47, 0, 47, 21);
      await tester.pumpWidget(_frame(session, size, safe));
      await tester.pumpAndSettle();
      final next = find.byIcon(Icons.east_rounded);
      final previous = find.byIcon(Icons.west_rounded);
      final grid = find.byKey(const ValueKey('lesson-vocabulary-grid'));
      final progress = find.byKey(
        const ValueKey('trial-vocabulary-page-progress'),
      );
      final rendered = <String>[];
      expect(session.vocabularyLookups, 0);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(session.vocabularyLookups, greaterThan(0));
      final capacity = session.reviewPageSize;
      expect(capacity, size.width == 600 ? inInclusiveRange(1, 5) : 6);
      final pages = session.reviewPageCount - 1;
      for (var page = 1; page <= pages; page++) {
        if (page > 1) {
          await tester.tap(next);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        expect(find.text('$page / $pages'), findsOneWidget);
        expect(
          tester.widget<LinearProgressIndicator>(progress).value,
          page / pages,
        );
        final lane = LessonLayout(size, safe: safe).reading;
        final words = find.descendant(
          of: grid,
          matching: find.byType(LearningText),
        );
        final phonetics = find.descendant(
          of: grid,
          matching: find.byType(IpaText),
        );
        expect(words.evaluate().length, inInclusiveRange(1, 6));
        expect(phonetics.evaluate().length, words.evaluate().length);
        for (final word in tester.widgetList<LearningText>(words)) {
          rendered.add(word.text);
          final wordBox = tester.getRect(find.byWidget(word));
          expect(lane.contains(wordBox.center), isTrue);
          expect(wordBox.bottom, lessThanOrEqualTo(lane.bottom));
          final kind = session.teachingWordClass(word.text)!;
          expect(
            find.descendant(of: find.byWidget(word), matching: find.text(kind)),
            findsOneWidget,
          );
        }
        for (final ipa in tester.widgetList<IpaText>(phonetics)) {
          expect(ipa.singleLine, isTrue);
          expect(ipa.text, '/pen/');
          final ipaBox = tester.getRect(find.byWidget(ipa));
          expect(lane.contains(ipaBox.center), isTrue);
          expect(ipaBox.bottom, lessThanOrEqualTo(lane.bottom));
        }
      }
      expect(rendered, vocabulary);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(session.reviewPage, pages);
      for (var page = pages; page > 0; page--) {
        await tester.tap(previous);
        await tester.pumpAndSettle();
        expect(session.reviewPage, page - 1);
      }
      expect(find.text('完整 13 词词表 · 用右箭头查看'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    });
  }
}
