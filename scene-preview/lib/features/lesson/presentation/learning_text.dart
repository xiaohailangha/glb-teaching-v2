import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../application/lesson_controller.dart';
import '../domain/guided_word_focus.dart';

/// Native shaping owns spaces and wrapping; word hit testing does not create
/// independent layout boxes that waste the available reading width.
class LearningText extends StatefulWidget {
  static const lineHeight = 1.20;
  const LearningText(
    this.text, {
    super.key,
    required this.controller,
    this.size = 30,
    this.animate = true,
    this.trailing,
    this.trailingWidth = 0,
    this.focusPhrase = '',
    this.focusOccurrence,
    this.animateFocus = false,
    this.waveWordMarks = false,
    this.textStyle,
    this.singleLineCaption = false,
    this.captionMaxLines = 1,
    this.redCorrections = false,
    this.showWordFeedback = true,
  });
  final String text;
  final LessonController controller;
  final double size;
  final bool animate;
  final Widget? trailing;
  final double trailingWidth;
  final String focusPhrase;
  final int? focusOccurrence;
  final TextStyle? textStyle;
  final bool singleLineCaption, animateFocus, waveWordMarks;
  final int captionMaxLines;
  final bool redCorrections, showWordFeedback;
  @override
  State<LearningText> createState() => _LearningTextState();
}

class _LearningTextState extends State<LearningText>
    with SingleTickerProviderStateMixin {
  late final _focusMotion = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 90),
  );
  final _taps = <int, TapGestureRecognizer>{};
  void _clearTaps() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void didUpdateWidget(LearningText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.controller != widget.controller)
      _clearTaps();
    if (widget.animateFocus &&
        (old.focusPhrase != widget.focusPhrase ||
            old.focusOccurrence != widget.focusOccurrence)) {
      if (widget.focusPhrase.isEmpty ||
          MediaQuery.disableAnimationsOf(context)) {
        _focusMotion.value = 1;
      } else {
        _focusMotion.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _focusMotion.dispose();
    _clearTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animateFocus || MediaQuery.disableAnimationsOf(context))
      return _text(context, 1);
    return AnimatedBuilder(
      animation: _focusMotion,
      builder: (context, _) =>
          _text(context, Curves.easeOut.transform(_focusMotion.value)),
    );
  }

  Widget _text(BuildContext context, double focusStrength) => LayoutBuilder(
    builder: (context, box) {
      final c = widget.controller,
          focus = c.teachingCard?['focus'] as List? ?? const [];
      final canReplay =
          !widget.singleLineCaption &&
          widget.trailing == null &&
          c.canPreviewSentence(widget.text);
      final trailing = canReplay
          ? _SentenceReplay(onTap: () => c.previewSentence(widget.text))
          : widget.trailing;
      final trailingWidth = canReplay ? 60.0 : widget.trailingWidth;
      final phraseRange = guidedFocusRange(
        widget.text,
        widget.focusPhrase,
        widget.focusOccurrence,
      );
      var size = widget.size;
      final singleWord = RegExp(r"^[A-Za-z]+[.,!?;:]*$")
          .hasMatch(widget.text.trim());
      final base = DefaultTextStyle.of(context).style.merge(
        TextStyle(
          fontFamily: 'NotoSansIPA',
          fontFamilyFallback: const ['NotoSansSC'],
          fontSize: size,
          height: LearningText.lineHeight,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ).merge(widget.textStyle),
      );
      if (singleWord && !widget.singleLineCaption) {
        final p = TextPainter(
          text: TextSpan(text: widget.text, style: base),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final availableWidth = (box.maxWidth - trailingWidth - 1).clamp(
          0.0,
          double.infinity,
        );
        if (p.width > availableWidth) {
          size *= availableWidth / p.width;
        }
        p.dispose();
      }
      final spans = <InlineSpan>[];
      final marks = <_WordMark>[];
      final occurrences = <String, int>{};
      var wordIndex = 0;
      for (final token in RegExp(
        r"[A-Za-z]+(?:['’‘][A-Za-z]+)?|[^A-Za-z]+",
      ).allMatches(widget.text)) {
        final value = token[0]!;
        if (!RegExp(r'^[A-Za-z]').hasMatch(value)) {
          spans.add(TextSpan(text: value));
          continue;
        }
        final key = normalizeGuidedWord(value);
        final occurrence = occurrences.update(
          key,
          (index) => index + 1,
          ifAbsent: () => 0,
        );
        final status = !widget.showWordFeedback
            ? null
            : c.wordFeedback
                  .where(
                    (w) =>
                        w['word'] == key &&
                        (w['position'] == null || w['position'] == wordIndex),
                  )
                  .firstOrNull?['status'];
        wordIndex++;
        final speaking = c.playing && c.spokenWord == key,
            emphasized =
                focus.contains(key) ||
                (phraseRange != null &&
                    token.start >= phraseRange.start &&
                    token.end <= phraseRange.end);
        final wrong = status != null && status != 'good';
        final color = wrong && widget.redCorrections
            ? const Color(0xffff776e)
            : wrong || emphasized || speaking
            ? Color.lerp(
                base.color ?? Colors.white,
                const Color(0xFFFFD4A3),
                emphasized && !wrong && !speaking
                    ? .28 + .72 * focusStrength
                    : 1,
              )!
            : status == 'good'
            ? const Color(0xFFBDE5DD)
            : (base.color ?? Colors.white);
        final marked = wrong || emphasized;
        final markColor = (wrong ? color : const Color(0xFFFFD4A3)).withValues(
          alpha: .65,
        );
        if (widget.waveWordMarks && marked) {
          marks.add((
            selection: TextSelection(
              baseOffset: token.start,
              extentOffset: token.end,
            ),
            color: markColor,
          ));
        }
        final tap = _taps.putIfAbsent(token.start, TapGestureRecognizer.new)
          ..onTap = () => c.previewBoardWord(widget.text, value, occurrence);
        spans.add(
          TextSpan(
            text: value,
            recognizer: tap,
            mouseCursor: SystemMouseCursors.click,
            style: TextStyle(
              color: color,
              shadows: emphasized || speaking
                  ? [
                      Shadow(
                        color: const Color(0xffffce91)
                            .withValues(alpha: .22 * focusStrength),
                        blurRadius: 9,
                      ),
                    ]
                  : null,
              decoration: marked && !widget.waveWordMarks
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationStyle: wrong
                  ? TextDecorationStyle.wavy
                  : TextDecorationStyle.solid,
              decorationColor: markColor,
              decorationThickness: 1.3,
            ),
          ),
        );
      }
      if (trailing != null) {
        spans.add(
          WidgetSpan(alignment: PlaceholderAlignment.middle, child: trailing),
        );
      }
      final shaped = Text.rich(
        TextSpan(children: spans),
        key: const ValueKey('learning-shaped-text'),
        style: base.copyWith(
          fontSize: size,
          height: widget.waveWordMarks ? 1.45 : base.height,
          leadingDistribution: widget.waveWordMarks
              ? TextLeadingDistribution.even
              : base.leadingDistribution,
        ),
        textHeightBehavior: widget.waveWordMarks
            ? const TextHeightBehavior(applyHeightToFirstAscent: false)
            : null,
        textAlign: widget.singleLineCaption ? TextAlign.center : null,
        softWrap: widget.singleLineCaption
            ? widget.captionMaxLines > 1
            : (!singleWord || trailing != null),
        maxLines: widget.singleLineCaption
            ? widget.captionMaxLines
            : (singleWord && trailing == null ? 1 : null),
        overflow: widget.singleLineCaption ? TextOverflow.ellipsis : null,
        strutStyle: widget.singleLineCaption
            ? StrutStyle.fromTextStyle(base, forceStrutHeight: true)
            : null,
      );
      final text = SizedBox(
        width: widget.singleLineCaption ? null : box.maxWidth,
        child: widget.waveWordMarks
            ? Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: _WordWaves(marks: marks, child: shaped),
              )
            : shaped,
      );
      if (!widget.animate || MediaQuery.disableAnimationsOf(context))
        return text;
      return TweenAnimationBuilder<double>(
        key: ValueKey(widget.text),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        child: text,
        builder: (context, value, child) => Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 7 * (1 - value)),
            child: child,
          ),
        ),
      );
    },
  );
}

