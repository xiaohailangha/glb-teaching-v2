import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/course_resources.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/domain/course_catalog.dart';
import 'package:snow_speaks/features/lesson/presentation/course_library_page.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_page.dart';
import 'package:snow_speaks/features/settings/presentation/settings_panel.dart';

Map<String, dynamic> catalogFixture() => {
  'categories': [
    {'title': '认识彼此'},
    {'title': '日常活动'},
  ],
  'units': [
    {'id': 'U01', 'title': '打招呼', 'category': '认识彼此'},
    {'id': 'U05', 'title': '自我介绍', 'category': '认识彼此'},
    {'id': 'U07', 'title': '交换喜好', 'category': '日常活动'},
  ],
  'courses': [
    {
      'id': 'U01-01',
      'number': 1,
      'title': '你好',
      'goal': '见面问候',
      'category': '认识彼此',
      'unit': 'U01',
      'status': 'pending',
    },
    {
      'id': 'U05-01',
      'number': 11,
      'title': '认识新朋友',
      'goal': '认识彼此',
      'category': '认识彼此',
      'unit': 'U05',
      'status': 'published',
      'plan': 'assets/guided/published/U05-01.json',
    },
    {
      'id': 'U07-03',
      'number': 23,
      'title': '问问对方的喜好',
      'goal': '谈论喜好',
      'category': '日常活动',
      'unit': 'U07',
      'status': 'pending',
    },
    {
      'id': 'U05-02',
      'number': 12,
      'title': '打招呼后接着聊',
      'goal': '接着聊',
      'category': '认识彼此',
      'unit': 'U05',
      'status': 'pending',
    },
  ],
};

FormalDirectory directory() => FormalDirectory(catalogFixture());

void main() {
  final active = find.byKey(const ValueKey('active-course-target'));
  for (final size in [const Size(844, 390), const Size(1280, 900)]) {
    testWidgets('formal directory filters and locks pending courses at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final selected = <CourseInfo>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CourseLibraryPage(
            directory: directory(),
            onSelected: selected.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('正式课程'), findsNothing);
      await tester.tap(find.text('自我介绍'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Semantics>(active).properties.label,
        contains('认识新朋友'),
      );
      await tester.tap(find.text('日常活动'));
      await tester.pumpAndSettle();
      expect(find.text('交换喜好'), findsOneWidget);
      final locked = tester.widget<Semantics>(active).properties;
      expect(locked.enabled, isFalse);
      expect(locked.onTap, isNull);
      expect(locked.label, '未开放：问问对方的喜好');
      await tester.tap(active, warnIfMissed: false);
      await tester.pump();
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(selected, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the cards appear once and stop at each end', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CourseLibraryPage(directory: directory(), onSelected: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final back = find.widgetWithIcon(IconButton, Icons.chevron_left);
    final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
    final deck = find.byKey(const ValueKey('course-deck'));
    expect(find.text('01 / 02'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget);
    expect(tester.widget<IconButton>(back).onPressed, isNull);
    await tester.drag(deck, const Offset(350, 0));
    await tester.pumpAndSettle();
    expect(find.text('01 / 02'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('02 / 02'), findsOneWidget);
    expect(tester.widget<Semantics>(active).properties.onTap, isNull);
    expect(tester.widget<IconButton>(next).onPressed, isNull);
    await tester.drag(deck, const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(find.text('02 / 02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the signed-in classroom starts at the avatar home', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final resources = CourseResources.instance;
    final previous = resources.catalog;
    resources.catalog = catalogFixture();
    addTearDown(() => resources.catalog = previous);
    final avatar = LessonController();
    addTearDown(avatar.dispose);
    await tester.pumpWidget(
      MaterialApp(home: LessonPage(sharedController: avatar)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CourseLibraryPage), findsNothing);
    final hello = find.text('hello');
    final courses = find.byTooltip('课程');
    final settings = find.byTooltip('设置');
    expect(tester.getCenter(hello).dx, greaterThan(400));
    expect(tester.getTopLeft(courses).dy, lessThan(50));
    expect(tester.getTopLeft(settings).dy, tester.getTopLeft(courses).dy);
    expect(
      tester.getCenter(settings).dx,
      greaterThan(tester.getCenter(courses).dx),
    );
    await tester.tap(courses);
    await tester.pumpAndSettle();
    expect(find.byType(CourseLibraryPage), findsOneWidget);
    await tester.tap(find.byTooltip('关闭课程'));
    await tester.pumpAndSettle();
    expect(hello, findsOneWidget);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      expect(find.byType(MyLearningPage), findsOneWidget);
      await tester.tap(find.byTooltip('关闭我的'));
      await tester.pumpAndSettle();
      expect(hello, findsOneWidget);
  });

  testWidgets('reopening returns to the selected course and its course pack', (
    tester,
  ) async {
    CourseInfo? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCourseLibrary(
              context,
              directory: directory(),
              initialCourseId: 'U05-01',
              onSelected: (course) => selected = course,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Semantics>(active).properties.label,
      contains('认识新朋友'),
    );
    await tester.tap(active);
    await tester.pumpAndSettle();
    expect(selected?.id, 'U05-01');
    expect(selected?.asset, 'assets/guided/published/U05-01.json');
    expect(find.byType(CourseLibraryPage), findsNothing);
  });
}
