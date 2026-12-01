import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/domain/teaching_engine.dart';

import 'teaching_trial_test.dart' show TrialFixture, content;
import 'classroom_layout_rules_test.dart' show trialFrame;

Map<String, dynamic> clone(dynamic value) => jsonDecode(jsonEncode(value));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'contextual word class and literal meaning override course defaults',
    (tester) async {
      final f = TrialFixture('N26-U006-L04');
      addTearDown(f.close);
      await f.c.initialize();
      f.c.courseMode = true;
      f.c.document['wordClasses'] = {'record': '名词'};
      f.c.board = [
        {
          'layout': 'stack',
          'kind': 'pair',
          'text': 'record',
          'wordClass': '动词',
          'meaning': '记录 · 保存',
        },
      ];
      await tester.pumpWidget(trialFrame(f, const Size(844, 390)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('动词'), findsOneWidget);
      expect(find.text('名词'), findsNothing);
      expect(find.text('记录 · 保存'), findsOneWidget);
      expect(f.c.teachingWordClass('record'), '动词');
      f.c.board = [];
      f.c.currentCard['wordClasses'] = {'record': '动词'};
      expect(f.c.teachingWordClass('record'), '动词');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'comparison focus comes from configuration instead of matching sentence words',
    (tester) async {
      final f = TrialFixture('N26-U006-L04');
      addTearDown(f.close);
      await f.c.initialize();
      f.c.courseMode = true;
      f.c.document['wordClasses'] = {'coffee': '名词'};
      f.c.board = [
        {
          'layout': 'expressionComparison',
          'kind': 'pair',
          'text': 'I like tea.',
          'meaning': '我喜欢茶。',
          'focusWords': ['coffee'],
          'focusFlex': 2,
          'pronunciationPlacement': 'besideExpression',
        },
        {
          'kind': 'pair',
          'text': 'I like milk.',
          'meaning': '我喜欢牛奶。',
          'focusWords': <String>[],
          'focusFlex': 1,
          'pronunciationPlacement': 'besideExpression',
        },
        {
          'kind': 'pronunciations',
          'words': ['coffee'],
          'showWords': true,
        },
      ];
      await tester.pumpWidget(trialFrame(f, const Size(844, 390)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('名词'), findsOneWidget);
      expect(find.text('我喜欢茶。'), findsOneWidget);
      expect(find.text('我喜欢牛奶。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('course contract rejects unknown layout, duplicate IDs and dangling flow references', () {
    final base = clone(content['lessons'][1]);
    TeachingEngineDocument.validate(base);
    final layout = clone(base);
    layout['steps'][0]['board'][0]['layout'] = 'typo';
    expect(
      () => TeachingEngineDocument.validate(layout),
      throwsFormatException,
    );
    final duplicate = clone(base);
    duplicate['steps'][1]['id'] = duplicate['steps'][0]['id'];
    expect(
      () => TeachingEngineDocument.validate(duplicate),
      throwsFormatException,
    );
    final dangling = clone(base);
    dangling['steps'][0]['expressionFrom'] = 'missing';
    expect(
      () => TeachingEngineDocument.validate(dangling),
      throwsFormatException,
    );
  });

  testWidgets(
    'a new course and renamed stages run from config with their own labels and expression reuse',
    (tester) async {
      final course = clone(content['lessons'][1]);
      course['id'] = 'configured-third-course';
      course['title'] = '配置接入验证';
      course['wordClasses']['proposal'] = '名词';
      final ids = <String, String>{
        for (final s in course['steps']) s['id']: 'custom-${s['id']}',
      };
      for (final s in course['steps']) {
        s['id'] = ids[s['id']];
        for (final field in ['preferSuccessful', 'reviewCandidates']) {
          if (s[field] is List)
            s[field] = [for (final ref in s[field]) ids[ref]];
        }
        if (s['expressionFrom'] != null)
          s['expressionFrom'] = ids[s['expressionFrom']];
      }
      (content['lessons'] as List).add(course);
      final f = TrialFixture(course['id']);
      addTearDown(() {
        f.close();
        (content['lessons'] as List).remove(course);
      });
      await f.c.initialize();
      expect(f.c.activeCourse.title, '配置接入验证');
      f.c.spokenExamples['custom-B13'] = 'Despite the difficulty, I can try.';
      f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == 'custom-B14');
      f.c.prepareStage();
      expect(jsonEncode(f.c.board), contains('Despite the difficulty'));
      f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == 'custom-B15');
      f.c.prepareStage();
      f.c.courseMode = true;
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(trialFrame(f, const Size(844, 390)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('名词'), findsOneWidget);
      expect(find.text(f.c.board[2]['text']), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
