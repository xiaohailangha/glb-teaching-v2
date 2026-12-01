import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';

void main() {
  test(
    'cancelled startup and late native completion have exactly one terminal',
    () async {
      final run = StepAudioRun('word', 7);
      run.finish(StepPlaybackOutcome.cancelled);
      run.markStarted();
      run.finish(StepPlaybackOutcome.completed);
      expect(await run.started, isFalse);
      final result = await run.done;
      expect(
        (result.clipId, result.generation, result.outcome),
        ('word', 7, StepPlaybackOutcome.cancelled),
      );
    },
  );

  test('background duration never consumes foreground ending watchdog', () {
    final budget = StepPlaybackWatchdog(durationSeconds: 1);
    expect(
      budget.sample(
        elapsedMs: 0,
        positionSeconds: 0,
        foreground: true,
        running: true,
      ),
      isNull,
    );
    expect(
      budget.sample(
        elapsedMs: 500,
        positionSeconds: .5,
        foreground: true,
        running: true,
      ),
      isNull,
    );
    expect(
      budget.sample(
        elapsedMs: 600,
        positionSeconds: .6,
        foreground: false,
        running: false,
      ),
      isNull,
    );
    expect(
      budget.sample(
        elapsedMs: 300000,
        positionSeconds: .6,
        foreground: false,
        running: false,
      ),
      isNull,
    );
    expect(
      budget.sample(
        elapsedMs: 300100,
        positionSeconds: .6,
        foreground: true,
        running: true,
      ),
      isNull,
    );
    expect(
      budget.sample(
        elapsedMs: 300500,
        positionSeconds: 1,
        foreground: true,
        running: true,
      ),
      isNull,
    );
  });

  test('frozen foreground audio becomes an explicit interruption, not an endless play', () {
    final budget = StepPlaybackWatchdog(durationSeconds: 5);
    budget.sample(
      elapsedMs: 0,
      positionSeconds: 0,
      foreground: true,
      running: true,
    );
    expect(
      budget.sample(
        elapsedMs: 600,
        positionSeconds: 0,
        foreground: true,
        running: false,
      ),
      isNull,
    );
    expect(
      budget.sample(
        elapsedMs: 1200,
        positionSeconds: 0,
        foreground: true,
        running: false,
      ),
      'stalled',
    );
    budget.recovered();
    expect(
      budget.sample(
        elapsedMs: 1400,
        positionSeconds: .2,
        foreground: true,
        running: true,
      ),
      isNull,
    );
  });

  test(
    'a running clock with missing ended still has a media-sized deadline',
    () {
      final budget = StepPlaybackWatchdog(durationSeconds: .5);
      budget.sample(
        elapsedMs: 0,
        positionSeconds: 0,
        foreground: true,
        running: true,
      );
      expect(
        budget.sample(
          elapsedMs: 900,
          positionSeconds: .9,
          foreground: true,
          running: true,
        ),
        isNull,
      );
      expect(
        budget.sample(
          elapsedMs: 1800,
          positionSeconds: 1.8,
          foreground: true,
          running: true,
        ),
        isNull,
      );
      expect(
        budget.sample(
          elapsedMs: 2700,
          positionSeconds: 2.7,
          foreground: true,
          running: true,
        ),
        'ended-missing',
      );
    },
  );
}
