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
      final hasLegacyTheme = size.width == 320;
      SharedPreferences.setMockInitialValues({
        if (hasLegacyTheme) 'trial.stageTheme': 'nordic',
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final settings = AppSettings();
      await tester.runAsync(settings.load);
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
      expect(
        store.getString('trial.stageTheme'),
        hasLegacyTheme ? 'nordic' : null,
      );
      expect(store.containsKey('trial.studioTimeMode'), false);
      expect(settings.studioTimeMode, TrialStudioTimeMode.auto);
      final studioHeading = find.text('画室时段');
      if (const bool.fromEnvironment('SNOW_STEP_TRIAL')) {
        expect(studioHeading, findsOneWidget);
        await tester.ensureVisible(studioHeading);
        await tester.pumpAndSettle();
        Finder card(TrialStudioTimeMode mode) =>
            find.byKey(ValueKey('studio-time-${mode.name}'));
        for (final mode in TrialStudioTimeMode.values) {
          expect(card(mode), findsOneWidget);
          expect(tester.getSize(card(mode)).height, 40);
        }
        final auto = tester.getRect(card(TrialStudioTimeMode.auto));
        final morning = tester.getRect(card(TrialStudioTimeMode.morning));
        final day = tester.getRect(card(TrialStudioTimeMode.day));
        final evening = tester.getRect(card(TrialStudioTimeMode.evening));
        final night = tester.getRect(card(TrialStudioTimeMode.night));
        expect(auto.left, morning.left);
        expect(auto.right, day.right);
        expect(auto.bottom, lessThan(morning.top));
        expect(morning.top, day.top);
        expect(evening.top, night.top);
        expect(morning.left, evening.left);
        expect(day.left, night.left);
        expect(morning.bottom, lessThan(evening.top));
        for (final mode in [
          ...TrialStudioTimeMode.values.skip(1),
          TrialStudioTimeMode.auto,
        ]) {
          await tester.ensureVisible(card(mode));
          await tester.tap(card(mode));
          await tester.pumpAndSettle();
          expect(settings.studioTimeMode, mode);
          expect(store.getString('trial.studioTimeMode'), mode.name);
        }
      } else {
        expect(studioHeading, findsNothing);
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
