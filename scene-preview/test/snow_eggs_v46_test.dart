import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/snow_eggs/snow_eggs.dart';

void main() {
  test('mobile-lite budget reduces door letters and fireworks with full quality by default', () {
    final full = SnowEggsEngine();
    expect(full.doorMobileLite, isFalse);
    expect(full.fireworkMobileLite, isFalse);

    (int, int) door({required bool lite}) {
      final engine = SnowEggsEngine()..doorMobileLite = lite;
      engine.resize(844, 390);
      engine.play('door');
      engine.hostSetStep(4, fastWelcome: true, waitingForInit: true);
      for (var i = 1; i <= 640; i++) {
        final recorder = ui.PictureRecorder();
        engine.frame(Canvas(recorder), i * 16.0);
        recorder.endRecording().dispose();
      }
      return (engine.dAir.length, engine.dFloor.length);
    }

    final (fullAir, fullFloor) = door(lite: false);
    final (liteAir, liteFloor) = door(lite: true);
    expect(fullAir, greaterThan(liteAir));
    expect(fullFloor, greaterThan(liteFloor));
    expect(liteAir, greaterThan(10));
    expect(liteFloor, greaterThan(10));

    int particles(SnowEggsEngine engine) {
      engine.resize(844, 390);
      engine.play('firework');
      engine.explodeHauteHanabi(420, 150, 1, false);
      return engine.fwSparks.length;
    }

    final lite = SnowEggsEngine()..fireworkMobileLite = true;
    expect(particles(full), 153);
    expect(particles(lite), 86);
  });

  test('romantic painters preserve the opaque midnight backdrop', () async {
    const size = Size(360, 240);
    final rect = Offset.zero & size;
    for (final mode in WeatherAtmosphereMode.values.where(
      isRomanticEggAtmosphere,
    )) {
      final engine = SnowEggsEngine();
      engine.resize(size.width, size.height);
      engine.play(mode.name);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        rect,
        Paint()..shader = kSnowEggsNightGradient.createShader(rect),
      );
      engine.frame(canvas, 16);
      final picture = recorder.endRecording();
      final image = await picture.toImage(
        size.width.toInt(),
        size.height.toInt(),
      );
      final pixels = (await image.toByteData())!;
      for (var offset = 3; offset < pixels.lengthInBytes; offset += 4) {
        if (pixels.getUint8(offset) != 255) {
          fail(
            '${mode.name} erased the midnight backdrop at pixel ${offset ~/ 4}',
          );
        }
      }
      image.dispose();
      picture.dispose();
    }
    expect(isRomanticEggAtmosphere(WeatherAtmosphereMode.none), isFalse);
    expect(isRomanticEggAtmosphere(WeatherAtmosphereMode.snow), isFalse);
  });

  testWidgets('door holds the open corridor and streams letters until ready', (
    tester,
  ) async {
    final phone = TextEditingController();
    final code = TextEditingController();
    final name = TextEditingController();
    final phoneFocus = FocusNode();
    final codeFocus = FocusNode();
    final nameFocus = FocusNode();
    final ready = ValueNotifier(false);
    addTearDown(() {
      ready.dispose();
      phone.dispose();
      code.dispose();
      name.dispose();
      phoneFocus.dispose();
      codeFocus.dispose();
      nameFocus.dispose();
    });

    var arrivals = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: ready,
            builder: (context, sceneReady, _) => DoorLoginStage(
              step: DoorLoginStep.entering,
              fastWelcome: true,
              sceneReady: sceneReady,
              returningNickname: '小雪',
              phoneController: phone,
              codeController: code,
              nicknameController: name,
              phoneFocus: phoneFocus,
              codeFocus: codeFocus,
              nicknameFocus: nameFocus,
              onSubmitPhone: () {},
              onSubmitCode: () {},
              onSubmitNickname: () {},
              onBackFromCode: () {},
              onBackFromNickname: () {},
              onPortalArrived: () => arrivals++,
            ),
          ),
        ),
      ),
    );
    final canvas = find
        .descendant(
          of: find.byType(DoorLoginStage),
          matching: find.byType(CustomPaint),
        )
        .first;
    Future<void> frames(int count) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await frames(260);
    final dynamic painter = tester.widget<CustomPaint>(canvas).painter;
    expect(painter.waitingForInit, isTrue);
    expect(painter.doorPhase, 'burst');
    expect(painter.airLetterCount as int, greaterThan(80));
    await tester.tapAt(const Offset(40, 40));
    await frames(120);
    expect(painter.airLetterCount as int, greaterThan(80));
    expect(arrivals, 0);
    ready.value = true;
    await frames(1);
    expect(painter.waitingForInit, isFalse);
    expect(painter.doorPhase, 'entering');
    await frames(145);
    expect(arrivals, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'gallery switches all modes and backgrounds and applies weather',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      WeatherAtmosphereMode? applied;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: SnowEggsGalleryPage(
            onApplyToClassroom: (mode) => applied = mode,
            onClose: () => closed = true,
          ),
        ),
      );

      Future<void> select(String key) async {
        final control = find.byKey(ValueKey(key));
        await tester.ensureVisible(control);
        await tester.tap(control);
        await tester.pump(const Duration(milliseconds: 16));
      }

      for (final mode in [...SnowEggsEngine.modes, 'snow']) {
        await select('eggs-mode-$mode');
      }
      await select('eggs-mode-meteor');
      for (final backdrop in SnowEggStageBackdrop.values) {
        await select('eggs-bg-${backdrop.name}');
      }
      final tilt = find.byKey(const ValueKey('eggs-tilt-slider'));
      await tester.ensureVisible(tilt);
      final initialTilt = tester.widget<Slider>(tilt).value;
      await tester.drag(tilt, const Offset(-27, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<Slider>(tilt).value, isNot(initialTilt));
      await select('eggs-replay');
      await select('eggs-apply-classroom');
      expect(applied, WeatherAtmosphereMode.meteor);
      await select('eggs-close');
      expect(closed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
