import 'dart:async';

const trialVadStartupBackoffs = [
  Duration(milliseconds: 500),
  Duration(milliseconds: 1200),
  Duration(milliseconds: 2000),
];

/// Dispose each failed worker before reusing the page's VAD lease.
Future<void> startTrialVadWorker({
  required Future<void> Function() launch,
  required Future<void> Function() retire,
  required bool Function() isCurrent,
  required String cancelledMessage,
  Future<void> Function(Duration)? delay,
}) async {
  final wait = delay ?? Future<void>.delayed;
  for (var attempt = 0; ; attempt++) {
    if (!isCurrent()) throw StateError(cancelledMessage);
    try {
      await launch();
      if (!isCurrent()) throw StateError(cancelledMessage);
      return;
    } catch (_) {
      if (!isCurrent()) rethrow;
      await retire();
      if (!isCurrent() || attempt == trialVadStartupBackoffs.length) rethrow;
      await wait(trialVadStartupBackoffs[attempt]);
    }
  }
}
