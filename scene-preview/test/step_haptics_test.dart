import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';
import 'package:snow_speaks/features/lesson/application/step_haptics.dart';

void main() {
  testWidgets('native impacts are paired only when the cue stays active', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call.arguments as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final haptics = createStepHaptics();
    unawaited(haptics.play(StepEffect.pass));
    await tester.pump();
    expect(calls, ['HapticFeedbackType.lightImpact']);
    unawaited(haptics.play(StepEffect.softRetry));
    await tester.pump();
    expect(calls, hasLength(1));
    unawaited(haptics.play(StepEffect.celebrate));
    await tester.pump();
    expect(calls.last, 'HapticFeedbackType.mediumImpact');
    haptics.cancel();
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, hasLength(2));
    unawaited(haptics.play(StepEffect.complete));
    await tester.pump();
    expect(calls.last, 'HapticFeedbackType.lightImpact');
    await tester.pump(const Duration(milliseconds: 85));
    expect(calls.last, 'HapticFeedbackType.mediumImpact');
    var micCueDone = false;
    unawaited(haptics.play(StepEffect.micReady).then((_) => micCueDone = true));
    await tester.pump();
    expect(calls.last, 'HapticFeedbackType.selectionClick');
    expect(micCueDone, false);
    await tester.pump(const Duration(milliseconds: 60));
    expect(micCueDone, true);
  });
}
