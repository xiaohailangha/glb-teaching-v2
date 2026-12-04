import 'dart:math' as math;

import '../../../core/classroom_perf.dart';

import 'package:flutter/material.dart';

import '../application/lesson_controller.dart';
import '../application/lesson_session.dart';
import '../application/guided_track_controller.dart';
import '../domain/ipa_units.dart';
import 'ipa_text.dart';
import 'learning_text.dart';
import 'teaching_objects.dart';
import 'trial_presentation.dart';

const _mint = Color(0xFFBDE5DD), _amber = Color(0xFFFFD4A3);
const _teachingLabels = {
  '名词',
  '形容词',
  '动词',
  '副词',
  '介词',
  '连词',
  '代词',
  '冠词',
  '数词',
  '助动词',
  '情态动词',
  '感叹词',
  '限定词',
  '不定式标记',
  '缩约形式',
  '所有格',
};

class TeachingEnginePanel extends StatelessWidget {
  const TeachingEnginePanel({
    super.key,
    required this.controller,
    this.summaryReview,
  });
  final LessonController controller;
  final Widget? summaryReview;
  Widget copy(
    String text,
    TrialType t, {
    Color color = Colors.white70,
    double? size,
  }) => Text(
    text,
    style: TextStyle(
      fontFamily: 'NotoSansSC',
      fontSize: size ?? t.body,
      color: color,
      height: 1.35,
    ),
  );
  static bool isWordClass(String? label) =>
      label != null && label.split('·').every(_teachingLabels.contains);

  static double wordClassWidth(String? label, TrialType t) =>
      isWordClass(label) ? label!.length * t.tag + 3 * t.gap : 0;

  static Widget? wordClassTag(String? label, TrialType t) => isWordClass(label)
      ? Padding(
          padding: EdgeInsets.only(left: t.gap),
          child: tag(label!, t),
        )
      : null;

  Widget english(String text, TrialType t, {double? size, String? label}) {
    final wordClass = isWordClass(label)
        ? label
        : controller.teachingWordClass(text);
    return LearningText(
      text,
      controller: controller,
      size: size ?? t.sentence,
      animate: false,
      trailingWidth: wordClassWidth(wordClass, t),
      trailing: wordClassTag(wordClass, t),
    );
  }

