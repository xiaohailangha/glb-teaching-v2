import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/avatar/avatar_view.dart';
import '../../../core/avatar/scene/course_resources.dart';
import '../../auth/auth_api.dart';
import '../../settings/application/app_settings.dart';
import '../../settings/presentation/settings_panel.dart';
import '../application/guided_track_controller.dart';
import '../application/learning_sync.dart';
import '../application/leo_classroom_address.dart';
import '../application/lesson_controller.dart';
import '../domain/course_catalog.dart';
import 'course_library_page.dart';
import 'guided_classroom_panel.dart';
import 'landscape_classroom.dart';
import 'lesson_layout.dart';

class LessonPage extends StatefulWidget {
  const LessonPage({
    super.key,
    this.account,
    this.auth,
    this.onLeave,
    this.sharedController,
  });

  final LessonController? sharedController;
  final LearnerAccount? account;
  final AuthApi? auth;
  final Future<void> Function()? onLeave;

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> with WidgetsBindingObserver {
  static const _sevenPreview = bool.fromEnvironment(
    'SNOW_GUIDED_SEVEN_PREVIEW',
  );
  static const _formalPreview = bool.fromEnvironment('SNOW_GUIDED_FORMAL_TEST');
  static const _isolatedPreview = _sevenPreview || _formalPreview;
  final _settings = AppSettings();
  final _leoAddress = LeoClassroomAddress();
  late final _avatar =
      widget.sharedController ??
      LessonController(
        accountId: widget.account?.id ?? '',
        accountNickname: widget.account?.nickname,
        saveAccountNickname: widget.account == null
            ? null
            : widget.auth?.rename,
      );
  late final _sync = LearningSync(
    _avatar,
    api: widget.auth,
    trackActivity: !_isolatedPreview,
  );
  late final _directory = FormalDirectory(CourseResources.instance.catalog);
  GuidedTrackController? _guided;
  LocalHistoryEntry? _history;
  String? _selectedCourse;
  bool _openedFromLink = false;
  bool _showingOverlay = false;
  String? _renderSettings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_applySettings);
    unawaited(_settings.load());
    unawaited(_sync.start());
    if (_isolatedPreview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCourse(autoplay: false);
      });
    }
  }

  String get _previewPlan {
    if (_sevenPreview) return 'assets/guided/seven-courses-20261124-v6.json';
    final key = Uri.base.queryParameters['course'] ?? '';
    final id = RegExp(r'^U[0-9]{2}-[A-Z0-9]{2,5}$').hasMatch(key)
        ? key
        : 'U05-01';
    return 'assets/guided/formal-test/$id.json';
  }

  void _openCourse({CourseInfo? course, bool autoplay = true}) {
    if (_isolatedPreview && _guided != null) return;
    _sync.tick();
    final previous = _guided;
    previous?.dispose();
    if (previous != null) unawaited(_sync.flush());
    _sync.curriculumCourse = course?.id ?? '';
    _selectedCourse = course?.id;
    _openedFromLink = !autoplay;
    final next = GuidedTrackController(
      avatar: _avatar,
      leoAddress: _leoAddress,
      feedbackApi: _sync.api,
      planAsset: course?.asset ?? _previewPlan,
      saveReviewToAccount: !_isolatedPreview,
      reviewShortWords: _isolatedPreview || (course?.numberValue ?? 0) > 3,
      showSourceCourseNumbers: _formalPreview || course != null,
      fixedCourseNumber: course?.numberValue,
      onStudyEvent: course == null
          ? null
          : (type) => _sync.guidedEvent(course.id, type),
    );
    setState(() => _guided = next);
    if (_isolatedPreview) {
      final entry = LocalHistoryEntry(onRemove: _closePreview);
      _history = entry;
      ModalRoute.of(context)?.addLocalHistoryEntry(entry);
    }
    if (autoplay) {
      unawaited(next.start(course?.planIndex ?? 0));
    } else {
      unawaited(next.prepare(course?.planIndex ?? 0));
    }
  }

  void _closePreview() {
    _history = null;
    final old = _guided;
    if (old == null) return;
    _guided = null;
    old.dispose();
    _sync.tick();
    _sync.curriculumCourse = '';
    unawaited(_sync.flush());
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _withClassroomOverlay(Future<void> Function() show) async {
    if (_showingOverlay || !mounted) return;
    final previous = _guided;
    _showingOverlay = true;
    previous?.pauseForInterruption();
    try {
      await show();
    } finally {
      _showingOverlay = false;
      if (identical(previous, _guided)) _resumeInLandscape();
    }
  }

  Future<void> _courses() async {
    if (CourseResources.instance.catalog.isEmpty) return;
    await _withClassroomOverlay(
      () => showCourseLibrary(
        context,
        directory: _directory,
        initialCourseId: _selectedCourse,
        onSelected: (course) => _openCourse(course: course),
      ),
    );
  }

  void _applySettings() {
    final signature = '${_settings.preset}/${_settings.adaptive}';
    if (signature == _renderSettings) return;
    _renderSettings = signature;
    _avatar.setRenderSettings(_settings.command);
  }

  void _resumeInLandscape() {
    if (mounted &&
        !_showingOverlay &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        MediaQuery.sizeOf(context).aspectRatio >= 1) {
      _guided?.resumeAfterInterruption();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resumeInLandscape();
    } else {
      _guided?.pauseForInterruption();
    }
  }

  Future<void> _showSettings() => _withClassroomOverlay(() async {
    await showLearningSettings(
      context,
      settings: _settings,
      lesson: _avatar,
      account: widget.account,
      onLeave: widget.onLeave,
      loadSummary: () async {
        _sync.tick();
        await _sync.flush();
        return _sync.api.request('learning/summary');
      },
    );
  });

  void _backFromPreview() {
    if (_formalPreview) {
      unawaited(launchUrl(Uri.base.resolve('../'), webOnlyWindowName: '_self'));
    } else {
      _history?.remove();
    }
  }

  Widget _classroomActions() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '课程',
        onPressed: _isolatedPreview ? () => _openCourse() : _courses,
        icon: const Icon(Icons.auto_stories_outlined, color: Colors.white70),
      ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: '设置',
        onPressed: _showSettings,
        icon: const Icon(Icons.settings_outlined, color: Colors.white70),
      ),
    ],
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final outgoing = _guided;
    _guided = null;
    _history?.remove();
    outgoing?.dispose();
    _settings.removeListener(_applySettings);
    _settings.dispose();
    _sync.dispose();
    if (widget.sharedController == null) _avatar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _guided;
    final body = Listener(
      onPointerDown: (_) => _sync.interact(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: LayoutBuilder(
          builder: (context, box) {
            final safe = MediaQuery.paddingOf(context);
            final layout = LessonLayout(box.biggest, safe: safe);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (widget.sharedController == null)
                  AvatarView(controller: _avatar),
                if (current != null)
                  GuidedClassroomPanel(
                    key: ObjectKey(current),
                    controller: current,
                    layout: layout,
                    onBack: _isolatedPreview ? _backFromPreview : null,
                    backLabel: '返回选课',
                    startedFromLink: _openedFromLink,
                    showCoursePicker: _isolatedPreview,
                    classroomActions: _isolatedPreview
                        ? null
                        : _classroomActions(),
                  )
                else ...[
                  Positioned.fromRect(
                    rect: layout.reading,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'hello',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: LessonType(layout.reading.size)
                              .welcomeTitle,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: safe.top + 12,
                    right: layout.margin,
                    child: _classroomActions(),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
    if (current == null) return body;
    return LandscapeClassroom(
      onPortrait: current.pauseForInterruption,
      onLandscape: _resumeInLandscape,
      child: body,
    );
  }
}
