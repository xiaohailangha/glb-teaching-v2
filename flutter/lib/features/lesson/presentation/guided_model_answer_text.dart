import 'package:flutter/material.dart';

/// Persistent green breathing answer shown in the classroom.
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