  Widget ipa(String word, TrialType t, {String? highlight, double? size}) =>
      IpaText(
        controller.reviewIpa(word),
        controller: controller,
        compact: true,
        minimumTargetHeight: t.ipaTargetHeight,
        singleLine: true,
        highlight: highlight,
        style: TextStyle(
          fontFamily: 'NotoSansIPA',
          fontSize: size ?? t.ipa,
          color: Colors.white70,
        ),
      );
  Widget pronunciations(Map block, TrialType t) {
    final words = List<String>.from(block['words']);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final word in words)
          Flexible(
            child: Padding(
              padding: EdgeInsets.only(
                right: word == words.last ? 0 : t.gap * 2,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (block['showWords'] == true) ...[
                    english(word, t, size: t.focusWord),
                    SizedBox(height: t.ipaGap),
                  ],
                  ipa(word, t),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static Widget tag(
    String text,
    TrialType t, {
    bool accent = false,
    double? size,
  }) => Container(
    padding: EdgeInsets.symmetric(horizontal: t.gap, vertical: 2),
    decoration: BoxDecoration(
      color: (accent ? _mint : Colors.white).withValues(alpha: .08),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'NotoSansSC',
        color: accent ? _mint : Colors.white60,
        fontSize: size ?? t.tag,
        height: 1.35,
      ),
    ),
  );

  Widget meaning(String text, TrialType t) => Align(
    alignment: Alignment.centerLeft,
    child: tag(text, t, accent: true, size: t.body),
  );

  Widget pair(Map block, TrialType t) {
    final label = block['wordClass'] as String? ?? block['tag'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        english(block['text'], t, size: t.context, label: label),
        SizedBox(height: t.gap),
        meaning(block['meaning'], t),
      ],
    );
  }

  Widget focusGroup(Map pronunciation, List<Map> notes, TrialType t) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      pronunciations({
        ...pronunciation,
        'showWords': pronunciation['showWords'] != false,
      }, t),
      if (notes.isNotEmpty) ...[
        SizedBox(height: t.gap),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < notes.length; i++) ...[
              if (i > 0) SizedBox(height: t.gap),
              copy(notes[i]['text'], t),
            ],
          ],
        ),
      ],
    ],
  );

  Widget overview(Map info, TrialType t) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      copy(info['text'], t, color: Colors.white, size: t.sentence),
      SizedBox(height: t.gap),
      copy(info['lead'], t),
      SizedBox(height: t.sectionGap),
      for (final item in info['overview'])
        Padding(
          padding: EdgeInsets.only(bottom: t.gap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 108 * t.scale.clamp(1, 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: tag(item['label'], t, accent: true),
                ),
              ),
              Expanded(child: copy(item['text'], t, color: Colors.white70)),
            ],
          ),
        ),
    ],
  );

  List<Widget> blocks(List<dynamic> board, TrialType t) =>
      classroomMeasure('board-build', () => _blocks(board, t));
  List<Widget> _blocks(List<dynamic> board, TrialType t) {
    if (board.isEmpty) return [];
    final items = board.cast<Map>();
    final layout = items.first['layout'] ?? 'stack';
    if (layout == 'overview') return [overview(items.first, t)];
    final out = <Widget>[];
    void add(Widget widget, {bool section = false, double? spacing}) {
      if (out.isNotEmpty) {
        out.add(SizedBox(height: spacing ?? (section ? t.sectionGap : t.gap)));
      }
      out.add(widget);
    }

    // Relationship summaries have three parallel expressions: keep each
    // expression and explanation on one row, using the shared group gap.
    if (layout == 'relationships') {
      for (final item in items) {
        add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: english(item['text'], t, size: t.context),
              ),
              SizedBox(width: t.sectionGap),
              Expanded(flex: 2, child: meaning(item['meaning'], t)),
            ],
          ),
          section: true,
        );
      }
      return out;
    }

    // Keep each expression and its own pronunciation together. A separate
    // repeated pronunciation row obscured these groups on short screens.
    if (layout == 'expressionComparison') {
      final notes = items.where((b) => b['kind'] == 'note').toList();
      for (var i = 0; i < 2; i++) {
        final matched = List<String>.from(items[i]['focusWords'] ?? []);
        add(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [pair(items[i], t)],
                    ),
                  ),
                  if (matched.isNotEmpty) ...[
                    SizedBox(width: t.sectionGap),
                    Expanded(
                      flex: (items[i]['focusFlex'] as int?) ?? 2,
                      child: pronunciations({
                        'words': matched,
                        'showWords': true,
                      }, t),
                    ),
                  ],
                ],
              ),
              if (i == 1)
                for (final note in notes) ...[
                  SizedBox(height: t.gap),
                  copy(note['text'], t),
                ],
            ],
          ),
          section: true,
        );
      }
      return out;
    }

    // A word-form comparison is one unit, with one useful phrase below it.
    if (layout == 'wordComparison') {
      add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 2; i++) ...[
              if (i != 0) SizedBox(width: t.inset),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    english(
                      items[i]['text'],
                      t,
                      size: t.focusWord,
                      label: items[i]['wordClass'] ?? items[i]['tag'],
                    ),
                    SizedBox(height: t.ipaGap),
                    ipa(items[i]['text'], t),
                    SizedBox(height: t.ipaMeaningGap),
                    meaning(items[i]['meaning'], t),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
      for (final item in items.skip(3)) {
        add(pair(item, t), section: true);
      }
      return out;
    }

    // A keyword, its IPA and its meaning form one readable learning block.
    if (layout == 'vocabulary') {
      // Include the IPA target's invisible vertical inset
      // when matching visible spacing in the example and between both groups.
      final internalGap = t.ipaGap;
      final visibleGap = t.gap;
      add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            english(
              items[0]['text'],
              t,
              size: t.word,
              label: items[0]['wordClass'],
            ),
            SizedBox(height: internalGap),
            pronunciations(items[1], t),
            SizedBox(height: t.ipaMeaningGap),
            Align(
              alignment: Alignment.centerLeft,
              child: tag(items[2]['text'], t, accent: true, size: t.body),
            ),
          ],
        ),
      );
      final remaining = items.skip(3).toList();
      if (remaining.isNotEmpty) {
        add(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in remaining)
                if (item['kind'] == 'english')
                  english(item['text'], t, size: t.context)
                else
                  Padding(
                    padding: EdgeInsets.only(
                      top: identical(item, remaining.first) ? 0 : visibleGap,
                    ),
                    child:
                        item['kind'] == 'caption' || item['kind'] == 'meaning'
                        ? meaning(item['text'], t)
                        : copy(item['text'], t),
                  ),
            ],
          ),
          section: true,
          spacing: t.sectionGap,
        );
      }
      return out;
    }

    final notes = items.where((b) => b['kind'] == 'note').toList();
    for (final item in items) {
      final kind = item['kind'];
      if (kind == 'note') continue;
      if (kind == 'objects') {
        add(TeachingObjects(block: item, size: t.compact ? 68 : 94 * t.scale));
      } else if (kind == 'pronunciations') {
        add(focusGroup(item, notes, t));
      } else if (kind == 'pair') {
        add(pair(item, t), section: true);
      } else if (kind == 'english') {
        add(
          english(item['text'], t, label: item['wordClass']),
          section: out.isNotEmpty,
        );
      } else {
        add(meaning(item['text'], t));
      }
    }
    if (!items.any((b) => b['kind'] == 'pronunciations') && notes.isNotEmpty) {
      add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < notes.length; i++) ...[
              if (i > 0) SizedBox(height: t.gap),
              copy(notes[i]['text'], t),
            ],
          ],
        ),
        section: true,
      );
    }
    return out;
  }

  Widget repairView(Map card, TrialType t) {
    final r = card['repair'] as Map,
        original = r['original'] as String,
        focus = r['word'] ?? '';
    final chunks = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?|[^A-Za-z]+")
        .allMatches(original);
    final target = r['target'] as String,
        word = RegExp(r'^[A-Za-z]+$').hasMatch(target);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: '放回原表达：'),
              for (final m in chunks)
                TextSpan(
                  text: m[0],
                  style: m[0]!.toLowerCase() == focus
                      ? const TextStyle(
                          color: _amber,
                          decoration: TextDecoration.underline,
                        )
                      : null,
                ),
            ],
          ),
          style: TextStyle(
            fontFamily: 'NotoSansIPA',
            fontSize: t.caption,
            color: Colors.white60,
            height: 1.35,
          ),
        ),
        SizedBox(height: t.gap),
        english(target, t, size: word ? t.word : t.sentence),
        if (controller.reviewIpa(target).isNotEmpty) ...[
          SizedBox(height: t.ipaGap),
          ipa(target, t, highlight: r['phone']),
        ],
      ],
    );
  }

  static void configureVocabulary(
    BuildContext context,
    Size bounds,
    LessonController controller,
  ) {
    final type = TrialType(bounds);
    final size = _VocabularyLayout(
      context,
      BoxConstraints(
        maxWidth: bounds.width,
        maxHeight: math.max(0, bounds.height - type.header),
      ),
      controller,
      type,
    ).size;
    _updateReviewPageSize(context, controller, size);
  }

  static void _updateReviewPageSize(
    BuildContext context,
    LessonController controller,
    int size,
  ) {
    if (controller.reviewPageSize != size) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) controller.configureReviewPageSize(size);
      });
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final c = controller, t = TrialType(box.biggest);
      final stepSummary = c is LessonSession && c.phase == LessonPhase.complete;
      final card = stepSummary ? null : c.teachingCard!;
      final summary = stepSummary || card!['summary'] == true;
      final headerHeight = stepSummary
          ? t.headerRow + t.gap + 1.5 + (c.reviewPage == 0 ? 10 : 13)
          : t.header;
      final board = card?['board'] as List? ?? const [];
      final objectScene =
          card?['repair'] == null &&
          board.length == 1 &&
          board.first['kind'] == 'objects';
      if (c is! LessonSession) configureVocabulary(context, box.biggest, c);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            key: const ValueKey('trial-course-header'),
            height: headerHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: t.headerRow,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          stepSummary && c.reviewPage == 0
                              ? 'AI点评'
                              : c.activeCourse.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: t.title,
                            color: Colors.white70,
                            height: 1.2,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (card?['paused'] == true)
                        tag('已暂停', t)
                      else if (card?['hasSpeechTarget'] == true &&
                          !summary &&
                          card?['answerLane'] != true)
                        SizedBox(width: 42, child: _Listening(controller: c)),
                    ],
                  ),
                ),
                SizedBox(height: t.gap),
                LinearProgressIndicator(
                  key: const ValueKey('trial-course-progress'),
                  semanticsLabel: stepSummary ? '课程进度' : null,
                  value: c.courseProgress,
                  minHeight: 1.5,
                  color: _mint.withValues(alpha: .75),
                  backgroundColor: Colors.white12,
                ),
              ],
            ),
          ),

          Expanded(
            child: summary
                ? _Vocabulary(
                    controller: c,
                    type: t,
                    summaryReview: summaryReview,
                  )
                : Align(
                    alignment: objectScene
                        ? Alignment.center
                        : Alignment.topLeft,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(
                        'board-entrance-${card!['id']}-${card['repair'] != null}',
                      ),
                      tween: Tween(begin: 0, end: 1),
                      duration:
                          (MediaQuery.disableAnimationsOf(context) ||
                              card['manualNavigation'] == true)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      builder: (context, value, child) => Opacity(
                        opacity: .65 + .35 * value,
                        child: Transform.translate(
                          offset: Offset(0, 4 * (1 - value)),
                          child: child,
                        ),
                      ),
                      child: Column(
                        key: ValueKey('trial-board-${card['id']}'),
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (card['repair'] != null)
                            repairView(card, t)
                          else if (objectScene)
                            TeachingObjects(
                              block: board.first,
                              centered: true,
                              size: math.min(
                                (box.maxHeight - t.header) * .76,
                                math.min(box.maxWidth * .35, 228.0),
                              ),
                            )
                          else
                            ...blocks(board, t),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      );
    },
  );
}

