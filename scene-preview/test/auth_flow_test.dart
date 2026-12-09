import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';

void main() {
  test(
    'account progress and nicknames do not read another learner or guest storage',
    () async {
      SharedPreferences.setMockInitialValues({
        'formal723-local-history-reset': true,
        'learner-nickname-v1': 'Guest',
        'vocabulary-exposure-v1': jsonEncode({
          'seen': ['apple'],
          'new': [],
          'inCourse': false,
        }),
      });
      final account = LessonController(accountId: 'a', accountNickname: '莉莉');
      await account.loadCourseProgress();
      expect(account.nickname, '莉莉');
      expect(account.vocabulary.seen, isEmpty);
      final guest = LessonController();
      await guest.loadCourseProgress();
      expect(guest.nickname, 'Guest');
      expect(guest.vocabulary.seen, {'apple'});
      account.dispose();
      guest.dispose();
    },
  );
}
