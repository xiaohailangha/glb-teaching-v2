import 'dart:async';

import 'package:flutter/material.dart';

/// Displays only actual recognition text, including corrections to partial ASR.
class LiveSpeechCaption extends StatefulWidget {
  static const lineHeight = 1.4;
  static TextStyle typography(double fontSize) => TextStyle(
    fontFamily: 'NotoSansSC',
    fontSize: fontSize,
    height: lineHeight,
    fontWeight: FontWeight.w400,
  );

  const LiveSpeechCaption({
    super.key,
    required this.text,
    required this.active,
    required this.fontSize,
    this.maxLines = 2,
    this.incremental = false,
  });
  final String text;
  final bool active;
  final double fontSize;
  final int maxLines;
  final bool incremental;
  @override
  State<LiveSpeechCaption> createState() => _LiveSpeechCaptionState();
}

class _LiveSpeechCaptionState extends State<LiveSpeechCaption>
    with SingleTickerProviderStateMixin {
  late final AnimationController cursor = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  Timer? typing;
  String shown = '';
  bool reduced = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = MediaQuery.disableAnimationsOf(context);
    updateText();
  }

  @override
  void didUpdateWidget(LiveSpeechCaption old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.active != widget.active) updateText();
  }

  void updateText() {
    typing?.cancel();
    if (widget.active && !reduced) {
      cursor.repeat(reverse: true);
    } else {
      cursor.stop();
    }
    if (reduced || !widget.active && !widget.incremental) {
      shown = widget.text;
      return;
    }
    final target = widget.text.characters.toList(),
        current = shown.characters.toList();
    var count = 0;
    while (count < target.length &&
        count < current.length &&
        target[count] == current[count]) {
      count++;
    }
    shown = target.take(count).join();
    final stride = widget.incremental
        ? ((target.length - count) / 22).ceil().clamp(1, 1000)
        : ((target.length - count) / 10).ceil().clamp(1, 1000);
    if (count == target.length) return;
    typing = Timer.periodic(
      Duration(milliseconds: widget.incremental ? 24 : 16),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        count = (count + stride).clamp(0, target.length);
        setState(() => shown = target.take(count).join());
        if (count == target.length) timer.cancel();
      },
    );
  }

  @override
  void dispose() {
    typing?.cancel();
    cursor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) return const SizedBox.shrink();
    final style = LiveSpeechCaption.typography(widget.fontSize)
        .copyWith(color: const Color(0xFFBDE5DD));
    final strut = StrutStyle.fromTextStyle(style, forceStrutHeight: true);
    return Padding(
      padding: EdgeInsets.zero,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '你说',
            key: const ValueKey('live-caption-label'),
            style: style.copyWith(color: Colors.white54),
            strutStyle: strut,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              label: widget.text,
              child: ExcludeSemantics(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final displayed = shown;
                    final painter = TextPainter(
                      text: TextSpan(text: displayed, style: style),
                      strutStyle: strut,
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                      maxLines: widget.maxLines,
                      ellipsis: '…',
                    )..layout(maxWidth: box.maxWidth - 5);
                    final caret = painter.getOffsetForCaret(
                      TextPosition(offset: displayed.length),
                      const Rect.fromLTWH(0, 0, 2, 20),
                    );
                    final textHeight = painter.height;
                    painter.dispose();
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Text(
                            displayed,
                            key: const ValueKey('live-caption-text'),
                            maxLines: widget.maxLines,
                            overflow: TextOverflow.ellipsis,
                            style: style,
                            strutStyle: strut,
                          ),
                        ),
                        if (widget.active)
                          Positioned(
                            left: (caret.dx + 2).clamp(0, box.maxWidth - 2),
                            top: (caret.dy + 3).clamp(
                              0.0,
                              (textHeight - widget.fontSize).clamp(
                                0.0,
                                double.infinity,
                              ),
                            ),
                            child: AnimatedBuilder(
                              animation: cursor,
                              builder: (context, _) => Opacity(
                                opacity: reduced ? 1 : .35 + .65 * cursor.value,
                                child: Container(
                                  key: const ValueKey('live-caption-caret'),
                                  width: 2,
                                  height: widget.fontSize,
                                  color: const Color(0xFFBDE5DD),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
