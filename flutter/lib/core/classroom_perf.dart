import 'dart:developer' as developer;

/// Opt-in release-build diagnostics. Normal builds execute the action directly.
T classroomMeasure<T>(String name, T Function() action) {
  if (!const bool.fromEnvironment('CLASSROOM_PERF')) return action();
  return developer.Timeline.timeSync('Classroom/$name', action);
}
