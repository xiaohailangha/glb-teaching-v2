import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../domain/course_catalog.dart';

const _night = Color(0xFF111D26);
const _accent = Color(0xFFBDE5DD);
const _unavailable = [Color(0xFFBFC3C5), Color(0xFF999FA4)];
const _palettes = [
  [Color(0xFFFFC985), Color(0xFFF48168)],
  [Color(0xFFB2EFE0), Color(0xFF56B8B6)],
  [Color(0xFFD6C8FC), Color(0xFFA18DD6)],
  [Color(0xFFFFD69C), Color(0xFFDB927A)],
  [Color(0xFFF2E5A4), Color(0xFF9ECFA6)],
  [Color(0xFFB6DBF4), Color(0xFF7CA3D7)],
  [Color(0xFFFAB9BC), Color(0xFFDC819B)],
  [Color(0xFFD9EAA7), Color(0xFF9FBE86)],
];

/// The teaching route stays mounted and visible through the frosted overlay.
Future<void> showCourseLibrary(
  BuildContext context, {
  required FormalDirectory directory,
  String? initialCourseId,
  required FutureOr<void> Function(CourseInfo) onSelected,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: Duration(milliseconds: reduced ? 0 : 220),
      reverseTransitionDuration: Duration(milliseconds: reduced ? 0 : 180),
      pageBuilder: (_, _, _) => CourseLibraryPage(
        directory: directory,
        initialCourseId: initialCourseId,
        onSelected: onSelected,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class CourseLibraryPage extends StatefulWidget {
  const CourseLibraryPage({
    super.key,
    required this.directory,
    this.initialCourseId,
    required this.onSelected,
  });
  final FormalDirectory directory;
  final String? initialCourseId;
  final FutureOr<void> Function(CourseInfo) onSelected;

  @override
  State<CourseLibraryPage> createState() => _CourseLibraryPageState();
}

class _CourseLibraryPageState extends State<CourseLibraryPage>
    with SingleTickerProviderStateMixin {
  String _unit = '';
  List<CourseInfo> get catalog => widget.directory.courses;
  late final types = [
    for (final name in widget.directory.categories)
      CourseType(
        name,
        name,
        catalog.where((c) => c.category == name).map((c) => c.id).toList(),
      ),
  ];
  late final AnimationController _position;
  late List<int> _indices;
  late String _type;
  bool _opening = false;
  double _stride = 220;
  int get _page => _position.value.round();
  double _bounded(double position) => position.clamp(0, _indices.length - 1);
  @override
  void initState() {
    super.initState();
    final selectedId =
        widget.initialCourseId ??
        (catalog.where((course) => course.status == 'published').firstOrNull ??
                catalog.first)
            .id;
    final initial = catalog.indexWhere((c) => c.id == selectedId);
    final type = types.firstWhere(
      (type) => type.courseIds.contains(selectedId),
      orElse: () => types.firstWhere(
        (t) => t.courseIds.contains(catalog.first.id),
        orElse: () => types.first,
      ),
    );
    _type = type.id;
    _unit = initial >= 0
        ? catalog[initial].unit
        : widget.directory.units.firstWhere((u) => u['category'] == _type)['id']
              as String;
    _indices = [
      for (var i = 0; i < catalog.length; i++)
        if (type.courseIds.contains(catalog[i].id) && catalog[i].unit == _unit)
          i,
    ];
    _position = AnimationController(
      vsync: this,
      upperBound: math.max(1, catalog.length - 1).toDouble(),
      value: math.max(0, _indices.indexOf(initial)).toDouble(),
    );
  }

  void _filter(CourseType type) {
    if (_opening || _type == type.id) return;
    _position.stop();
    setState(() {
      _type = type.id;
      _unit =
          widget.directory.units.firstWhere((u) => u['category'] == _type)['id']
              as String;
      _indices = [
        for (var i = 0; i < catalog.length; i++)
          if (type.courseIds.contains(catalog[i].id) &&
              catalog[i].unit == _unit)
            i,
      ];
      _position.value = 0;
    });
  }

  void _selectUnit(String value) {
    if (_opening || value == _unit) return;
    _position.stop();
    setState(() {
      _unit = value;
      _indices = [
        for (var i = 0; i < catalog.length; i++)
          if (catalog[i].category == _type && catalog[i].unit == _unit) i,
      ];
      _position.value = 0;
    });
  }

  void _settle(double target) {
    if (_opening) return;
    final position = _bounded(target);
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = position;
    } else {
      _position.animateTo(
        position,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _activate(int slot) {
    final course = catalog[_indices[slot]];
    if (_opening || course.status != 'published') return;
    if (slot == _page) {
      _open(course);
    } else {
      _settle(slot.toDouble());
    }
  }

  Future<void> _open(CourseInfo course) async {
    _position.stop();
    setState(() => _opening = true);
    try {
      await widget.onSelected(course);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _opening = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  Widget _deck() => LayoutBuilder(
    builder: (context, box) {
      final reduced = MediaQuery.disableAnimationsOf(context);
      final portrait = box.maxHeight > box.maxWidth;
      final cardHeight = math.min(
        portrait ? 720.0 : 570.0,
        box.maxHeight * .93,
      );
      final width = math.min(
        portrait ? box.maxWidth * .80 : 410.0,
        cardHeight * .70,
      );
      final position = _position.value;
      final center = _page;
      _stride = width * .72;
      final slots = [
        for (
          var i = math.max(0, center - 3);
          i <= math.min(_indices.length - 1, center + 3);
          i++
        )
          i,
      ]..sort((a, b) => (b - position).abs().compareTo((a - position).abs()));
      return Semantics(
        container: true,
        explicitChildNodes: true,
        child: GestureDetector(
          key: const ValueKey('course-deck'),
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: _opening || _indices.length < 2
              ? null
              : (_) => _position.stop(),
          onHorizontalDragUpdate: _opening || _indices.length < 2
              ? null
              : (event) => _position.value = _bounded(
                  _position.value - event.delta.dx / _stride,
                ),
          onHorizontalDragEnd: _opening || _indices.length < 2
              ? null
              : (event) {
                  final velocity = event.primaryVelocity ?? 0;
                  final target = velocity.abs() > 450
                      ? (velocity < 0
                            ? _position.value.floor() + 1
                            : _position.value.ceil() - 1)
                      : _position.value.round();
                  _settle(target.toDouble());
                },
          onHorizontalDragCancel: () =>
              _settle(_position.value.roundToDouble()),
          child: ClipRect(
            child: SizedBox.expand(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (final slot in slots)
                    Builder(
                      builder: (context) {
                        final delta = slot - position;
                        final distance = delta.abs();
                        final course = catalog[_indices[slot]];
                        final published = course.status == 'published';
                        final canOpen = published && !_opening;
                        final action = !published
                            ? '未开放'
                            : slot == center
                            ? '进入课程'
                            : '居中课程';
                        return Transform.translate(
                          offset: Offset(
                            delta * width * .62,
                            reduced ? 0 : distance * 12,
                          ),
                          child: Transform.scale(
                            scale: reduced
                                ? 1
                                : math.pow(.78, distance).toDouble(),
                            child: Transform.rotate(
                              angle: reduced
                                  ? 0
                                  : delta.clamp(-2.0, 2.0) * .035,
                              child: Opacity(
                                opacity: math.max(0.0, 1 - distance * .25),
                                child: SizedBox(
                                  width: width,
                                  height: cardHeight,
                                  child: Semantics(
                                    key: slot == center
                                        ? const ValueKey('active-course-target')
                                        : ValueKey(course.id),
                                    container: true,
                                    button: published,
                                    enabled: canOpen,
                                    label: '$action：${course.title}',
                                    onTap: canOpen
                                        ? () => _activate(slot)
                                        : null,
                                    child: AbsorbPointer(
                                      absorbing: !canOpen,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        excludeFromSemantics: true,
                                        onTap: canOpen
                                            ? () => _activate(slot)
                                            : null,
                                        child: ExcludeSemantics(
                                          child: _Poster(
                                            course: course,
                                            colors: published
                                                ? _palettes[types.indexWhere(
                                                        (type) =>
                                                            type.id ==
                                                            course.category,
                                                      ) %
                                                      _palettes.length]
                                                : _unavailable,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  if (_opening)
                    const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_opening,
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  _night.withValues(alpha: .30),
                  _night.withValues(alpha: .20),
                  _night.withValues(alpha: .44),
                ],
              ),
            ),
            child: SafeArea(
              child: AnimatedBuilder(
                animation: _position,
                builder: (context, _) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(
                        left: 16,
                        right: 12,
                        top: 2,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: CourseTypeStrip(
                              types: types,
                              selected: _type,
                              enabled: !_opening,
                              onSelected: _filter,
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭课程',
                            constraints: const BoxConstraints.tightFor(
                              width: 36,
                              height: 36,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: _opening
                                ? null
                                : () => Navigator.pop(context),
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 21,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: CourseTypeStrip(
                        types: [
                          for (final u in widget.directory.units.where(
                            (u) => u['category'] == _type,
                          ))
                            CourseType(
                              u['id'] as String,
                              u['title'] as String,
                              catalog
                                  .where((course) => course.unit == u['id'])
                                  .map((course) => course.id)
                                  .toList(),
                            ),
                        ],
                        selected: _unit,
                        enabled: !_opening,
                        onSelected: (unit) => _selectUnit(unit.id),
                      ),
                    ),
                    Expanded(child: _deck()),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_indices.length > 1)
                            _pageArrow(
                              '上一张课程卡片',
                              Icons.chevron_left,
                              _page > 0 ? _page - 1 : null,
                            ),
                          Semantics(
                            label: '当前类型第${_page + 1}节，共${_indices.length}节课程',
                            child: ExcludeSemantics(
                              child: Text(
                                '${(_page + 1).toString().padLeft(2, '0')} / ${_indices.length.toString().padLeft(2, '0')}',
                                key: const ValueKey('course-position'),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  letterSpacing: 2,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                          if (_indices.length > 1)
                            _pageArrow(
                              '下一张课程卡片',
                              Icons.chevron_right,
                              _page < _indices.length - 1 ? _page + 1 : null,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _pageArrow(String label, IconData icon, int? page) => IconButton(
    tooltip: label,
    constraints: const BoxConstraints.tightFor(width: 36, height: 32),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      foregroundColor: Colors.white70,
      disabledForegroundColor: Colors.white24,
    ),
    onPressed: page == null || _opening ? null : () => _settle(page.toDouble()),
    icon: Icon(icon, size: 22),
  );
}

/// A horizontal type strip only. No search, menu button, or secondary picker.
class CourseTypeStrip extends StatefulWidget {
  const CourseTypeStrip({
    super.key,
    // ignore: prefer_initializing_formals
    List<CourseType>? types,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    // ignore: prefer_initializing_formals
  }) : _types = types;
  final List<CourseType>? _types;
  List<CourseType> get types => _types ?? courseTypes;
  final String selected;
  final ValueChanged<CourseType> onSelected;
  final bool enabled;
  @override
  State<CourseTypeStrip> createState() => _CourseTypeStripState();
}

class _CourseTypeStripState extends State<CourseTypeStrip> {
  final _keys = <String, GlobalKey>{};
  @override
  void initState() {
    super.initState();
    _reveal();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final target = _keys[widget.selected]?.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: .5,
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
        ),
      );
    }
  });
  @override
  void didUpdateWidget(CourseTypeStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _reveal();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('course-type-strip'),
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final type in widget.types)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              selected: widget.selected == type.id,
              child: TextButton(
                key: _keys.putIfAbsent(type.id, () => GlobalKey()),
                onPressed: widget.enabled
                    ? () {
                        widget.onSelected(type);
                        _reveal();
                      }
                    : null,
                style: TextButton.styleFrom(
                  foregroundColor: widget.selected == type.id
                      ? _accent
                      : Colors.white70,
                  backgroundColor: Colors.transparent,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(
                  type.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: widget.selected == type.id
                        ? FontWeight.w700
                        : FontWeight.w500,
                    decoration: widget.selected == type.id
                        ? TextDecoration.underline
                        : TextDecoration.none,
                    decorationColor: _accent,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Poster extends StatelessWidget {
  const _Poster({required this.course, required this.colors});
  final CourseInfo course;
  final List<Color> colors;
  CourseInfo get info => course;
  bool get published => course.status == 'published';
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // A single scalable composition keeps the same poster proportions on small
      // phones, landscape devices and larger text settings without clipping.
      final designHeight = box.maxHeight / box.maxWidth * 320;
      return Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(28)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: 320,
              height: designHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -90,
                      top: 130,
                      child: Container(
                        width: 350,
                        height: 350,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: .16),
                        ),
                      ),
                    ),
                    Positioned(
                      left: -80,
                      top: 210,
                      child: Container(
                        width: 260,
                        height: 260,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .22),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      top: 24,
                      right: 24,
                      child: Row(
                        children: [
                          Text(
                            'LESSON ${info.number.isEmpty ? info.title.split(' · ').first : info.number}',
                            style: const TextStyle(
                              color: Color(0xFF34434A),
                              fontSize: 10,
                              letterSpacing: 2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 23,
                      top: 60,
                      right: 23,
                      child: FittedBox(
                        alignment: Alignment.topLeft,
                        fit: BoxFit.scaleDown,
                        child: Text(
                          info.coverTitle.isEmpty
                              ? 'Learn\n& grow.'
                              : info.coverTitle,
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 49,
                            height: .98,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -2.5,
                            color: Color(0xFF20343D),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: designHeight * .36,
                      height: designHeight * .42,
                      child: Icon(
                        published
                            ? Icons.menu_book_rounded
                            : Icons.lock_outline_rounded,
                        size: 126,
                        color: const Color(0xFF34434A),
                      ),
                    ),
                    Positioned(
                      left: 25,
                      bottom: 27,
                      right: 25,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (info.number.isNotEmpty)
                            Text(
                              '第${info.number}课 · ${published ? '已开放' : '未开放'}',
                              style: const TextStyle(
                                color: Color(0xFF34434A),
                                fontSize: 12,
                              ),
                            ),
                          Text(
                            info.title.split(' · ').last,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(
                              color: Color(0xFF20343D),
                              fontSize: 23,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (published) ...[
                            const SizedBox(height: 6),
                            Text(
                              info.example.isEmpty ? info.goal : info.example,
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                color: Color(0xFF34434A),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
