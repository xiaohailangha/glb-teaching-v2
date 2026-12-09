import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Objects stay on the same surface while the learner chooses or corrects one.
class TeachingObjects extends StatelessWidget {
  const TeachingObjects({
    super.key,
    required this.block,
    required this.size,
    this.centered = false,
  });

  final Map block;
  final double size;
  final bool centered;
  @override
  Widget build(BuildContext context) {
    final selected = block['selected'] as String?;
    final objects = (block['objects'] as List).cast<Map>();
    final visible = objects.where(
      (o) => selected == null || o['asset'] == selected,
    );
    final reduced = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: size,
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOut,
        layoutBuilder: (current, outgoing) => Stack(
          alignment: centered ? Alignment.center : Alignment.centerLeft,
          children: [
            for (final previous in outgoing) ExcludeSemantics(child: previous),
            if (current != null) current,
          ],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            alignment: Alignment.bottomCenter,
            scale: Tween(begin: .82, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: Row(
          key: ValueKey((selected, visible.map((o) => o['asset']).join('/'))),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, object) in visible.indexed) ...[
              if (index > 0) SizedBox(width: size * .18),
              Flexible(
                child: SvgPicture.asset(
                  'assets/avatar/images/${object['asset']}.svg',
                  // Visual props ship with the UI. The formal per-lesson
                  // manifest deliberately contains no shared image entries.
                  bundle: rootBundle,
                  key: ValueKey('teaching-object-${object['asset']}'),
                  semanticsLabel: object['meaning'] as String,
                  width: size * (selected == null ? .88 : 1),
                  height: size * (selected == null ? .88 : 1),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
