import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/trial_vad_startup.dart';

void main() {
  test(
    'any startup failure is retired before the next backoff and launch',
    () async {
      final timeline = <Object>[];
      var attempts = 0;
      await startTrialVadWorker(
        launch: () async {
          timeline.add('launch');
          switch (++attempts) {
            case 1:
              throw StateError(''); // Blank Safari worker.onerror.
            case 2:
              throw StateError('WASM allocation failure');
            case 3:
              throw StateError('Network timed out');
          }
        },
        retire: () async => timeline.add('retire'),
        isCurrent: () => true,
        cancelledMessage: 'cancelled',
        delay: (time) async => timeline.add(time.inMilliseconds),
      );
      expect(timeline, [
        'launch',
        'retire',
        500,
        'launch',
        'retire',
        1200,
        'launch',
        'retire',
        2000,
        'launch',
      ]);
    },
  );

  test(
    'exhausted attempts retire and a later UI retry can start a clean worker',
    () async {
      var attempts = 0, retires = 0;
      Future<void> start({required bool fail}) => startTrialVadWorker(
        launch: () async {
          attempts++;
          if (fail) throw StateError('offline');
        },
        retire: () async {
          retires++;
        },
        isCurrent: () => true,
        cancelledMessage: 'cancelled',
        delay: (_) async {},
      );
      await expectLater(start(fail: true), throwsStateError);
      expect((attempts, retires), (4, 4));
      await start(fail: false);
      expect((attempts, retires), (5, 4));
    },
  );

  test('a page epoch change in backoff never creates another worker', () async {
    var current = true, attempts = 0, retires = 0;
    await expectLater(
      startTrialVadWorker(
        launch: () async {
          attempts++;
          throw StateError('transient');
        },
        retire: () async {
          retires++;
        },
        isCurrent: () => current,
        cancelledMessage: 'cancelled',
        delay: (_) async {
          current = false;
        },
      ),
      throwsStateError,
    );
    expect((attempts, retires), (1, 1));
  });
}
