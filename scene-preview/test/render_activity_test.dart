import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_scene/scene.dart';
// Exercise the actual tick/repaint gate used by SceneView.maxFrameRate.
// ignore: implementation_imports
import 'package:flutter_scene/src/widgets/scene_tick_clock.dart';
import 'package:snow_speaks/core/avatar/scene/render_budget.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';

void main() {
  test(
    'trial quality presets keep an antialiasing floor and mobile shadows',
    () {
      RenderBudget trial(
        String value, {
        bool mobile = true,
        AntiAliasingMode desktopAa = AntiAliasingMode.msaa,
      }) => RenderBudget.resolve(
        value,
        mobileBrowser: mobile,
        centeredTrial: true,
        desktopAntiAliasing: desktopAa,
      );
      for (final quality in ['high', 'medium']) {
        final mobile = trial(quality);
        expect(
          [mobile.scale, mobile.minScale, mobile.shadowMapResolution],
          [1, .85, 1024],
        );
        expect(mobile.shadows, isTrue);
        expect(mobile.ambientOcclusion, isFalse);
        expect(mobile.antiAliasing, AntiAliasingMode.msaa);
      }
      final low = trial('low');
      expect([low.scale, low.minScale, low.shadowMapResolution], [.85, .75, 0]);
      expect(low.shadows || low.ambientOcclusion, isFalse);
      expect(low.antiAliasing, AntiAliasingMode.smaa);
      final desktop = trial('medium', mobile: false);
      expect(
        [desktop.scale, desktop.minScale, desktop.shadowMapResolution],
        [1, .8, 2048],
      );
      expect(desktop.ambientOcclusion, isFalse);
      expect(
        trial(
          'high',
          mobile: false,
          desktopAa: AntiAliasingMode.taa,
        ).antiAliasing,
        AntiAliasingMode.taa,
      );
      expect(
        trial('high', desktopAa: AntiAliasingMode.taa).antiAliasing,
        AntiAliasingMode.msaa,
      );
      expect(
        RenderBudget.resolve('medium', mobileBrowser: true).antiAliasing,
        AntiAliasingMode.none,
      );
    },
  );

  test('trial quality falls through scale, shadow size, SMAA and FXAA', () {
    var budget = RenderBudget.resolve(
      'high',
      mobileBrowser: false,
      centeredTrial: true,
    );
    expect(budget.scale, 1);
    while (budget.scale > budget.minScale + .001) {
      budget = budget.nextTrialBudget()!;
      expect(budget.ambientOcclusion, isFalse);
      expect(budget.shadowMapResolution, 2048);
    }
    expect(budget.scale, closeTo(budget.minScale, .001));
    budget = budget.nextTrialBudget()!;
    expect(budget.ambientOcclusion, isFalse);
    expect(budget.shadowMapResolution, 1024);
    budget = budget.nextTrialBudget()!;
    expect(budget.antiAliasing, AntiAliasingMode.smaa);
    budget = budget.nextTrialBudget()!;
    expect(budget.antiAliasing, AntiAliasingMode.fxaa);
    expect(budget.shadows, isTrue);
    expect(budget.nextTrialBudget(), isNull);
  });

  test('trial AO comparison lowers AO before changing shadows', () {
    var budget = RenderBudget.resolve(
      'high',
      mobileBrowser: false,
      centeredTrial: true,
      trialAmbientOcclusion: true,
    );
    while (budget.scale > budget.minScale + .001) {
      budget = budget.nextTrialBudget()!;
    }
    expect(budget.ambientOcclusion, isTrue);
    final cheaper = budget.nextTrialBudget()!;
    expect(cheaper.ambientOcclusion, isFalse);
    expect(cheaper.shadowMapResolution, budget.shadowMapResolution);
  });

  test('unavailable offscreen MSAA selects SMAA before FXAA', () {
    expect(
      trialAntiAliasingFallback(
        AntiAliasingMode.msaa,
        AntiAliasingMode.msaa,
        smaaSupported: true,
      ),
      AntiAliasingMode.msaa,
    );
    expect(
      trialAntiAliasingFallback(
        AntiAliasingMode.msaa,
        AntiAliasingMode.fxaa,
        smaaSupported: true,
      ),
      AntiAliasingMode.smaa,
    );
    expect(
      trialAntiAliasingFallback(
        AntiAliasingMode.msaa,
        AntiAliasingMode.fxaa,
        smaaSupported: false,
      ),
      AntiAliasingMode.fxaa,
    );
  });

  test(
    'mobile presets preserve formal cadence even while waiting or paused',
    () {
      for (final quality in ['high', 'medium', 'low', 'default']) {
        final active = RenderBudget.resolve(quality, mobileBrowser: true);
        final idle = RenderBudget.resolve(
          quality,
          mobileBrowser: true,
          idle: true,
        );
        final resumed = RenderBudget.resolve(quality, mobileBrowser: true);
        final expected = quality == 'low' ? 30 : 60;
        expect(active.fps, expected);
        expect(idle.fps, expected);
        expect(resumed.fps, expected);
        expect(idle.scale, active.scale);
        expect(idle.minScale, active.minScale);
        expect(idle.shadows, active.shadows);
      }
    },
  );

  test('desktop quality budgets do not depend on lesson activity', () {
    for (final preset in {'low': 30.0, 'medium': 60.0, 'high': 120.0}.entries) {
      final active = RenderBudget.resolve(preset.key, mobileBrowser: false);
      final idle = RenderBudget.resolve(
        preset.key,
        mobileBrowser: false,
        idle: true,
      );
      expect(active.fps, preset.value);
      expect(idle.fps, preset.value);
      expect(idle.scale, active.scale);
      expect(idle.minScale, active.minScale);
      expect(idle.shadows, active.shadows);
    }
  });

  test('SceneView pacing retains formal 60 fps across trial activity', () {
    for (final vsync in [60, 120]) {
      final clock = SceneTickClock();
      var callback = 0;
      for (final idle in [false, true, false]) {
        // SceneView.didUpdateWidget clears this deadline when the cap changes.
        clock.clearDeadline();
        final budget = RenderBudget.resolve(
          'high',
          mobileBrowser: true,
          idle: idle,
        );
        var rendered = 0;
        for (var i = 0; i < vsync * 3; i++, callback++) {
          final raw = Duration(
            microseconds: (callback * 1000000 / vsync).round(),
          );
          if (clock.isDue(clock.normalize(raw), budget.fps)) rendered++;
        }
        // Include the initial immediately rendered frame at a cap transition.
        expect(
          rendered,
          inInclusiveRange(budget.fps * 3 - 1, budget.fps * 3 + 1),
        );
      }
    }
  });

  test(
    'render activity survives avatar readiness without classroom rebuilds',
    () {
      final controller = LessonController();
      final commands = <Map<String, Object?>>[];
      var rebuilds = 0;
      controller.attach(commands.add);
      controller.addListener(() => rebuilds++);
      controller.setRenderIdle(true);
      expect(controller.renderIdle, true);
      expect(commands, isEmpty);
      expect(rebuilds, 0);
      controller.handle({'event': 'ready'});
      expect(commands.last, {'type': 'render-activity', 'idle': true});
      commands.clear();
      rebuilds = 0;
      controller.setRenderIdle(true);
      expect(commands, isEmpty);
      controller.setRenderSettings({
        'type': 'render-settings',
        'quality': 'high',
        'adaptive': true,
      });
      expect(controller.renderIdle, true);
      controller.setRenderIdle(false);
      expect(commands.last, {'type': 'render-activity', 'idle': false});
      controller.setRenderIdle(false);
      controller.setRenderIdle(true);
      expect(
        commands.where((command) => command['type'] == 'render-activity'),
        [
          {'type': 'render-activity', 'idle': false},
          {'type': 'render-activity', 'idle': true},
        ],
      );
      expect(rebuilds, 0);
      controller.dispose();
    },
  );

  test('active cap is resynchronized after a temporarily unready avatar', () {
    final controller = LessonController();
    final commands = <Map<String, Object?>>[];
    controller.attach(commands.add);
    controller.handle({'event': 'ready'});
    expect(commands.last, {'type': 'render-activity', 'idle': false});
    controller.setRenderIdle(true);
    controller.ready = false;
    controller.setRenderIdle(false);
    commands.clear();
    controller.handle({'event': 'ready'});
    expect(commands.last, {'type': 'render-activity', 'idle': false});
    controller.dispose();
  });
}
