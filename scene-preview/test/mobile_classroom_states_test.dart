import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/presentation/adult_course_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_navigation.dart';
import 'package:snow_speaks/features/lesson/presentation/teaching_status_panel.dart';
import 'teaching_trial_test.dart' show TrialFixture;
import 'classroom_layout_rules_test.dart' show loadTrialFonts;

Widget stateFrame(TrialFixture f, Size size, EdgeInsets safe) {
  final l=LessonLayout(size,safe:safe,teachingTrial:true);
  return MaterialApp(home:MediaQuery(data:MediaQueryData(size:size,padding:safe),child:Scaffold(body:Stack(children:[
    Positioned.fromRect(rect:l.reading,child:AdultCoursePanel(controller:f.c)),
    Positioned(left:l.reading.left,right:l.margin+LessonLayout.controlSize(size)*2.2+12,bottom:l.navigationBottom,height:64,
      child:TeachingStatusPanel(controller:f.c)),
    Positioned(right:l.margin,bottom:l.navigationBottom,child:LessonNavigation(key:const ValueKey('navigation-controls'),controller:f.c)),
  ]))));
}

void main() {
  testWidgets('all rebuilt boards stay inside real phone content bounds with feedback transcript and navigation', (tester) async {
    await loadTrialFonts();tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
    for(final size in [const Size(832,364),const Size(844,390),const Size(1180,820),const Size(1920,1080)]) {
      tester.view.physicalSize=size;
      final safe=size.width<900?const EdgeInsets.fromLTRB(47,0,47,21):EdgeInsets.zero;
      final layout=LessonLayout(size,safe:safe,teachingTrial:true);
      for(final id in ['N26-U001-L04','N26-U039-L04','N26-U078-L07']) {
        final f=TrialFixture(id);await f.c.initialize();f.c.courseMode=true;
        for(var i=0;i<f.c.steps.length;i++) {
          f.c.coursePosition=i;f.c.prepareStage();if(f.c.currentCard['summary']==true)continue;
          for(final after in [false,if(f.c.currentCard['afterBoard']!=null)true]) {
            if(after)f.c.board=List.of(f.c.currentCard['afterBoard']);
            for(final state in ['listening','waiting','processing','unclear','rest','paused',if(f.c.hasSpeechTarget)'repair']) {
              f.c.repair=state=='repair'?{'original':f.c.fullPrompt,'word':f.lesson['words'][0]['word'],'target':f.lesson['words'][0]['word']}:null;
              f.c.playing=state=='listening';f.c.coursePaused=state=='paused';f.c.automaticReading=true;
              f.c.automaticState=(state=='unclear'||state=='repair')?'waiting':state;
              f.c.automaticFeedback=state=='unclear'?'这次的说法暂时还不能可靠确认，不算读错。可以先参考完整提示再说一次，或用箭头继续。':'';
              f.c.liveTranscript=state=='listening'?'':'We made a commitment to send the report on Friday. This deliberately long transcript must not reach the arrows.';
              await tester.pumpWidget(stateFrame(f,size,safe));await tester.pump(const Duration(milliseconds:200));
              final reason='$id ${f.c.currentCard['id']} $size $state after=$after';
              expect(tester.takeException(),isNull,reason:reason);
              final board=tester.getRect(find.byKey(ValueKey('trial-board-${f.c.currentCard['id']}')));
              final status=tester.getRect(find.byKey(const ValueKey('teaching-status-lane')));
              final nav=tester.getRect(find.byKey(const ValueKey('navigation-controls')));
              expect(board.bottom,lessThanOrEqualTo(layout.reading.bottom+.1),reason:reason);
              expect(board.left,greaterThanOrEqualTo(layout.reading.left-.1),reason:reason);
              expect(board.right,lessThanOrEqualTo(layout.reading.right+.1),reason:reason);
              expect(status.overlaps(nav),false,reason:reason);
              expect(status.top,greaterThanOrEqualTo(layout.reading.bottom-.1),reason:reason);
              expect(status.bottom,lessThanOrEqualTo(size.height-safe.bottom),reason:reason);
              expect(find.byType(Scrollable),findsNothing,reason:reason);
              expect(find.byKey(const ValueKey('teaching-next-instruction')),findsNothing,reason:reason);
              expect(find.byKey(const ValueKey('teaching-evaluation-feedback')),state=='unclear'||state=='repair'?findsOneWidget:findsNothing,reason:reason);
            }
          }
        }
        await tester.pumpWidget(const SizedBox());f.close();
      }
    }
  });
}
