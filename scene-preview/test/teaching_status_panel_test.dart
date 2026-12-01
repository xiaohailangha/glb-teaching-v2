import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/presentation/teaching_status_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/live_speech_caption.dart';
import 'teaching_trial_test.dart' show TrialFixture;

void main() {
  testWidgets('normal classroom states do not add permanent operating instructions', (tester) async {
    final f=TrialFixture('N26-U078-L07');await f.c.initialize();f.c.courseMode=true;
    f.c.coursePosition=f.c.steps.indexWhere((s)=>s['answers'].isNotEmpty && s['reviewTarget']!=true);f.c.prepareStage();
    for(final state in ['listening','waiting','processing','rest','success','paused']) {
      f.c.playing=state=='listening';f.c.coursePaused=state=='paused';f.c.automaticState=state;
      f.c.automaticFeedback='';f.c.liveTranscript='';
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:240,height:64,child:TeachingStatusPanel(controller:f.c)))));
      expect(find.byKey(const ValueKey('teaching-next-instruction')),findsNothing);
      expect(find.byKey(const ValueKey('teaching-evaluation-feedback')),findsNothing,reason:state);
      expect(find.byKey(const ValueKey('trial-live-caption')),findsNothing,reason:state);
      expect(tester.takeException(),isNull,reason:state);
    }
    await tester.pumpWidget(const SizedBox());f.close();
  });
  testWidgets('actual transcript and necessary evaluation stay bounded without navigation commands', (tester) async {
    final f=TrialFixture('N26-U078-L07');await f.c.initialize();f.c.courseMode=true;
    f.c.coursePosition=f.c.steps.indexWhere((s)=>s['id']=='H604');f.c.prepareStage();
    Widget frame()=>MaterialApp(home:Scaffold(body:SizedBox(width:240,height:64,child:TeachingStatusPanel(controller:f.c))));
    f.c.playing=false;f.c.automaticReading=true;f.c.automaticState='waiting';
    f.c.liveTranscript='We made a commitment to send the report on Friday. This long real transcript uses two lines.';
    f.c.automaticFeedback='这次说法暂时不能可靠确认，不算读错。';
    await tester.pumpWidget(frame());await tester.pump(const Duration(milliseconds:180));
    expect(find.text('这次表达尚未确认。'),findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('teaching-evaluation-feedback'))).maxLines,1);
    expect(tester.widget<LiveSpeechCaption>(find.byKey(const ValueKey('trial-live-caption'))).maxLines,2);
    final caret=find.byKey(const ValueKey('live-caption-caret'));
    final lane=tester.getRect(find.byKey(const ValueKey('teaching-status-lane')));
    expect(tester.getRect(caret).bottom,lessThanOrEqualTo(lane.bottom));
    expect(tester.getRect(caret).right,lessThanOrEqualTo(lane.right));
    f.c.automaticState='error';f.c.automaticFeedback='这次请求未完成，不算读错。';await tester.pumpWidget(frame());
    expect(find.text('本次语音请求未完成。'),findsOneWidget);
    expect(find.byKey(const ValueKey('teaching-next-instruction')),findsNothing);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());f.close();
  });
}
