import 'dart:async';

import 'package:snow_speaks/core/avatar/scene/automatic_reader.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';

class Avatar extends LessonController {
  Avatar() {
    ready = true;
  }

  Completer<void>? audio;
  double audioPosition = 0;

  @override
  double get curriculumAudioSeconds => audioPosition;

  final played = <Map<String, dynamic>>[];

  @override
  Future<void> playCurriculumAudio(Map<String, dynamic> value) async {
    played.add(Map<String, dynamic>.from(value));
    await audio?.future;
  }
}

class Reader extends AutomaticReader {
  Reader()
    : super((path) => Uri.parse('https://example.test/$path'), (_, _) {}, (_, _) {});

  @override
  Future<void> start() async {
    enabled = true;
  }

  @override
  Future<void> stop() async {
    enabled = false;
  }
}
