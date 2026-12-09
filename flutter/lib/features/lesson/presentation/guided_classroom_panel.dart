import 'lesson_navigation.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../application/guided_track_controller.dart';
import 'ipa_text.dart';
import 'lesson_layout.dart';
import 'learning_text.dart';
import 'live_speech_caption.dart';
import 'teaching_engine_panel.dart';
import 'trial_presentation.dart';

/// The reading and navigation lanes sit beside the classroom's live character.
class GuidedClassroomPanel extends StatefulWidget {
  const GuidedClassroomPanel({
    super.key,
    required this.controller,
    required this.layout,
    this.onBack,
    this.backLabel = '返回课堂',
    required this.startedFromLink,
    this.showCoursePicker = true,
    this.classroomActions,
  });
  final GuidedTrackController controller;
  final LessonLayout layout;
  final VoidCallback? onBack;
  final String backLabel;
  final bool startedFromLink;
  final bool showCoursePicker;
  final Widget? classroomActions;
  @override
  State<GuidedClassroomPanel> createState() => _GuidedClassroomPanelState();
}

class _GuidedClassroomPanelState extends State<GuidedClassroomPanel> {
  late bool started = !widget.startedFromLink;
  late bool _showInitialPicker = widget.startedFromLink;
  final _coursePicker = GlobalKey<PopupMenuButtonState<int>>();
  static const accent = Color(0xffbde5dd);
  Future<void> feedback() async {
    final c = widget.controller;
    if (!c.canPracticeTarget) return;
    final target = c.feedbackTarget;
    c.practiceTarget();
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AnimatedBuilder(
          animation: c,
          builder: (context, _) => AlertDialog(
            title: const Text('试读反馈'),
            content: SizedBox(
              width: 340,
              height: math.min(118.0, MediaQuery.sizeOf(context).height * .24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(target, style: Theme.of(context).textTheme.titleLarge),
                    if (c.liveTranscript.isNotEmpty)
                      LiveSpeechCaption(
                        text: c.liveTranscript,
                        active: c.automaticState == 'listening',
                        fontSize: 14,
                      ),
                    const SizedBox(height: 12),
                    Text(
                      c.feedbackText.isNotEmpty
                          ? c.feedbackText
                          : c.recording
                          ? '轮到你说，说完稍停一下。'
                          : '录音已结束。',
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: c.feedbackOpen && !c.recording
                    ? c.practiceTarget
                    : null,
                child: const Text('再试读一次'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('返回跟读'),
              ),
            ],
          ),
        ),
      );
    } finally {
      if (mounted) c.cancelPractice();
    }
  }

  void startOrRetry() {
    final c = widget.controller;
    setState(() => started = true);
    c.start(c.ended && widget.showCoursePicker ? 0 : c.lessonIndex);
  }

