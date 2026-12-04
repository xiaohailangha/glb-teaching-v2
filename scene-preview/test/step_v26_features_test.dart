import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/trial_motion.dart';
import 'package:snow_speaks/core/avatar/scene/trial_reaction.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/application/review_replay_links.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';
import 'package:snow_speaks/features/lesson/presentation/step_trial_page.dart';
import 'package:snow_speaks/features/lesson/presentation/trial_classroom_light.dart';

void main() {
  testWidgets('welcome snow pauses behind a modal and in the background', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient((_) async => http.Response('{}', 404)),
    );
    final avatar = LessonController();
    final snowPaused = ValueNotifier<bool>(false);
    addTearDown(auth.dispose);
    addTearDown(avatar.dispose);
    addTearDown(snowPaused.dispose);
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: StepTrialPage(
          auth: auth,
          sharedController: avatar,
          snowfallPaused: snowPaused,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(WeatherAtmosphere), findsNothing);
    expect(snowPaused.value, false);
    await tester.tap(find.byTooltip('课程'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    expect(snowPaused.value, true);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(snowPaused.value, false);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(snowPaused.value, true);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(snowPaused.value, false);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    '100 choreographies keep their own shuffle bags and authored FK limits',
    () {
      final deck = MotionDeck(random: Random(26));
      const counts = [10, 22, 10, 10, 12, 10, 10, 6, 10];
      final ids = <String>{}, styles = <String>{}, emotions = <String>{};
      void within(double angle, (double, double) span) {
        expect(angle, inInclusiveRange(span.$1, span.$2));
      }

      for (final (index, stage) in MotionMoment.values.indexed) {
        final count = counts[index];
        final first = List.generate(count, (_) => deck.next(stage));
        final second = List.generate(count, (_) => deck.next(stage));
        expect(first.map((move) => move.id).toSet(), hasLength(count));
        expect(
          second.map((move) => move.id).toSet(),
          first.map((move) => move.id).toSet(),
        );
        expect(first.last.id, isNot(second.first.id));
        for (final motion in first) {
          ids.add(motion.id);
          styles.add(
            [
              motion.duration,
              motion.at(motion.duration * .38),
              motion.at(motion.duration * .65),
            ].toString(),
          );
          emotions.add(motion.emotion);
          expect(motion.duration, inInclusiveRange(1, 2.4));
          expect(motion.at(0), motion.at(motion.duration));
          for (var frame = 0; frame <= 48; frame++) {
            final pose = motion.at(motion.duration * frame / 48);
            within(pose.left.upper, TrialMotion.leftUpper);
            within(pose.right.upper, TrialMotion.rightUpper);
            within(pose.left.forearm, TrialMotion.leftForearm);
            within(pose.right.forearm, TrialMotion.rightForearm);
            within(pose.left.wrist, TrialMotion.leftWrist);
            within(pose.right.wrist, TrialMotion.rightWrist);
            within(pose.headPitch, (0, .11));
            within(pose.gaze, (-.38, .38));
          }
        }
      }
      expect(ids, hasLength(100));
      expect(styles, hasLength(100));
      expect(emotions, hasLength(12));
    },
  );

  test('full-face morphs stay out of every spoken frame', () {
    final move = MotionDeck.variants[MotionMoment.celebrate]![1];
    final reaction = TrialReaction()..trigger('celebrate', 0, move);
    final spoken = {'AA': .4, 'JawOpen': .61, 'Blink': .3};
    reaction.apply(spoken, .5, pose: reaction.pose(.5), speaking: true);
    expect(spoken.keys.where((key) => key.startsWith('Emotion_')), isEmpty);
    expect(spoken['AA'], .4);
    expect(spoken['JawOpen'], .61);
    final still = {'Blink': .2};
    reaction.apply(still, .5, pose: reaction.pose(.5));
    expect(still['Emotion_surprised'], greaterThan(.68));
    reaction.apply(still, 1, pose: reaction.pose(1));
    expect(still['Emotion_happy'], greaterThan(.68));
    expect(reaction.pose(3), isNull);
  });

  test(
    'review links consume only recorded whole words and longest sentences',
    () {
      const text = '把「Hi, I’m Kai!」读完，再说 your name。nameplate 和未知词不匹配。';
      final links = reviewReplayLinks(text, [
        "hi i'm kai",
        'hi',
        'your name',
        'name',
      ]);
      expect(links.map((l) => text.substring(l.start, l.end)), [
        'Hi, I’m Kai',
        'your name',
      ]);
      expect(englishReplayKey("  What's YOUR name? "), "what's your name");
    },
  );

  testWidgets(
    'mic light follows samples and reduced motion keeps fixed width',
    (tester) async {
      final volume = ValueNotifier<double>(.05);
      addTearDown(volume.dispose);
      Future<void> render(bool reduced) => tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: SizedBox(width: 200, child: TrialMicLight(level: volume)),
            ),
          ),
        ),
      );
      final line = find.descendant(
        of: find.byType(TrialMicLight),
        matching: find.byType(DecoratedBox),
      );
      await render(false);
      final quiet = tester.getSize(line).width;
      volume.value = .95;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      expect(tester.getSize(line).width, greaterThan(quiet + 60));
      await render(true);
      final fixed = tester.getSize(line).width;
      volume.value = 0;
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.getSize(line).width, fixed);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets('classroom glow respects reduced motion $reduced', (
      tester,
    ) async {
      final pulses = ValueNotifier<int>(0);
      addTearDown(pulses.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: TrialAtmosphere(pulses: pulses),
          ),
        ),
      );
      final glow = find.descendant(
        of: find.byType(TrialAtmosphere),
        matching: find.byType(DecoratedBox),
      );
      expect(glow, findsNothing);
      pulses.value++;
      await tester.pump();
      expect(glow, findsOneWidget);
      double alpha() =>
          ((tester.widget<DecoratedBox>(glow).decoration as BoxDecoration)
                      .gradient
                  as RadialGradient)
              .colors
              .first
              .a;
      final start = alpha();
      await tester.pump(const Duration(milliseconds: 200));
      expect(alpha(), reduced ? start : greaterThan(start));
      await tester.pump(const Duration(milliseconds: 620));
      expect(glow, findsNothing);
    });
  }

  testWidgets(
    'approved snow paints above controls, suspends and hides when disabled',
    (tester) async {
      var taps = 0;
      Future<void> render({
        bool enabled = true,
        bool paused = false,
        bool reduced = false,
        WeatherAtmosphereMode mode = WeatherAtmosphereMode.snow,
      }) => tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: TextButton(
                    onPressed: () => taps++,
                    child: const Text('课堂控件'),
                  ),
                ),
                WeatherAtmosphere(
                  mode: enabled ? mode : WeatherAtmosphereMode.none,
                  paused: paused,
                ),
              ],
            ),
          ),
        ),
      );
      final paint = find.descendant(
        of: find.byType(WeatherAtmosphere),
        matching: find.byType(CustomPaint),
      );
      await render();
      await tester.pump(const Duration(milliseconds: 16));
      expect(paint, findsOneWidget);
      expect(tester.hasRunningAnimations, true);
      await tester.tap(find.text('课堂控件'));
      expect(taps, 1);
      await render(paused: true);
      await tester.pumpAndSettle();
      expect(paint, findsOneWidget);
      expect(tester.hasRunningAnimations, false);
      await render(reduced: true);
      await tester.pumpAndSettle();
      expect(paint, findsNothing);
      expect(tester.hasRunningAnimations, false);
      await render(mode: WeatherAtmosphereMode.rain);
      await tester.pump(const Duration(milliseconds: 16));
      expect(paint, findsOneWidget);
      expect(tester.hasRunningAnimations, true);
      await render(enabled: false);
      expect(paint, findsNothing);
      await render();
      expect(paint, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
