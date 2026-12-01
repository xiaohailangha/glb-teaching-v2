import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/leo_classroom_address.dart';

void main() {
  test('nickname can return at a new moment after the cooldown', () {
    var now = Duration.zero;
    final leo = LeoClassroomAddress(elapsed: () => now);

    expect(leo.canAddress(null, 'one', LeoMoment.opening), isFalse);
    expect(leo.canAddress('   ', 'one', LeoMoment.opening), isFalse);
    expect(leo.canAddress('莉莉', 'one', LeoMoment.opening), isTrue);
    expect(leo.canAddress('莉莉', 'one', LeoMoment.opening), isTrue);
    expect(leo.markAddressed('莉莉', 'one', LeoMoment.opening), isTrue);
    now += const Duration(seconds: 74);
    expect(leo.canAddress('莉莉', 'one', LeoMoment.progress), isFalse);
    now += const Duration(seconds: 1);
    expect(leo.canAddress('莉莉', 'two', LeoMoment.opening), isFalse);
    expect(leo.markAddressed('莉莉', 'one', LeoMoment.progress), isTrue);
    now += const Duration(seconds: 75);
    expect(leo.canAddress('莉莉', 'one', LeoMoment.closing), isFalse);
    expect(leo.markAddressed('莉莉', 'two', LeoMoment.encouragement), isTrue);
    now += const Duration(seconds: 75);
    expect(leo.canAddress('莉莉', 'two', LeoMoment.encouragement), isFalse);
    expect(leo.markAddressed('莉莉', 'two', LeoMoment.closing), isTrue);
  });
}
