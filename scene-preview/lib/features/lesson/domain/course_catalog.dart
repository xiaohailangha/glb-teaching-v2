class CourseInfo {
  const CourseInfo(
    this.id,
    this.asset,
    this.title,
    this.goal, {
    this.category = '',
    this.coverTitle = '',
    this.example = '',
    this.reviewWords = const [],
    this.unit = '',
    this.number = '',
    this.status = 'published',
    this.planIndex = 0,
  });
  final String id, asset, title, goal, category, coverTitle, example;
  final List<String> reviewWords;
  final String unit, number, status;
  final int planIndex;
  int? get numberValue => int.tryParse(number);
}

/// The official catalogue lists pending courses as well as playable courses.
class FormalDirectory {
  FormalDirectory(Map<String, dynamic> data)
    : categories = [
        for (final category in data['categories'] as List)
          (category['title'] ?? category['name']) as String,
      ],
      units = [
        for (final unit in data['units'] as List)
          Map<String, dynamic>.from(unit as Map),
      ],
      courses = [
        for (final c in data['courses'] as List)
          CourseInfo(
            c['id'] as String,
            c['plan'] as String? ?? '',
            c['title'] as String,
            c['goal'] as String,
            category: c['category'] as String,
            unit: c['unit'] as String,
            number: ((c['number'] ?? c['order']) as int).toString().padLeft(
              3,
              '0',
            ),
            status: c['status'] as String,
            planIndex: c['planIndex'] as int? ?? 0,
            coverTitle: c['title'] as String,
            example: c['status'] == 'published' ? '开始学习' : '课程制作中',
          ),
      ] {
    if (courses.isEmpty ||
        courses.map((course) => course.id).toSet().length != courses.length ||
        courses.any(
          (course) => course.status == 'published' && course.asset.isEmpty,
        )) {
      throw const FormatException('正式课程目录无效');
    }
  }
  final List<String> categories;
  final List<Map<String, dynamic>> units;
  final List<CourseInfo> courses;
}

final List<CourseInfo> courseCatalog = [];

/// Types group lessons directly; there is no chapter level in the picker.
class CourseType {
  const CourseType(this.id, this.title, this.courseIds);
  final String id, title;
  final List<String> courseIds;
}

final List<CourseType> courseTypes = [];

void installCourseCatalog(Map<String, dynamic> catalog) {
  final rows = (catalog['courses'] as List)
      .where((c) => c['status'] == 'published')
      .toList();
  final next = rows
      .map(
        (c) => CourseInfo(
          c['id'] as String,
          c['asset'] as String,
          c['title'] as String,
          c['goal'] as String,
          reviewWords: (c['stages'] as List? ?? [])
              .expand(
                (s) => RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?")
                    .allMatches(
                      (s['speechText'] ?? s['display'] ?? '') as String,
                    )
                    .map((m) => m[0]!.toLowerCase()),
              )
              .toSet()
              .toList(),
          category: c['category'] as String? ?? '',
          coverTitle: c['coverTitle'] as String? ?? '',
          example: c['example'] as String? ?? '',
        ),
      )
      .toList();
  if (next.isEmpty || next.map((c) => c.id).toSet().length != next.length) {
    throw const FormatException('课程目录无效');
  }
  final ids = next.map((c) => c.id).toSet();
  final types = (catalog['types'] as List? ?? [])
      .map(
        (t) => CourseType(
          t['id'] as String,
          t['title'] as String,
          (t['courseIds'] as List).cast<String>().where(ids.contains).toList(),
        ),
      )
      .where((t) => t.courseIds.isNotEmpty)
      .toList();
  final grouped = types.expand((t) => t.courseIds).toSet();
  final remaining = ids.difference(grouped).toList();
  if (remaining.isNotEmpty) types.add(CourseType('more', '更多课程', remaining));
  courseCatalog
    ..clear()
    ..addAll(next);
  courseTypes
    ..clear()
    ..addAll(types);
}
