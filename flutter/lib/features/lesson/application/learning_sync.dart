import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../auth/auth_api.dart';
import 'lesson_controller.dart';
import 'app_session_clock.dart';

const learningEpoch = 'formal723-reset-20261125';

/// Account-bound, local-first queue. Guest and unauthenticated views are excluded.
class LearningSync with WidgetsBindingObserver {
  LearningSync(
    this.controller, {
    AuthApi? api,
    this.trackActivity = true,
    String? accountIdOverride,
  }) : api = api ?? AuthApi(),
       _accountOverride = accountIdOverride;

  factory LearningSync.forAccount(
    String accountId, {
    required AuthApi api,
    LessonController? controller,
    bool trackActivity = true,
  }) => LearningSync(
    controller ?? LessonController(),
    api: api,
    trackActivity: trackActivity,
    accountIdOverride: accountId,
  );

  final LessonController controller;
  final AuthApi api;
  final bool trackActivity;
  final String? _accountOverride;
  final String session =
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
  final stopwatch = Stopwatch()..start();
  final intervals = <Map<String, dynamic>>[];
  final events = <Map<String, dynamic>>[];
  String curriculumCourse = '';
  bool activeClassroom = false;
  Timer? timer;
  bool visible = true, sending = false, disposed = false, initialized = false;
  int lastTick = 0,
      lastWall = DateTime.now().millisecondsSinceEpoch,
      lastInteraction = 0,
      sequence = 0;

  late final String account = (_accountOverride ?? controller.accountId).trim();
  String get key => 'account:$account:$learningEpoch:learning-upload';
  bool get enabled => trackActivity && account.isNotEmpty;

  String get _currentAccount =>
      (_accountOverride ?? controller.accountId).trim();

  Future<void> start() async {
    if (!enabled) return;
    WidgetsBinding.instance.addObserver(this);
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString(key) ?? '{}') as Map;
      intervals.addAll(
        (raw['intervals'] as List? ?? []).map(
          (r) => Map<String, dynamic>.from(r as Map),
        ),
      );
      events.addAll(
        (raw['events'] as List? ?? []).map(
          (r) => Map<String, dynamic>.from(r as Map),
        ),
      );
    } catch (_) {}
    if (disposed) return;
    lastTick = stopwatch.elapsedMilliseconds;
    lastWall =
        (AppSessionClock.account == account
            ? AppSessionClock.startedAt?.millisecondsSinceEpoch
            : null) ??
        DateTime.now().millisecondsSinceEpoch;
    initialized = true;
    tick();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      tick();
      unawaited(flush());
    });
    unawaited(flush());
  }

  void updateClassroomState({
    required bool active,
    required String courseId,
  }) {
    if (!enabled || disposed) return;
    if (activeClassroom != active || curriculumCourse != courseId) {
      tick();
      activeClassroom = active;
      curriculumCourse = courseId;
    }
  }

  void interact() {
    lastInteraction = stopwatch.elapsedMilliseconds;
  }

  void guidedEvent(String course, String type) => _queueEvent(
    course,
    'guided',
    type,
    const {'guided': true, 'independentMastery': false},
  );

  void courseStarted(String course, String stepId, String lessonVersion) =>
      _queueEvent(course, stepId, 'start', {
        if (lessonVersion.isNotEmpty) 'lessonVersion': lessonVersion,
      });

  void stepEntered(String course, String stepId, String lessonVersion) =>
      _queueEvent(course, stepId, 'stage', {
        if (lessonVersion.isNotEmpty) 'lessonVersion': lessonVersion,
      });

  void stepSkipped(
    String course,
    String stepId,
    String lessonVersion,
    String mode,
  ) => _queueEvent(course, stepId, 'skip', {
    'mode': mode,
    if (lessonVersion.isNotEmpty) 'lessonVersion': lessonVersion,
  });

  void courseFinished(String course, String stepId, String lessonVersion) {
    _queueEvent(course, stepId, 'finish', {
      if (lessonVersion.isNotEmpty) 'lessonVersion': lessonVersion,
    });
    tick();
    unawaited(flush());
  }

  void _queueEvent(
    String course,
    String stage,
    String type,
    Map<String, dynamic> detail,
  ) {
    if (!enabled || disposed || course.isEmpty) return;
    if (['start', 'stage', 'help', 'skip', 'finish'].contains(type)) interact();
    events.add({
      'id': '$session-e${sequence++}',
      'at': DateTime.now().millisecondsSinceEpoch,
      'course': course,
      'stage': stage,
      'type': type,
      'detail': detail,
    });
    unawaited(persist());
  }

  void tick() {
    final now = DateTime.now().millisecondsSinceEpoch,
        elapsed = stopwatch.elapsedMilliseconds,
        delta = elapsed - lastTick;
    if (initialized && !disposed && visible && delta >= 0 && now > lastWall) {
      var start = lastWall;
      while (start < now) {
        final end = min(start + 20000, now);
        intervals.add({
          'id': '$session-i${sequence++}',
          'session': session,
          'start': start,
          'end': end,
          'active': activeClassroom,
          'course': activeClassroom ? curriculumCourse : '',
        });
        start = end;
      }
    }
    lastTick = elapsed;
    lastWall = now;
    unawaited(persist());
  }

  Future<void> persist() async {
    if (!initialized) return;
    final prefs = await SharedPreferences.getInstance();
    if (intervals.length > 30000) {
      intervals.removeRange(0, intervals.length - 30000);
    }
    if (events.length > 10000) events.removeRange(0, events.length - 10000);
    await prefs.setString(
      key,
      jsonEncode({'intervals': intervals, 'events': events}),
    );
  }

  Future<void> flush() async {
    if (sending || !enabled || !initialized || _currentAccount != account) {
      return;
    }
    tick();
    if (intervals.isEmpty && events.isEmpty) return;
    sending = true;
    try {
      while ((intervals.isNotEmpty || events.isNotEmpty) &&
          !disposed &&
          _currentAccount == account) {
        final batch = intervals.take(500).toList(),
            actions = events.take(100).toList();
        await api.request(
          'learning/batch',
          method: 'POST',
          data: {
            'epoch': learningEpoch,
            'intervals': batch,
            'events': actions,
          },
        );
        final ids = batch.map((r) => r['id']).toSet(),
            eids = actions.map((r) => r['id']).toSet();
        intervals.removeWhere((r) => ids.contains(r['id']));
        events.removeWhere((r) => eids.contains(r['id']));
        await persist();
      }
    } catch (_) {
      /* Retain local queue for next retry while authenticated. */
    } finally {
      sending = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    tick();
    visible = state == AppLifecycleState.resumed;
    lastTick = stopwatch.elapsedMilliseconds;
    lastWall = DateTime.now().millisecondsSinceEpoch;
    unawaited(flush());
  }

  void dispose() {
    if (!enabled) return;
    tick();
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    disposed = true;
    unawaited(flush());
  }
}
