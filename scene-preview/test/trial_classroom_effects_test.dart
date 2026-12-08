import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/scene_runtime.dart';
import 'package:snow_speaks/core/avatar/scene/trial_motion.dart';
import 'package:snow_speaks/core/avatar/scene/trial_reaction.dart';
import 'package:snow_speaks/features/lesson/application/trial_classroom_effects.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_fireworks.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';

void main() {
  testWidgets(
    'mobile burst restores the weather budget when it actually settles',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final effects = TrialClassroomEffects();
      addTearDown(effects.dispose);
      await effects.pass(newlyPassed: false);
      final first = effects.fireworks.value!;
      await effects.pass(newlyPassed: false);
      final current = effects.fireworks.value!;
      effects.finishFirework(first.seed);
      expect(effects.fireworks.value, current);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: effects.fireworks,
            builder: (_, event, _) => event == null
                ? const SizedBox.shrink()
                : LessonFireworks(
                    seed: event.seed,
                    mobileLite: true,
                    maxFps: 30,
                    onFinished: () => effects.finishFirework(event.seed),
                  ),
          ),
        ),
      );
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(effects.fireworks.value, current);
      for (var i = 0; i < 300 && effects.fireworks.value != null; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(effects.fireworks.value, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('only a pass pulse emits the short celebratory snow gust', (
    tester,
  ) async {
    const size = Size(844, 310);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> weather(
      String key,
      int gust, [
      WeatherAtmosphereMode mode = WeatherAtmosphereMode.snow,
    ]) => tester.pumpWidget(
      MaterialApp(
        home: WeatherAtmosphere(
          key: ValueKey(key),
          mode: mode,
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

    Iterable<dynamic> sparks() =>
        (painter().snowSparks as List).where((spark) => spark.gust as bool);
    await weather('studio', 0);
    await frame(20);
    expect(sparks(), isEmpty);
    await weather('studio', 1);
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
    await weather('studio', 1);
    await frame();
    expect(sparks().length, count);
    await frame(72);
    expect(sparks(), isEmpty);
    final snowPainter = painter();
    await weather('studio', 2, WeatherAtmosphereMode.rain);
    await frame(3);
    expect((painter().rainStreaks as List), isNotEmpty);
    expect(painter(), isNot(same(snowPainter)));
    expect(
      (snowPainter.snowSparks as List).where((s) => s.gust as bool),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
  });

  test('board attention is an independent arc and idle reactions ease out before resuming', () {
    final reaction = TrialReaction();
    final deck = MotionDeck();
    final round = List.generate(8, (_) => deck.nextIdleAlive());
    final second = List.generate(8, (_) => deck.nextIdleAlive());
    expect(round.map((m) => m.id).toSet(), {
      'lookUp',
      'lookAround',
      'tiltBlink',
      'exhale',
      'glanceSmile',
      'curiousTilt',
      'shoulderRoll',
      'weightShift',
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
    final glance = round.singleWhere((motion) => motion.id == 'glanceSmile');
    expect(glance.at(.10).gaze, isPositive);
    expect(glance.at(.10).headYaw, 0);
    expect(glance.at(.18).headYaw, isPositive);
    expect(glance.at(.18).chest, 0);
    expect(glance.at(.31).chest, isPositive);
    reaction.trigger(
      'listening',
      11,
      MotionDeck.variants[MotionMoment.listen]!.first,
    );
    reaction.trigger('idle-alive', 11.1, glance);
    expect(reaction.kind, 'listening');
  });

  test('wider trial emotions preserve the legacy pose contract', () {
    final laugh = MotionDeck.variants[MotionMoment.pass]!.first;
    final encouragement = MotionDeck.variants[MotionMoment.support]!.first;
    final reaction = TrialReaction()..trigger('correct', 0, laugh);
    final pose = reaction.pose(.5, centeredTrial: true)!;
    final weights = <String, double>{};
    reaction.apply(weights, .5, pose: pose, centeredTrial: true);
    expect(pose.headRoll.abs(), closeTo(.30, .01));
    expect(pose.left.forearm, greaterThan(1.3));
    expect(pose.right.forearm, greaterThan(1.3));
    expect(weights['SmileEyes'], greaterThanOrEqualTo(.9));
    expect(encouragement.emotionAt(.35, centeredTrial: true), 'sad');
    expect(encouragement.emotionAt(.65, centeredTrial: true), 'proud');
    expect(
      TrialMotion.atmosphericSurprise.emotionAt(.59, centeredTrial: true),
      'surprised',
    );
    expect(
      TrialMotion.atmosphericSurprise.emotionAt(.60, centeredTrial: true),
      'happy',
    );
    expect(laugh.at(.5).headRoll.abs(), lessThan(.25));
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

  test('camera scrub follows immediately, clamps, and resumes its smooth snap from the finger value', () {
    final focus = TrialCameraFocus();
    focus.scrub(.30, 1);
    expect(focus.at(1), .30);
    focus.scrub(.64, 1.12);
    expect(focus.at(1.12), .64);
    expect(focus.at(1.2), .64);
    focus.retarget(true, 1.2);
    expect(focus.at(1.2), .64);
    expect(focus.at(1.375), closeTo(.82, 1e-9));
    expect(focus.at(1.55), closeTo(1, 1e-9));
    focus.scrub(.2, 2);
    focus.retarget(false, 2);
    expect(focus.at(2.175), closeTo(.1, 1e-9));
    expect(focus.at(2.35), closeTo(0, 1e-9));
    focus.scrub(4, 3);
    expect(focus.at(3), 1);
    focus.scrub(-4, 4);
    expect(focus.at(4), 0);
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
    'Kamuro fireworks rise, form a willow crown, spawn microbursts and settle',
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
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      final rocketAges = Map<Object, num>.identity();
      var sawAscent = false, sawMicroburst = false;
      for (var frame = 0; frame < 1000; frame++) {
        await frames(1);
        for (final dynamic rocket in painter.rockets as List) {
          final age = rocket.age as num;
          final previous = rocketAges[rocket];
          if (previous != null && age > previous && rocket.ty < rocket.y) {
            sawAscent = true;
          }
          rocketAges[rocket] = age;
        }
        sawMicroburst |= (painter.sparks as List).any(
          (dynamic spark) => spark.isSubBurst == true,
        );
        if (!tester.hasRunningAnimations) break;
      }
      expect(rocketAges, isNotEmpty);
      expect(sawAscent, isTrue);
      expect(sawMicroburst, isTrue);
      expect(painter.sparks as List, isEmpty);
      expect(painter.rockets as List, isEmpty);
      expect(painter.glitter as List, isEmpty);
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: LessonFireworks(
              key: ValueKey('reduced'),
              seed: 32,
              cold: true,
            ),
          ),
        ),
      );
      await frames(100);
      final dynamic reduced = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(LessonFireworks),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter;
      expect(reduced.sparks as List, isEmpty);
      expect(reduced.rockets as List, isEmpty);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );
}
