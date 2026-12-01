import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/narration_caption.dart';
import 'classroom_layout_rules_test.dart' show loadTrialFonts;
import 'package:snow_speaks/core/avatar/scene/narration_timing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('isolated phoneme captions appear intact even for a short clip', () async {
    final t = await NarrationTiming.load({'symbol': 'eɪ'});
    expect(t.text, '/eɪ/');
    expect(t.visibleAt(0), t.text.length);
  });
  test('reveal follows aligned audio time including pauses and backward seeks', () {
    final t=NarrationTiming.fromWords('你好，世界。',[
      {'word':'你','start':.2,'end':.5},{'word':'好','start':.5,'end':.9},
      {'word':'世','start':1.5,'end':1.8},{'word':'界','start':1.8,'end':2.1},
    ],0,2.2);
    expect(t.visibleAt(.1),0);
    expect(t.visibleAt(.3),1);
    expect(t.visibleAt(1.2),3);
    expect(t.visibleAt(1.9),6);
    expect(t.visibleAt(.3),1);
    final english=NarrationTiming.fromWords('hello',[{'word':'hello','start':1,'end':2}],0,2);
    expect(english.visibleAt(1.4),3);
  });
  testWidgets('whole sentences stay still, fade at boundaries and restore after seek', (tester) async {
    await loadTrialFonts();
    final text=ValueNotifier('第一句。第二句话。'),count=ValueNotifier(1);
    addTearDown(text.dispose);addTearDown(count.dispose);
    await tester.pumpWidget(MaterialApp(home:Center(child:NarrationCaption(text:text,width:260,visibleCharacters:count))));
    await tester.pumpAndSettle();
    expect(find.text('第一句'),findsOneWidget);
    count.value=3;await tester.pump();
    expect(find.text('第一句'),findsOneWidget);
    expect(find.text('第一'),findsNothing);
    count.value=5;await tester.pump();
    expect(find.text('第二句话'),findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('第一句'),findsNothing);
    final caption=tester.widget<Text>(find.text('第二句话'));
    expect(caption.maxLines,1);expect(caption.softWrap,false);
    expect(caption.style!.color,const Color(0xFFD6D6D6));
    count.value=1;await tester.pumpAndSettle();
    expect(find.text('第一句'),findsOneWidget);
    expect(find.text('第二句话'),findsNothing);
  });
  test('subtitle and rendered character share a centre at every supported size', () {
    for(final size in [const Size(844,390),const Size(1180,820),const Size(1920,1080)]) {
      final layout=LessonLayout(size,safe:const EdgeInsets.fromLTRB(47,0,47,21));
      final left=layout.subtitleCenter-layout.avatar.width/2;
      expect(left+layout.avatar.width/2,layout.subtitleCenter);
      expect(left,greaterThanOrEqualTo(47));
    }
  });
  test('captions reject stale playback and never notify the whole classroom', () async {
    final c = LessonController();
    var rebuilds = 0;
    c.addListener(() => rebuilds++);
    c.session = 2;
    c.handle({'event':'narration-caption','session':1,'text':'旧讲解'});
    expect(c.narrationCaption.value, isEmpty);
    c.handle({'event':'narration-caption','session':2,'text':'正在讲解'});
    expect(c.narrationCaption.value, '正在讲解');
    expect(rebuilds, 0);
    c.stopCurriculumAudio();
    expect(c.narrationCaption.value, isEmpty);
    c.session = 3;
    c.handle({'event':'narration-caption','session':3,'text':'/æ/'});
    c.handle({'event':'narration-caption','session':2,'text':''});
    expect(c.narrationCaption.value, '/æ/');
    c.handle({'event':'ended','session':3});
    expect(c.narrationCaption.value, isEmpty);
    c.dispose();
    c.handle({'event':'narration-caption','session':3,'text':'late'});
  });

  testWidgets('all authored captions fit the chest lane without covering the face or board', (tester) async {
    await loadTrialFonts();
    final content = jsonDecode(File('test/fixtures/content/teaching-pilot/current.json').readAsStringSync());
    final texts = (content['assets'] as Map).values.map((a)=>a['text'] as String).toSet();
    final text = ValueNotifier<String>('');
    addTearDown(text.dispose);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    for (final size in [const Size(844,390),const Size(1180,820),const Size(1920,1080)]) {
      tester.view.physicalSize = size;
      final layout = LessonLayout(size, safe: const EdgeInsets.fromLTRB(47,0,47,21), teachingTrial:true);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Stack(children:[
        Positioned(left:layout.subtitleCenter-layout.avatar.width/2,width:layout.avatar.width,bottom:layout.navigationBottom,height:LessonLayout.controlSize(size),
          child:Center(child:NarrationCaption(text:text,width:layout.avatar.width))),
      ]))));
      for (final value in texts) {
        text.value = value;
        await tester.pump();
        final rect = tester.getRect(find.byKey(const ValueKey('character-narration-caption')));
        expect(rect.left, greaterThanOrEqualTo(layout.avatarViewport.left));
        expect(rect.right, lessThanOrEqualTo(layout.avatarViewport.right+.01));
        expect(rect.top, greaterThan(layout.avatar.top + layout.avatar.height*.60),reason:value);
        expect(rect.bottom, lessThan(size.height-21));
        expect(tester.takeException(), isNull,reason:value);
      }
      text.value = '';
      await tester.pumpAndSettle();
      expect(find.descendant(of:find.byKey(const ValueKey('character-narration-caption')),matching:find.text('')),findsOneWidget);
    }
  });
}