class _VocabularyLayout {
  static final _cache = Expando<_VocabularyLayout>();
  factory _VocabularyLayout(
    BuildContext context,
    BoxConstraints box,
    LessonController c,
    TrialType t,
  ) {
    final geometry = (
      box.maxWidth,
      box.maxHeight,
      t.scale,
      MediaQuery.textScalerOf(context),
      Directionality.of(context),
    );
    final words = c.courseReviewWords;
    final previous = _cache[c];
    if (c is GuidedTrackController &&
        previous?.geometry == geometry &&
        identical(previous?.words, words))
      return previous!;
    final key = words
        .map((w) => '$w:${c.teachingWordClass(w)}:${c.reviewIpa(w)}')
        .join('|');
    if (previous != null &&
        previous.geometry == geometry &&
        previous.key == key)
      return previous;
    final layout = classroomMeasure(
      'vocabulary-measure',
      () => _VocabularyLayout.measure(context, box, c, t, key, geometry, words),
    );
    _cache[c] = layout;
    return layout;
  }
  _VocabularyLayout.measure(
    BuildContext context,
    BoxConstraints box,
    LessonController c,
    TrialType t,
    this.key,
    this.geometry,
    this.words,
  ) {
    final stepVocabulary = c is LessonSession;
    final compactTrial = stepVocabulary && t.compact;
    final scaler = MediaQuery.textScalerOf(context);
    final columnGap = compactTrial ? 10.0 : t.sectionGap;
    final chromeHeight =
        scaler.scale(t.caption) * 1.4 + (stepVocabulary ? 0.0 : t.gap);
    final ipaTargetHeight = compactTrial ? 24.0 : 44.0;
    final wordSize = math.max(17.0, 22 * t.scale);
    final ipaSize = math.max(16.0, 19 * t.scale);
    double width(
      String text,
      double size, {
      bool bold = false,
      bool chinese = false,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: chinese ? 'NotoSansSC' : 'NotoSansIPA',
            fontSize: size,
            fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final result = painter.width;
      painter.dispose();
      return result;
    }

    // Reserve the real shaped word, class chip and intact IPA before paging.
    // Long vocabulary uses fewer columns, never smaller text or split phonemes.
    var minimumWidth = compactTrial ? 110.0 : math.max(180.0, 180 * t.scale);
    for (final word in words) {
      final label = c.teachingWordClass(word);
      final englishWidth =
          width(word, wordSize, bold: true) +
          (TeachingEnginePanel.isWordClass(label)
              ? width(label!, t.tag, chinese: true) + 3 * t.gap
              : 0);
      final ipaWidth = ipaUnits(c.reviewIpa(word)).fold<double>(
        0,
        (sum, unit) => sum + width(unit.text, ipaSize) + (unit.isSound ? 4 : 0),
      );
      minimumWidth = math.max(
        minimumWidth,
        math.max(englishWidth, ipaWidth) + 2,
      );
    }
    final columns = ((box.maxWidth + columnGap) / (minimumWidth + columnGap))
        .floor()
        .clamp(1, 3);
    final ipaLine = scaler.scale(ipaSize);
    final ipaInset = math.max(
      0.0,
      (ipaTargetHeight - (ipaLine * 1.15 + 2)) / 2,
    );
    final ipaGap = compactTrial
        ? 3.5
        : math.max(stepVocabulary ? 3.5 : 0.0, t.gap - ipaInset);
    final wordHeight = math.max(
      scaler.scale(wordSize) * LearningText.lineHeight,
      scaler.scale(t.tag) * 1.35 + 4,
    );
    final rowGap = stepVocabulary ? (compactTrial ? 5.0 : t.gap) : 0.0;
    final rowHeight =
        wordHeight +
        ipaGap +
        math.max(ipaTargetHeight, ipaLine * 1.3 + 2) +
        (stepVocabulary ? 0.0 : t.sectionGap - ipaInset);
    final footerHeight = stepVocabulary ? 0.0 : chromeHeight;
    final rows =
        ((box.maxHeight - chromeHeight - footerHeight + rowGap) /
                (rowHeight + rowGap))
            .floor()
            .clamp(1, 6 ~/ columns);

    this.columns = columns;
    this.rows = rows;
    this.rowHeight = rowHeight;
    this.rowGap = rowGap;
    this.titleHeight = chromeHeight;
    this.footerHeight = footerHeight;
    this.wordSize = wordSize;
    this.ipaSize = ipaSize;
    this.ipaGap = ipaGap;
    this.minimumWidth = minimumWidth;
    this.columnGap = columnGap;
    this.ipaTargetHeight = ipaTargetHeight;
  }
  late final int columns, rows;
  final String key;
  final (double, double, double, TextScaler, TextDirection) geometry;
  final List<String> words;
  late final double rowHeight,
      rowGap,
      titleHeight,
      footerHeight,
      wordSize,
      ipaSize,
      ipaGap,
      minimumWidth,
      columnGap,
      ipaTargetHeight;
  int get size => rows * columns;
}

class _Vocabulary extends StatelessWidget {
  const _Vocabulary({
    required this.controller,
    required this.type,
    this.summaryReview,
  });
  final LessonController controller;
  final Widget? summaryReview;
  final TrialType type;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final c = controller, t = type;
      if (c.reviewPage == 0) {
        final compact =
            MediaQuery.sizeOf(context).height < 440 || box.maxHeight < 280;
        return _Summary(
          wordCount: c is LessonSession ? null : c.courseReviewWords.length,
          type: t,
          compact: compact,
          reviewContent: c is LessonSession
              ? summaryReview
              : _GuidedReview(controller: c, type: t, compact: compact),
        );
      }
      final words = c.courseReviewWords;
      final layout = _VocabularyLayout(context, box, c, t);
      final columns = layout.columns, rows = layout.rows, size = layout.size;
      if (c is LessonSession) {
        TeachingEnginePanel._updateReviewPageSize(context, c, size);
      }
      final titleHeight = layout.titleHeight,
          footerHeight = layout.footerHeight,
          rowHeight = layout.rowHeight,
          wordSize = layout.wordSize,
          ipaSize = layout.ipaSize,
          ipaGap = layout.ipaGap;
      final pages = (words.length / size).ceil().clamp(1, 100),
          page = (c.reviewPage - 1).clamp(0, pages - 1);
      final current = words.skip(page * size).take(size).toList();
      final pageColumns =
          c is LessonSession && columns == 3 && rows >= 2 && current.length == 4
          ? 2
          : columns;
      final queueLabel = c is LessonSession && c.vocabularyPlaying
          ? '停止词表连播'
          : '连播本课核心词';
      final title = SizedBox(
        height: titleHeight,
        child: Row(
          children: [
            Expanded(
              child: Text(
                '本课完整词表 · ${words.length} 词',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: t.caption,
                  color: _mint,
                ),
              ),
            ),
            Text(
              '${page + 1} / $pages',
              style: TextStyle(fontSize: t.caption, color: Colors.white54),
            ),
            if (c is LessonSession)
              Semantics(
                identifier: 'trial-vocabulary-autoplay',
                button: true,
                label: queueLabel,
                onTap: c.toggleVocabularyPlayback,
                child: Tooltip(
                  message: queueLabel,
                  excludeFromSemantics: true,
                  child: IconButton(
                    constraints: BoxConstraints.tightFor(
                      width: 36,
                      height: titleHeight,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: c.toggleVocabularyPlayback,
                    color: _mint,
                    iconSize: 22,
                    icon: Icon(
                      c.vocabularyPlaying
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
      final grid = Column(
        key: const ValueKey('lesson-vocabulary-grid'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (
            var row = 0;
            row < rows && row * pageColumns < current.length;
            row++
          ) ...[
            if (row > 0 && layout.rowGap > 0) SizedBox(height: layout.rowGap),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: rowHeight),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var col = 0; col < pageColumns; col++) ...[
                    if (col > 0) SizedBox(width: layout.columnGap),
                    Expanded(
                      child: col + row * pageColumns >= current.length
                          ? const SizedBox()
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _vocabularyWord(
                                  c,
                                  current[row * pageColumns + col],
                                  t,
                                  wordSize,
                                ),
                                SizedBox(height: ipaGap),
                                IpaText(
                                  c.reviewIpa(current[row * pageColumns + col]),
                                  controller: c,
                                  compact: true,
                                  singleLine: true,
                                  minimumTargetHeight: layout.ipaTargetHeight,
                                  style: TextStyle(
                                    fontFamily: 'NotoSansIPA',
                                    fontSize: ipaSize,
                                    color: Colors.white60,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
      final accessibleGrid = c is LessonSession
          ? Semantics(identifier: 'lesson-vocabulary-grid', child: grid)
          : grid;
      final gridContent = box.maxWidth >= layout.minimumWidth
          ? accessibleGrid
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: layout.minimumWidth,
                child: accessibleGrid,
              ),
            );
      final footer = SizedBox(
        height: footerHeight,
        child: c is LessonSession
            ? null
            : VocabularyFooter(controller: c, fontSize: t.caption),
      );
      if (box.maxHeight <= titleHeight + footerHeight) {
        return SingleChildScrollView(
          child: Column(children: [title, gridContent, footer]),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          Expanded(
            child: c is LessonSession
                ? LayoutBuilder(
                    builder: (context, viewport) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: viewport.maxHeight,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: gridContent,
                        ),
                      ),
                    ),
                  )
                : SingleChildScrollView(child: gridContent),
          ),
          footer,
        ],
      );
    },
  );

  Widget _vocabularyWord(
    LessonController controller,
    String word,
    TrialType type,
    double size,
  ) {
    final text = TeachingEnginePanel(controller: controller)
        .english(word, type, size: size);
    if (controller is! LessonSession || controller.vocabularyWord != word)
      return text;
    return Semantics(
      selected: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _mint.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(4),
        ),
        child: text,
      ),
    );
  }
}

class VocabularyFooter extends StatelessWidget {
  const VocabularyFooter({
    super.key,
    required this.controller,
    required this.fontSize,
  });

  final LessonController controller;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final counts =
        controller.teachingCard?['learningSummary']?['counts'] as Map? ?? {};
    final label = Text(
      counts.isEmpty
          ? '支持级别按实际表现记录'
          : '跟读 ${counts['follow'] ?? 0} · 提示表达 ${counts['supported'] ?? 0} · 变式 ${counts['transfer'] ?? 0}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: fontSize,
        color: Colors.white54,
      ),
    );
    if (controller is! LessonSession)
      return Align(alignment: Alignment.centerLeft, child: label);
    final pages = (controller.reviewPageCount - 1).clamp(1, 100);
    final page = controller.reviewPage.clamp(1, pages);
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Expanded(child: label),
          const SizedBox(width: 7),
          SizedBox(
            width: math.min(64.0, box.maxWidth * .2),
            child: LinearProgressIndicator(
              key: const ValueKey('trial-vocabulary-page-progress'),
              semanticsLabel: '词表页进度，第 $page 页，共 $pages 页',
              value: page / pages,
              minHeight: 1.5,
              color: _mint.withValues(alpha: .75),
              backgroundColor: Colors.white12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Listening extends StatelessWidget {
  const _Listening({required this.controller});
  final LessonController controller;
  @override
  Widget build(BuildContext context) {
    final c = controller,
        processing = c.automaticState == 'processing',
        active =
            c.automaticReading &&
            !c.playing &&
            !processing &&
            !c.coursePaused &&
            c.automaticState != 'error';
    final amplitude = active ? c.micLevel.clamp(0, 1) : 0.0;
    return Semantics(
      label: processing
          ? '正在确认'
          : active
          ? '正在收音'
          : c.playing
          ? '示范播放中'
          : '收音暂停',
      child: SizedBox(
        width: 42,
        height: 24,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 5; i++)
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 90),
                width: 4,
                height:
                    [5.0, 10.0, 15.0, 10.0, 5.0][i] +
                    amplitude * [2.0, 3.0, 5.0, 3.0, 2.0][i],
                decoration: BoxDecoration(
                  color: processing
                      ? _amber
                      : active
                      ? _mint
                      : Colors.white30,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.wordCount,
    required this.type,
    required this.compact,
    this.reviewContent,
  });
  final int? wordCount;
  final TrialType type;
  final bool compact;
  final Widget? reviewContent;

  @override
  Widget build(BuildContext context) {
    final gap = compact ? 4.0 : type.gap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Semantics(
            identifier: 'lesson-summary-scroll',
            child: SingleChildScrollView(
              key: const ValueKey('lesson-summary-scroll'),
              primary: false,
              padding: EdgeInsets.only(bottom: wordCount == null ? 14 : gap),
              child: reviewContent ?? const SizedBox.shrink(),
            ),
          ),
        ),
        if (wordCount case final count?) ...[
          SizedBox(height: gap),
          Text(
            '完整 $count 词词表 · 用右箭头查看',
            style: TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: type.caption,
              color: Colors.white54,
            ),
          ),
        ],
      ],
    );
  }
}

class _GuidedReview extends StatelessWidget {
  const _GuidedReview({
    required this.controller,
    required this.type,
    required this.compact,
  });

