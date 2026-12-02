import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/application/lesson_session.dart';
import 'package:snow_speaks/features/lesson/application/speaking_session.dart';
import 'package:snow_speaks/features/lesson/application/step_board_state.dart';
import 'package:snow_speaks/features/lesson/domain/course_catalog.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/step_trial_page.dart';

import 'classroom_layout_rules_test.dart' show loadTrialFonts;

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
  _Session() {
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
  final lessonReview = ValueNotifier<String>('');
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
  List<String> get courseReviewWords => ['pen', 'please', 'thank', 'you'];
  @override
  String reviewIpa(String word) => '/pen/';
  @override
  String? teachingWordClass(String word) => word == 'pen' ? '名词' : '感叹词';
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
  testWidgets('compact initiating turns show English slots and delayed Try reference', (tester) async {
    await loadTrialFonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 310);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final session = _Session();
    for (final cue in ['pen', 'water']) {
      session.boardState.board.value = {'en': 'You: "… $cue …"', 'zh': '向我礼貌开口'};
      session.speaking.modelAnswer.value = '';
      await tester.pumpWidget(_frame(session, const Size(844, 310), const EdgeInsets.fromLTRB(47, 0, 47, 21)));
      await tester.pump();
      expect(find.text('Your turn · 自由表达'), findsOneWidget);
      expect(find.text('You: "… $cue …"'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-dialogue-context')), findsNothing);
      session.speaking.modelAnswer.value = 'Could I borrow a pen, please?';
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Try: "Could I borrow a pen, please?"'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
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

  testWidgets(
    '844x310 Safari summary keeps complete review in one scroll area',
    (tester) async {
      await loadTrialFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 310);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = _Session()..showSummary();
      await tester.pumpWidget(
        _frame(
          session,
          const Size(844, 310),
          const EdgeInsets.fromLTRB(47, 0, 47, 21),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('本次实际表现'), findsOneWidget);
      expect(find.text('跟读 2 · 提示表达 1 · 变式 0'), findsOneWidget);
      expect(find.text('待复习：Thank you.'), findsOneWidget);
      expect(find.text('跳过 1 段，未记作完成。'), findsOneWidget);
      final countsPosition = tester.getTopLeft(
        find.text('跟读 2 · 提示表达 1 · 变式 0'),
      );
      const review =
          '这次你第一次就说对了 A pen, please.，借笔时也敢主动开口了。回头再顺一遍这句话，下次需要笔时就用它试试。';
      session.lessonReview.value = review;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(review), findsOneWidget);
      final summaryScroll = find.byKey(const ValueKey('lesson-summary-scroll'));
      final paragraph = tester.renderObject<RenderParagraph>(find.text(review));
      expect(paragraph.maxLines, isNull);
      expect(paragraph.didExceedMaxLines, isFalse);
      final scrollable = find.descendant(
        of: summaryScroll,
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.viewportDimension, greaterThan(90));
      await tester.drag(summaryScroll, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text(review)).bottom,
        lessThanOrEqualTo(tester.getRect(summaryScroll).bottom + 1),
      );
      position.jumpTo(0);
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('跟读 2 · 提示表达 1 · 变式 0')),
        countsPosition,
      );
      expect(find.byIcon(Icons.east_rounded), findsOneWidget);
      expect(find.byIcon(Icons.west_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.east_rounded));
      await tester.pump();
      expect(find.text('本课完整词表 · 4 词'), findsOneWidget);
      expect(find.text('本次实际表现'), findsNothing);
      expect(find.text(review), findsNothing);
      expect(find.byIcon(Icons.east_rounded), findsOneWidget);
      expect(find.byIcon(Icons.west_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.west_rounded));
      await tester.pump();
      expect(find.text('本次实际表现'), findsOneWidget);
      expect(find.text(review), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
}
