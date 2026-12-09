import 'package:flutter/material.dart';

/// Rebuilds a snapshot-based paint delegate each frame while its effect runs.
class FrameBuilder extends StatefulWidget {
  const FrameBuilder({super.key, required this.builder, this.enabled = true});

  final WidgetBuilder builder;
  final bool enabled;

  @override
  State<FrameBuilder> createState() => _FrameBuilderState();
}

class _FrameBuilderState extends State<FrameBuilder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _frames = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _frames.repeat();
  }

  @override
  void didUpdateWidget(covariant FrameBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled == oldWidget.enabled) return;
    if (widget.enabled) {
      _frames.repeat();
    } else {
      _frames.stop();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _frames,
    builder: (context, _) => widget.builder(context),
  );

  @override
  void dispose() {
    _frames.dispose();
    super.dispose();
  }
}