  final LessonController controller;
  final TrialType type;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller,
        t = type,
        s = c.teachingCard?['learningSummary'] as Map? ?? {};
    final counts = s['counts'] as Map? ?? {},
        sentences = List<String>.from(s['sentences'] ?? []),
        review = List<String>.from(s['review'] ?? []);
    final gap = compact ? 4.0 : t.gap;
    Widget copy(String value, {Color color = Colors.white70}) => Text(
      value,
      style: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: compact ? 13 : t.body,
        color: color,
        height: 1.35,
      ),
    );
    final countsText = counts.isEmpty
        ? '正在整理本次实际记录。'
        : '跟读 ${counts['follow'] ?? 0} · 提示表达 ${counts['supported'] ?? 0} · 变式 ${counts['transfer'] ?? 0}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        copy('本次实际表现', color: _mint),
        SizedBox(height: gap),
        if (sentences.isNotEmpty) ...[
          LearningText(
            sentences.last,
            controller: c,
            size: compact ? 22 : t.sentence,
            animate: false,
          ),
          SizedBox(height: gap),
        ],
        Wrap(
          spacing: 12,
          runSpacing: compact ? 2 : gap,
          children: [
            copy(countsText),
            if (review.isNotEmpty)
              copy('待复习：${review.join('、')}', color: _amber),
          ],
        ),
        SizedBox(height: gap),
        if ((s['skipped'] ?? 0) > 0) copy('跳过 ${s['skipped']} 段，未记作完成。'),
      ],
    );
  }
}
