import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/trial_studio_light.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';
import 'package:snow_speaks/features/settings/application/app_settings.dart';

void main() {
  test('Option 1 (nordic) uses radial slate-blue daily and pairs warm eggs with Klein Blue', () {
    final base = trialStudioGradient(14);
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.nordic,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.none,
      ),
      same(nordicStudioRadialGradient),
    );
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.nordic,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.snow,
      ),
      same(nordicStudioRadialGradient),
    );
    // Warm golden easter eggs switch smoothly into velvet Klein Blue!
    for (final warm in [
      WeatherAtmosphereMode.fish,
      WeatherAtmosphereMode.autumn,
      WeatherAtmosphereMode.rain,
      WeatherAtmosphereMode.puppy,
    ]) {
      expect(
        resolveTrialStageGradient(
          theme: TrialStageTheme.nordic,
          classicStudioGradient: base,
          atmosphere: warm,
        ),
        same(cinemaKleinRadialGradient),
      );
    }
    // Night-sky / floral / bioluminescent ocean switch into deep midnight!
    for (final night in [
      WeatherAtmosphereMode.meteor,
      WeatherAtmosphereMode.lantern,
      WeatherAtmosphereMode.ocean,
      WeatherAtmosphereMode.bloom,
    ]) {
      expect(
        resolveTrialStageGradient(
          theme: TrialStageTheme.nordic,
          classicStudioGradient: base,
          atmosphere: night,
        ),
        same(trialMidnightStageGradient),
      );
    }
  });

  test('Option 2 (cinemaKlein), pureKlein, and classic resolve expected stage gradients', () {
    final base = trialStudioGradient(14);
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.cinemaKlein,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.none,
      ),
      same(cinemaKleinRadialGradient),
    );
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.cinemaKlein,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.ocean,
      ),
      same(abyssalKleinRadialGradient),
    );
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.pureKlein,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.snow,
      ),
      same(pureKleinRadialGradient),
    );
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.classic,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.none,
      ),
      same(base),
    );
    expect(
      resolveTrialStageGradient(
        theme: TrialStageTheme.classic,
        classicStudioGradient: base,
        atmosphere: WeatherAtmosphereMode.meteor,
      ),
      same(trialMidnightStageGradient),
    );
  });

  test('URL preview and AppSettings persist all 4 stage themes cleanly', () async {
    expect(
      trialStageThemePreview(Uri.parse('https://www.pillrill.com/scene/step-trial/?stageTheme=cinemaKlein')),
      TrialStageTheme.cinemaKlein,
    );
    expect(
      trialStageThemePreview(Uri.parse('https://www.pillrill.com/scene/step-trial/?bg=klein')),
      TrialStageTheme.pureKlein,
    );
    expect(
      trialStageThemePreview(Uri.parse('https://www.pillrill.com/scene/step-trial/?bg=classic')),
      TrialStageTheme.classic,
    );

    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    expect(settings.stageTheme, TrialStageTheme.nordic);
    await settings.update(stageTheme: TrialStageTheme.cinemaKlein);
    expect(settings.stageTheme, TrialStageTheme.cinemaKlein);
    expect(settings.command['stageTheme'], 'cinemaKlein');

    final reloaded = AppSettings();
    await reloaded.load();
    expect(reloaded.stageTheme, TrialStageTheme.cinemaKlein);

    settings.dispose();
    reloaded.dispose();
  });
}
