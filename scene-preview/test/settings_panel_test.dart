import 'package:flutter/material.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/trial_studio_light.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/features/settings/application/app_settings.dart';
import 'package:snow_speaks/features/settings/presentation/settings_panel.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
    const Size(1280, 900),
  ]) {
    testWidgets('settings layout and persisted controls at $size', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final settings = AppSettings();
      final lesson = LessonController();
      await tester.pumpWidget(
        MaterialApp(
          home: MyLearningPage(
            settings: settings,
            lesson: lesson,
            showClassroomFeedback: true,
            account: const LearnerAccount(
              id: 'test',
              nickname: '测试',
              phoneMasked: '199****1000',
            ),
            loadSummary: () async => {
              'chapters': 3,
              'courses': 2,
              'words': 12,
              'averageDailyHours': .25,
              'learningDays': 4,
              'completedCourses': 1,
              'learningMs': 3600000,
              'trend': [
                for (var i = 0; i < 7; i++)
                  {'date': '2026-11-0${i + 1}', 'learningMs': i * 60000},
              ],
            },
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), '小山');
      await tester.tap(find.byTooltip('保存昵称'));
      await tester.pumpAndSettle();
      expect(lesson.nickname, '小山');
      expect(find.text('探索分类'), findsOneWidget);
      expect(find.text('0.25'), findsOneWidget);
      expect(find.text('均衡'), findsNothing);
      await tester.ensureVisible(find.text('画面设置'));
      await tester.tap(find.text('画面设置'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('均衡'));
      await tester.tap(find.text('均衡'));
      await tester.pumpAndSettle();
      expect(settings.preset, RenderPreset.medium);
      await tester.ensureVisible(find.byType(Switch).first);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(settings.adaptive, false);
      final captionSwitch = find.byKey(
        const ValueKey('show-narration-captions'),
      );
      await tester.ensureVisible(captionSwitch);
      expect(settings.showCaptions, true);
      await tester.tap(captionSwitch);
      await tester.pumpAndSettle();
      expect(settings.showCaptions, false);
      final effectsSwitch = find.byKey(const ValueKey('lesson-sound-effects'));
      final hapticsSwitch = find.byKey(const ValueKey('lesson-haptics'));
      expect(settings.soundEffects, true);
      expect(settings.haptics, true);
      await tester.ensureVisible(effectsSwitch);
      await tester.tap(effectsSwitch);
      await tester.pumpAndSettle();
      expect(settings.soundEffects, false);
      expect(settings.haptics, true);
      await tester.ensureVisible(hapticsSwitch);
      await tester.tap(hapticsSwitch);
      await tester.pumpAndSettle();
      expect(settings.haptics, false);
      expect(find.text('下雪氛围'), findsNothing);
      final reloaded = AppSettings();
      await tester.runAsync(() => reloaded.load());
      expect(reloaded.showCaptions, false);
      expect(reloaded.soundEffects, false);
      expect(reloaded.haptics, false);
      reloaded.dispose();
      final store = await SharedPreferences.getInstance();
      expect(store.getString('render.quality'), 'medium');
      expect(store.getBool('render.adaptive'), false);
      expect(store.getBool('lesson.soundEffects'), false);
      expect(store.getBool('lesson.haptics'), false);
      expect(store.containsKey('lesson.snowfall'), false);
      expect(store.containsKey('trial.stageTheme'), false);
      final themeHeading = find.text('舞台背景');
      if (const bool.fromEnvironment('SNOW_STEP_TRIAL')) {
        expect(themeHeading, findsOneWidget);
        await tester.ensureVisible(themeHeading);
        await tester.pumpAndSettle();
        Finder card(TrialStageTheme theme) =>
            find.byKey(ValueKey('stage-theme-${theme.name}'));
        final nordic = tester.getTopLeft(card(TrialStageTheme.nordic));
        final cinema = tester.getTopLeft(card(TrialStageTheme.cinemaKlein));
        final pure = tester.getTopLeft(card(TrialStageTheme.pureKlein));
        final classic = tester.getTopLeft(card(TrialStageTheme.classic));
        expect(nordic.dy, cinema.dy);
        expect(pure.dy, classic.dy);
        expect(nordic.dx, pure.dx);
        expect(cinema.dx, classic.dx);
        expect(pure.dy, greaterThan(nordic.dy));
        await tester.ensureVisible(card(TrialStageTheme.cinemaKlein));
        await tester.tap(card(TrialStageTheme.cinemaKlein));
        await tester.pumpAndSettle();
        expect(settings.stageTheme, TrialStageTheme.cinemaKlein);
        expect(store.getString('trial.stageTheme'), 'cinemaKlein');
      } else {
        expect(themeHeading, findsNothing);
      }
      expect(find.textContaining('Flutter Scene'), findsNothing);
      expect(find.text('重新连接麦克风'), findsNothing);
      expect(find.text('学习'), findsNothing);
      expect(find.text('继续学习'), findsNothing);
      expect(find.text('重新开始'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      settings.dispose();
      lesson.dispose();
    });
  }
}