  String captionLine(String text) {
    final line = text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    return line.endsWith('。') || (line.endsWith('.') && !line.endsWith('..'))
        ? line.substring(0, line.length - 1)
        : line;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final layout = widget.layout;
    final lane = layout.reading;
    final type = LessonType(lane.size);
    final wordType = TrialType(lane.size);
    final controlSize = LessonLayout.controlSize(MediaQuery.sizeOf(context));
    final captionSize = MediaQuery.textScalerOf(context).scale(type.caption);
    final lineHeight = captionSize * LiveSpeechCaption.lineHeight;
    final firstLineTop = math.max(0.0, (controlSize - lineHeight) / 2);
    final footerHeight = math.max(controlSize, firstLineTop + 2 * lineHeight);
    final subtitleWidth = layout.stacked
        ? math.max(0.0, (lane.width - 2.2 * controlSize - 8) * .45)
        : layout.avatar.width;
    final subtitleLeft = layout.stacked
        ? lane.left
        : layout.subtitleCenter - subtitleWidth / 2;
    final transcriptLeft = layout.stacked
        ? subtitleLeft + subtitleWidth + 8
        : lane.left;
    final compact = MediaQuery.sizeOf(context).height < 440;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        if (c.running) started = true;
        if (_showInitialPicker && c.lessonTitles.isNotEmpty) {
          _showInitialPicker = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !started)
              _coursePicker.currentState?.showButtonMenu();
          });
        }

        if (!c.reviewing && c.courseReviewWords.isNotEmpty) {
          TeachingEnginePanel.configureVocabulary(context, lane.size, c);
        }
        final inTurn = c.practice && !c.ended && !c.showingCourseResult;
        final en = c.displayedEnglish;
        final zh = inTurn && c.promptMeaning.isNotEmpty
            ? c.promptMeaning
            : c.boardMeaning;
        final ipa = en == c.boardText ? c.boardIpa : '';
        final authoredAnswer = inTurn && !c.previewing
            ? c.authoredModelAnswer
            : '';
        final compactAnswer = compact && authoredAnswer.isNotEmpty;
        final wordClass = ipa.isEmpty ? null : c.teachingWordClass(en);
        final listening = c.automaticState == 'listening';
        final processing = c.automaticState == 'processing';
        final showTranscript =
            !c.reviewing && !c.previewing && c.liveTranscript.trim().isNotEmpty;
        final state =
            c.failure ?? (c.previewing || processing ? '' : c.feedbackText);
        final canRetry =
            c.waitingForReading &&
            c.canPracticeTarget &&
            c.automaticState != 'processing' &&
            !c.loading;
        final expression = LearningText(
          en,
          controller: c,
          focusPhrase: c.highlight,
          focusOccurrence: c.highlightOccurrence,
          trailing: TeachingEnginePanel.wordClassTag(wordClass, wordType),
          trailingWidth: TeachingEnginePanel.wordClassWidth(
            wordClass,
            wordType,
          ),
          animateFocus: true,
          waveWordMarks: true,
          redCorrections: true,
          animate: false,
          size: math.min(
            compactAnswer
                ? 23.0
                : compact
                ? 28.0
                : 44.0,
            type.main(en),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            if (widget.onBack != null)
              Positioned(
                left: layout.margin,
                top: MediaQuery.paddingOf(context).top + 2,
                child: TextButton.icon(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  label: Text(widget.backLabel),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                ),
              ),
            Positioned(
              right: layout.margin,
              top:
                  MediaQuery.paddingOf(context).top +
                  (widget.classroomActions == null ? 2 : 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: widget.classroomActions == null
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  PopupMenuButton<String>(
                    tooltip: '更多选项',
                    icon: const Icon(Icons.more_horiz, color: Colors.white70),
                    onSelected: (_) => feedback(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'feedback',
                        enabled:
                            c.canPracticeTarget &&
                            !c.waitingForReading &&
                            !c.previewing &&
                            started &&
                            !c.ended,
                        child: const Text('试读发音反馈'),
                      ),
                    ],
                  ),
                  if (widget.showCoursePicker)
                    PopupMenuButton<int>(
                      key: _coursePicker,
                      tooltip: '选择课程',
                      onSelected: (i) {
                        setState(() => started = true);
                        c.start(i);
                      },
                      itemBuilder: (_) => [
                        for (var i = 0; i < c.lessonTitles.length; i++)
                          PopupMenuItem(
                            value: i,
                            onTap: c.unlockAudioForSelection,
                            child: Text(
                              '第 ${c.courseNumber(i)} 课 · ${c.lessonTitles[i]}',
                            ),
                          ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_stories_outlined,
                              color: accent,
                              size: 19,
                            ),
                            SizedBox(width: 6),
                            Text('选择课程', style: TextStyle(color: accent)),
                            Icon(Icons.arrow_drop_down, color: accent),
                          ],
                        ),
                      ),
                    ),
                  if (widget.classroomActions case final actions?) actions,
                ],
              ),
            ),
            Positioned.fromRect(
              rect: lane,
              child: c.reviewing
                  ? _TextEntrance(
                      key: const ValueKey("guided-review"),
                      duration: const Duration(milliseconds: 210),
                      distance: 3,
                      child: TeachingEnginePanel(controller: c),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TextEntrance(
                          key: ValueKey(c.lessonTitle),
                          child: Text(
                            '第 ${c.courseNumber(c.lessonIndex)} 课 · ${c.lessonTitle}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: type.caption,
                              color: Colors.white70,
                              height: 1.25,
                            ),
                          ),
                        ),
                        SizedBox(height: compact ? 5 : 10),
                        if (c.sectionCount > 0)
                          LinearProgressIndicator(
                            minHeight: 2,
                            value: c.courseProgress,
                            color: accent,
                            backgroundColor: Colors.white24,
                          ),
                        SizedBox(height: compact ? 6 : 14),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _TextEntrance(
                              key: ValueKey((en, zh, ipa)),
                              duration: const Duration(milliseconds: 155),
                              startingOpacity: .72,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (canRetry)
                                    Semantics(
                                      button: true,
                                      hint: '重听示范后再读',
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: c.retryReading,
                                        child: expression,
                                      ),
                                    )
                                  else
                                    expression,
                                  if (ipa.isNotEmpty) ...[
                                    SizedBox(height: compact ? 3 : 5),
                                    IpaText(
                                      ipa,
                                      controller: c,
                                      compact: true,
                                      singleLine: true,
                                      minimumTargetHeight: compact ? 36 : 44,
                                      style: TextStyle(
                                        fontFamily: 'NotoSansIPA',
                                        fontSize: type.ipa,
                                        color: accent,
                                      ),
                                    ),
                                  ],
                                  if (zh.isNotEmpty)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top: compactAnswer
                                            ? 3
                                            : compact
                                            ? 5
                                            : 8,
                                      ),
                                      child: LearningText(
                                        zh,
                                        controller: c,
                                        size: type.body,
                                        animate: false,
                                        showWordFeedback: false,
                                        textStyle: const TextStyle(
                                          fontWeight: FontWeight.w400,
                                          height: 1.3,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                  if (authoredAnswer.isNotEmpty)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top: compactAnswer ? 5 : 12,
                                      ),
                                      child: _ModelAnswerText(
                                        answer: authoredAnswer,
                                        fontSize: type.body,
                                        visible: c.modelAnswer.isNotEmpty,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (state.isNotEmpty)
                          Text(
                            state,
                            style: TextStyle(
                              fontSize: type.caption,
                              color: c.automaticState == 'success'
                                  ? accent
                                  : inTurn
                                  ? const Color(0xffffd19b)
                                  : Colors.white70,
                            ),
                          ),
                      ],
                    ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: layout.navigationBottom,
              height: footerHeight,
              child: Stack(
                children: [
                  if (c.caption.isNotEmpty &&
                      (!inTurn || c.speakingClip) &&
                      !c.reviewing)
                    Positioned(
                      left: subtitleLeft,
                      width: subtitleWidth,
                      top: firstLineTop,
                      child: _TextEntrance(
                        key: ValueKey(c.caption),
                        distance: 2,
                        duration: const Duration(milliseconds: 155),
                        startingOpacity: .48,
                        child: LearningText(
                          captionLine(c.caption),
                          controller: c,
                          size: type.caption,
                          animate: false,
                          singleLineCaption: true,
                          captionMaxLines: 1,
                          showWordFeedback: false,
                          textStyle: LiveSpeechCaption.typography(type.caption)
                              .copyWith(color: Colors.white70),
                        ),
                      ),
                    ),
                  Positioned(
                    left: transcriptLeft,
                    right: layout.margin,
                    top: 0,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: showTranscript
                              ? Padding(
                                  padding: EdgeInsets.only(
                                    top: firstLineTop,
                                    right: 8,
                                  ),
                                  child: LiveSpeechCaption(
                                    text: c.liveTranscript,
                                    active: listening,
                                    incremental: true,
                                    fontSize: type.caption,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        LessonNavigation(
                          controller: c,
                          onNavigate: (direction) {
                            if (direction > 0 &&
                                (!started || c.failure != null)) {
                              startOrRetry();
                            } else {
                              c.navigateCourse(direction);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Reuses the accepted persistent green breathing answer in the isolated trial.
class GuidedModelAnswerText extends StatelessWidget {
  const GuidedModelAnswerText({
    super.key,
    required this.answer,
    required this.fontSize,
    required this.visible,
    this.neonGlow = false,
  });
  final String answer;
  final double fontSize;
  final bool visible;
  final bool neonGlow;

  @override
  Widget build(BuildContext context) => _ModelAnswerText(
    answer: answer,
    fontSize: fontSize,
    visible: visible,
    neonGlow: neonGlow,
  );
}

class _ModelAnswerText extends StatefulWidget {
  const _ModelAnswerText({
    required this.answer,
    required this.fontSize,
    required this.visible,
    this.neonGlow = false,
  });

  final String answer;
  final double fontSize;
  final bool visible;
  final bool neonGlow;

  @override
  State<_ModelAnswerText> createState() => _ModelAnswerTextState();
}

class _ModelAnswerTextState extends State<_ModelAnswerText>
    with SingleTickerProviderStateMixin {
  static const _green = Color(0xffa8efb1);
  static const _peakGreen = Color(0xffc5fbd0);
  static const _mint = Color(0xffa0ebc1);
  static const _peakMint = Color(0xffc2fbd9);
  static const _glow = Color(0xff71f8b2);
  late final _brightness = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAnimation();
  }

  @override
  void didUpdateWidget(_ModelAnswerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _updateAnimation();
  }

  void _updateAnimation() {
    if (!widget.visible || MediaQuery.disableAnimationsOf(context)) {
      _brightness.stop();
      _brightness.reset();
    } else if (!_brightness.isAnimating) {
      _brightness.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _brightness.dispose();
    super.dispose();
  }

  Text _text(double strength) => Text(
    widget.answer,
    key: widget.visible ? const ValueKey('guided-model-answer') : null,
    style: TextStyle(
      fontFamily: 'NotoSansIPA',
      fontFamilyFallback: const ['NotoSansSC'],
      fontSize: widget.fontSize,
      height: 1.3,
      color: widget.neonGlow
          ? Color.lerp(_mint, _peakMint, strength)
          : Color.lerp(_green, _peakGreen, strength),
      shadows: widget.neonGlow && widget.visible
          ? [
              Shadow(
                color: _glow.withValues(alpha: .24 + .17 * strength),
                blurRadius: 2.4 + 1.4 * strength,
              ),
              Shadow(
                color: _glow.withValues(alpha: .12 + .1 * strength),
                blurRadius: 5 + 2.5 * strength,
              ),
              Shadow(
                color: _glow.withValues(alpha: .05 + .05 * strength),
                blurRadius: 8 + 4 * strength,
              ),
            ]
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) {
      return ExcludeSemantics(child: Opacity(opacity: 0, child: _text(0)));
    }
    return Semantics(
      identifier: 'guided-model-answer',
      liveRegion: true,
      label: widget.answer,
      excludeSemantics: true,
      child: MediaQuery.disableAnimationsOf(context)
          ? _text(widget.neonGlow ? .3 : 0)
          : _TextEntrance(
              key: ValueKey(widget.answer),
              distance: 0,
              startingOpacity: 0,
              duration: const Duration(milliseconds: 280),
              child: AnimatedBuilder(
                animation: _brightness,
                builder: (context, _) =>
                    _text(Curves.easeInOutSine.transform(_brightness.value)),
              ),
            ),
    );
  }
}

class _TextEntrance extends StatelessWidget {
  const _TextEntrance({
    super.key,
    required this.child,
    this.distance = 5,
    this.duration = const Duration(milliseconds: 210),
    this.startingOpacity = .32,
  });
  final Widget child;
  final double distance, startingOpacity;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      curve: Curves.easeOutCubic,
      duration: duration,
      child: child,
      builder: (_, value, child) => Opacity(
        opacity: startingOpacity + (1 - startingOpacity) * value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * distance),
          child: child,
        ),
      ),
    );
  }
}
