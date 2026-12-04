import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/scene_runtime.dart';
import 'package:snow_speaks/core/avatar/scene/trial_motion.dart';
import 'package:snow_speaks/core/avatar/scene/trial_reaction.dart';
import 'package:snow_speaks/features/lesson/application/trial_classroom_effects.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_fireworks.dart';
import 'package:snow_speaks/features/lesson/presentation/trial_aurora_atmosphere.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';

void main() {
  testWidgets(
    'voice moves only falling snow and a new gust lifts 14 to 18 sparks',
    (tester) async {
      const size = Size(844, 310);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> weather(
        String key,
        double voice,
        int gust, [
        WeatherAtmosphereMode mode = WeatherAtmosphereMode.snow,
      ]) => tester.pumpWidget(
        MaterialApp(
          home: WeatherAtmosphere(
            key: ValueKey(key),
            mode: mode,
            voiceLevel: voice,
            gustPulse: gust,
          ),
        ),
      );
      dynamic painter() => tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(WeatherAtmosphere),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter;
      Future<void> frame([int count = 1]) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      Future<double> drift(String key, double voice) async {
        await weather(key, voice, 0);
        await frame(18);
        return (painter().flakes as List).first.x as double;
      }

      final still = await drift('still', 0);
      expect(await drift('below-threshold', .06), closeTo(still, 1e-6));
      expect(await drift('spoken', .80), greaterThan(still + 4));
      Iterable<dynamic> sparks() =>
          (painter().snowSparks as List).where((spark) => spark.gust as bool);
      expect(sparks(), isEmpty);
      await weather('spoken', 0, 1);
      await frame();
      expect(sparks().length, inInclusiveRange(14, 18));
      expect(
        sparks().every((s) => s.life >= .65 && s.life <= 1.05 && s.vy < 0),
        isTrue,
      );
      final x = sparks().first.x as double;
      await frame(4);
      expect(sparks().first.x, isNot(x));
      final count = sparks().length;
      await weather('spoken', 0, 1);
      await frame();
      expect(sparks().length, count);
      await frame(72);
      expect(sparks(), isEmpty);
      await weather('spoken', 1, 2, WeatherAtmosphereMode.rain);
      await frame(3);
      expect((painter().drops as List), isNotEmpty);
      expect(sparks(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'aurora fades up at three, grows, fades on a broken streak and supports URL preview',
    (tester) async {
      Future<void> aurora(
        int consecutive, {
        bool preview = false,
        bool paused = false,
        bool reduced = false,
      }) => tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: TrialAuroraAtmosphere(
              consecutive: consecutive,
              preview: preview,
              paused: paused,
            ),
          ),
        ),
      );
      final paint = find.descendant(
        of: find.byType(TrialAuroraAtmosphere),
        matching: find.byType(CustomPaint),
      );
      double strength() {
        final dynamic painter = tester.widget<CustomPaint>(paint).painter;
        return painter.light.value.strength as double;
      }

      await aurora(2);
      await tester.pump(const Duration(seconds: 1));
      expect(strength(), 0);
      await aurora(3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(strength(), closeTo(.045, .005));
      await tester.pump(const Duration(milliseconds: 450));
      expect(strength(), closeTo(.09, .001));
      await aurora(4);
      await tester.pump(const Duration(milliseconds: 900));
      expect(strength(), closeTo(.125, .001));
      await aurora(7);
      await tester.pump(const Duration(milliseconds: 900));
      expect(strength(), closeTo(.16, .001));
      await aurora(0);
      await tester.pump(const Duration(milliseconds: 600));
      expect(strength(), closeTo(.08, .005));
      await tester.pump(const Duration(milliseconds: 600));
      expect(strength(), 0);
      final preview = TrialAuroraAtmosphere.previewFrom(
        Uri.parse('https://example.test/scene/step-trial/?aurora=1'),
      );
      expect(preview, isTrue);
      expect(
        TrialAuroraAtmosphere.previewFrom(Uri.parse('?aurora=0')),
        isFalse,
      );
      await aurora(0, preview: preview);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(strength(), closeTo(.125, .001));
      await aurora(5, paused: true);
      expect(paint, findsNothing);
      await aurora(5, reduced: true);
      expect(paint, findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('board attention is an independent arc and idle reactions ease out before resuming', () {
    final reaction = TrialReaction();
    final deck = MotionDeck();
    final round = List.generate(4, (_) => deck.nextIdleAlive());
    final second = List.generate(4, (_) => deck.nextIdleAlive());
    expect(round.map((m) => m.id).toSet(), {
      'lookUp',
      'lookAround',
      'tiltBlink',
      'exhale',
    });
    expect(second.toSet(), round.toSet());
    expect(second.first, isNot(round.last));
    final motion = round.first;
    reaction.trigger('idle-alive', 10, motion);
    reaction.glanceAtBoard(10);
    expect(reaction.boardAttention(10), 0);
    expect(reaction.boardAttention(10.2), 1);
    expect(reaction.boardAttention(11.2), 0);
    expect(reaction.motion, same(motion));
    final previous = reaction.pose(10.7)!.expression;
    reaction.stopIdle(10.7);
    expect(reaction.pose(10.7)!.expression, previous);
    expect(reaction.pose(10.82)!.expression, lessThan(previous));
    expect(reaction.pose(10.96), isNull);
  });

  test('trial camera takes 350 ms in both directions and preserves continuity when reversed', () {
    final focus = TrialCameraFocus();
    focus.retarget(true, 1);
    expect(focus.at(1), 0);
    expect(focus.at(1.175), closeTo(.5, 1e-9));
    expect(focus.at(1.35), closeTo(1, 1e-9));
    focus.retarget(false, 1.4);
    final shrinking = focus.at(1.52);
    expect(shrinking, inExclusiveRange(0, 1));
    focus.retarget(true, 1.52);
    expect(focus.at(1.52), shrinking);
    expect(focus.at(1.87), closeTo(1, 1e-9));
    focus.retarget(false, 2);
    expect(focus.at(2.35), closeTo(0, 1e-9));
  });

  test(
    'cumulative passes persist and only exact milestones emit cold fireworks',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final effects = TrialClassroomEffects(
        preferences: Future.value(preferences),
      );
      final rounds = <int>[];
      addTearDown(effects.dispose);
      effects.fireworks.addListener(() {
        if (effects.fireworks.value?.cold == true)
          rounds.add(preferences.getInt(TrialClassroomEffects.totalPassedKey)!);
      });
      for (var i = 1; i <= 145; i++) {
        await effects.pass(newlyPassed: true);
        if (i == 64) effects.resetPresentation();
      }
      await effects.pass(newlyPassed: false);
      expect(rounds, [5, 10, 20, 30, 40, 50, 60, 80, 100, 120, 140]);
      expect(preferences.getInt(TrialClassroomEffects.totalPassedKey), 145);
      final reopened = TrialClassroomEffects(
        preferences: Future.value(preferences),
      );
      addTearDown(reopened.dispose);
      await Future.wait(
        List.generate(15, (_) => reopened.pass(newlyPassed: true)),
      );
      expect(preferences.getInt(TrialClassroomEffects.totalPassedKey), 160);
      expect(reopened.fireworks.value?.cold, isTrue);
    },
  );

  testWidgets(
    'cold fireworks use silver colors for 4.5 seconds and hide with reduced motion',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: LessonFireworks(seed: 32, cold: true)),
      );
      await tester.pump();
      expect(LessonFireworks.coldColors, const [
        Color(0xFFF4F8FF),
        Color(0xFFCFEFE7),
      ]);
      final dynamic painter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(LessonFireworks),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter;
      expect(
        (painter.shells as List).every(
          (shell) => LessonFireworks.coldColors.contains(shell.tint),
        ),
        isTrue,
      );
      await tester.pump(const Duration(milliseconds: 4400));
      expect(painter.motion.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(painter.motion.value, 1);
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: LessonFireworks(seed: 32, cold: true),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(LessonFireworks),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    },
  );
}
