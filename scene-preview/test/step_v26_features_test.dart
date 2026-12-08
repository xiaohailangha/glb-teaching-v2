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
      final durations = <double>[];
      var leftTilt = 0.0,
          rightTilt = 0.0,
          boardYaw = 0.0,
          nod = 0.0,
          surprise = 0.0,
          lean = 0.0,
          proud = 0.0;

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
          expect(motion.duration, inInclusiveRange(1.4, 3.2));
          expect(motion.intensity, inInclusiveRange(.55, .82));
          durations.add(motion.duration);
          expect(motion.at(0), motion.at(motion.duration));
          for (var frame = 0; frame <= 48; frame++) {
            final pose = motion.at(motion.duration * frame / 48);
            within(pose.left.upper, TrialMotion.leftUpper);
            within(pose.right.upper, TrialMotion.rightUpper);
            within(pose.left.forearm, TrialMotion.leftForearm);
            within(pose.right.forearm, TrialMotion.rightForearm);
            within(pose.left.wrist, TrialMotion.leftWrist);
            within(pose.right.wrist, TrialMotion.rightWrist);
            within(pose.headPitch, (-.10001, .18001));
            within(pose.headRoll, (-.24001, .24001));
            within(pose.headYaw, (-.36001, .36001));
            within(pose.chest, (-.11001, .11001));
            within(pose.gaze, (-.38001, .38001));
            if (pose.headYaw > .24) expect(pose.gaze, greaterThan(.25));
            leftTilt = min(leftTilt, pose.headRoll);
            rightTilt = max(rightTilt, pose.headRoll);
            boardYaw = max(boardYaw, pose.headYaw);
            nod = max(nod, pose.headPitch);
            surprise = min(surprise, pose.headPitch);
            lean = min(lean, pose.chest);
            proud = max(proud, pose.chest);
          }
        }
      }
      expect(ids, hasLength(100));
      expect(styles, hasLength(100));
      expect(emotions, hasLength(12));
      expect(durations.reduce(min), 1.4);
      expect(durations.reduce(max), 3.2);
      expect(leftTilt, lessThan(-.21));
      expect(rightTilt, greaterThan(.21));
      expect(boardYaw, greaterThan(.33));
      expect(nod, greaterThan(.15));
      expect(surprise, lessThan(-.095));
      expect(lean, lessThan(-.095));
      expect(proud, greaterThan(.095));
    },
  );

  test(
    'the ten poke movements use separate bags and safe joint limits throughout',
    () {
      final deck = MotionDeck(random: Random(31));
      final moves = [
        ...TrialMotion.headPokeReactions,
        ...TrialMotion.bodyPokeReactions,
      ];
      expect(moves.map((move) => move.id).toSet(), {
        'headGiggle',
        'headDodgeLeft',
        'headDodgeRight',
        'headPout',
        'headGuardWave',
        'bodyTickle',
        'bodyStartleBack',
        'bodyShrugDodge',
        'bodyPushWave',
        'bodyLookDown',
      });
      final drawn = <LeoPokeZone, List<TrialMotion>>{
        for (final zone in LeoPokeZone.values) zone: [],
      };
      for (var i = 0; i < 20; i++) {
        for (final zone in LeoPokeZone.values) {
          drawn[zone]!.add(deck.nextPoke(zone));
        }
      }
      for (final (zone, bag) in drawn.entries.map(
        (entry) => (entry.key, entry.value),
      )) {
        final expected =
            (zone == LeoPokeZone.head
                    ? TrialMotion.headPokeReactions
                    : TrialMotion.bodyPokeReactions)
                .toSet();
        for (var i = 0; i < bag.length; i += 5) {
          expect(bag.skip(i).take(5).toSet(), expected);
          if (i > 0) expect(bag[i], isNot(bag[i - 1]));
        }
      }
      final signatures = <String>{};
      double within(double angle, (double, double) span) {
        expect(angle, inInclusiveRange(span.$1 - 1e-8, span.$2 + 1e-8));
        return angle;
      }

      for (final move in moves) {
        expect(move.duration, inInclusiveRange(1.9, 2.3));
        expect(move.at(0), move.at(move.duration));
        expect(move.at(.14), isNot(move.at(0)));
        signatures.add([move.at(.14), move.at(.43), move.at(.79)].toString());
        for (var i = 0; i <= 120; i++) {
          final pose = move.at(move.duration * i / 120);
          within(pose.headPitch, (-.15, .20));
          within(pose.headYaw, (-.28, .28));
          within(pose.headRoll, (-.24, .24));
          within(pose.chest, (-.11, .12));
          within(pose.gaze, (-.42, .42));
          within(pose.left.upper, TrialMotion.leftUpper);
          within(pose.right.upper, TrialMotion.rightUpper);
          within(pose.left.forearm, TrialMotion.leftForearm);
          within(pose.right.forearm, TrialMotion.rightForearm);
          within(pose.left.wrist, TrialMotion.leftWrist);
          within(pose.right.wrist, TrialMotion.rightWrist);
        }
      }
      expect(signatures, hasLength(10));
      final byName = {for (final move in moves) move.id: move};
      expect(byName['headGiggle']!.at(.12).headPitch, closeTo(-.15, 1e-8));
      expect(byName['headDodgeLeft']!.at(.25).gaze, -.42);
      expect(byName['headDodgeRight']!.at(.25).gaze, .42);
      expect(byName['headPout']!.emotionAt(.12), 'surprised');
      expect(byName['headPout']!.emotionAt(.36), 'angry');
      expect(byName['bodyStartleBack']!.emotionAt(.5), 'proud');
      final lookDown = byName['bodyLookDown']!;
      expect(lookDown.at(.42).headPitch, .20);
      expect(lookDown.at(.72).headPitch, closeTo(-.06, 1e-8));
      expect(lookDown.emotionAt(.72), 'confused');
      expect(LeoPokeZone.forCanvasTap(55.99, 100), LeoPokeZone.head);
      expect(LeoPokeZone.forCanvasTap(56, 100), LeoPokeZone.body);

      final reaction = TrialReaction()..trigger('poke', 0, byName['headPout']);
      final speech = {'AA': 1.0, 'JawOpen': .61};
      reaction.apply(speech, .43, pose: reaction.pose(.43), speaking: true);
      expect(speech['AA'], 1);
      expect(speech['JawOpen'], .61);
      expect(speech['Emotion_angry'], greaterThan(0));
    },
  );

  test('all twelve spoken expressions yield to articulation and keep their distinct upper faces', () {
    final byEmotion = {
      for (final motion in MotionDeck.variants.values.expand((value) => value))
        motion.emotion: motion,
    };
    final profiles = <String>{};
    const upper = [
      'SmileEyes',
      'Curious',
      'Attentive',
      'BrowLeft',
      'BrowRight',
    ];
    for (final entry in byEmotion.entries) {
      final move = entry.value, emotion = entry.key;
      final reaction = TrialReaction()..trigger('explain', 0, move);
      final at = move.duration * .35;
      final pose = reaction.pose(at)!;
      final wide = {'AA': 1.0, 'JawOpen': .61, 'Blink': .3};
      final light = {'AA': .18, 'JawOpen': .21, 'Blink': .3};
      final between = {'AA': 0.0, 'Blink': .3};
      final idle = {'AA': 1.0, 'Blink': .3};
      reaction.apply(wide, at, pose: pose, speaking: true);
      reaction.apply(light, at, pose: pose, speaking: true);
      reaction.apply(between, at, pose: pose, speaking: true);
      reaction.apply(idle, at, pose: pose);
      final key = 'Emotion_' + emotion, blink = 'EmotionBlink_' + emotion;
      expect(wide[key], closeTo(pose.expression * .15, 1e-8));
      expect(light[key], closeTo(pose.expression * (1 - .85 * .18), 1e-8));
      expect(between[key], closeTo(pose.expression, 1e-8));
      expect(idle[key], closeTo(pose.expression, 1e-8));
      expect(wide[blink], closeTo(wide[key]! * .3, 1e-8));
      expect(wide['AA'], 1);
      expect(wide['JawOpen'], .61);
      expect(light['AA'], .18);
      expect(light['JawOpen'], .21);
      expect(
        upper.map((name) => wide[name]),
        upper.map((name) => between[name]),
      );
      final profile = upper.map((name) => wide[name]!).toList();
      expect(profile.reduce(max), inInclusiveRange(.45, .85));
      profiles.add(profile.join(','));
      expect(reaction.pose(move.duration + .01), isNull);
    }
    expect(profiles, hasLength(12));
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
    'voice illuminates the full progress rail from zero while keeping its 2px layout',
    (tester) async {
      final volume = ValueNotifier<double>(0);
      addTearDown(volume.dispose);
      Future<void> render({
        bool reduced = false,
        bool waiting = true,
        double progress = 0,
      }) => tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: SizedBox(
                width: 200,
                child: TrialLessonProgress(
                  progress: progress,
                  waiting: waiting,
                  micLevel: volume,
                ),
              ),
            ),
          ),
        ),
      );
      final fill = find.byKey(const ValueKey('trial-listening-progress-fill'));
      final bar = find.byType(LinearProgressIndicator);
      BoxShadow glow() =>
          (tester.widget<DecoratedBox>(fill).decoration as BoxDecoration)
              .boxShadow!
              .single;
      await render();
      expect(tester.getSize(bar), const Size(200, 2));
      expect(fill, findsNothing);
      volume.value = .25;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getSize(fill).width, closeTo(85.72, .2));
      expect(tester.getSize(fill).height, closeTo(2.375, .01));
      expect(glow().blurRadius, 9);
      expect(glow().color.a, closeTo(.475, 1e-5));
      volume.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getSize(fill), const Size(200, 3.5));
      expect(glow().blurRadius, 12);
      expect(glow().color.a, closeTo(.85, 1e-5));
      expect(tester.getSize(bar.first), const Size(200, 2));
      await render(progress: .4);
      expect(tester.getSize(fill), const Size(200, 3.5));
      volume.value = 0;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(fill, findsNothing);
      volume.value = 1;
      await render(progress: .4, reduced: true);
      expect(fill, findsNothing);
      expect(
        tester.widget<LinearProgressIndicator>(bar).color,
        const Color(0xFFBDE5DD),
      );
      await render(progress: .4, waiting: false);
      expect(fill, findsNothing);
      expect(tester.getSize(bar), const Size(200, 2));
    },
  );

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
      expect(paint, findsOneWidget);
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