typedef _WordMark = ({TextSelection selection, Color color});

class _WordWaves extends SingleChildRenderObjectWidget {
  const _WordWaves({required this.marks, required super.child});
  final List<_WordMark> marks;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWordWaves(marks);

  @override
  void updateRenderObject(BuildContext context, _RenderWordWaves renderObject) {
    renderObject.marks = marks;
    renderObject.markNeedsPaint();
  }
}

class _RenderWordWaves extends RenderProxyBox {
  _RenderWordWaves(this.marks);
  List<_WordMark> marks;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (marks.isEmpty) return;
    // Use the rendered paragraph's boxes so wrapping and trailing controls
    // never shift the marks relative to the original words.
    RenderObject? node = child;
    while (node != null && node is! RenderParagraph) {
      RenderObject? next;
      node.visitChildren((child) => next ??= child);
      node = next;
    }
    if (node is! RenderParagraph) return;
    final origin =
        offset +
        MatrixUtils.transformPoint(node.getTransformTo(this), Offset.zero);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    for (final mark in marks) {
      paint.color = mark.color;
      final boxes = node.getBoxesForSelection(
        mark.selection,
        boxHeightStyle: BoxHeightStyle.tight,
      );
      for (final box in boxes) {
        final left = origin.dx + box.left + .65;
        final right = origin.dx + box.right - .65;
        if (right <= left) continue;
        final middle = origin.dy + box.bottom + 4.5;
        final path = Path()..moveTo(left, middle);
        for (double x = left + 1; x < right; x++) {
          path.lineTo(x, middle + math.sin((x - left) * math.pi / 3.5) * 1.2);
        }
        path.lineTo(
          right,
          middle + math.sin((right - left) * math.pi / 3.5) * 1.2,
        );
        context.canvas.drawPath(path, paint);
      }
    }
  }
}

class _SentenceReplay extends StatelessWidget {
  const _SentenceReplay({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const mint = Color(0xFFBDE5DD);
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Tooltip(
        message: '复读整句',
        excludeFromSemantics: true,
        child: Semantics(
          button: true,
          label: '复读整句',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(6),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 5),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: mint.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.replay_rounded, size: 14, color: mint),
                    SizedBox(width: 3),
                    Text(
                      '复读',
                      style: TextStyle(fontSize: 12, height: 1.2, color: mint),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
