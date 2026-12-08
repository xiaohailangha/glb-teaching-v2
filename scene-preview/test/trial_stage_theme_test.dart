import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/trial_studio_light.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';
import 'package:snow_speaks/features/settings/application/app_settings.dart';

void main() {
  test('All 4 themes are seamless vertical gradients with zero left/right split and distinct colors', () {
    final base = trialStudioGradient(14);
    final resolved = <Gradient>[];
    for (final theme in TrialStageTheme.values) {
      for (final mode in WeatherAtmosphereMode.values) {
        final g = resolveTrialStageGradient(
          theme: theme,
          classicStudioGradient: base,
          atmosphere: mode,
        );
        expect(g, isA<LinearGradient>());
        final lg = g as LinearGradient;
        expect(lg.begin, Alignment.topCenter);
        expect(lg.end, Alignment.bottomCenter);
      }
      resolved.add(
        resolveTrialStageGradient(
          theme: theme,
          classicStudioGradient: base,
          atmosphere: WeatherAtmosphereMode.puppy,
        ),
      );
    }
    // Switching between all 4 themes must produce 4 distinct gradients even when
    // an easter egg (e.g. puppy/fish/meteor) is active!
    expect(resolved.toSet().length, 4);
  });

  test('URL preview and AppSettings persist all 4 themes cleanly', () async {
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
    await settings.update(stageTheme: TrialStageTheme.pureKlein);
    expect(settings.stageTheme, TrialStageTheme.pureKlein);
    expect(settings.command['stageTheme'], 'pureKlein');

    final reloaded = AppSettings();
    await reloaded.load();
    expect(reloaded.stageTheme, TrialStageTheme.pureKlein);

    settings.dispose();
    reloaded.dispose();
  });
}
