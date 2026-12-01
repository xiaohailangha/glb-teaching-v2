import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'teaching_trial_test.dart' show TrialFixture, content;

void main() {
  test('rebuilt teaching chains deliver successful feedback and reach their own summaries', () async {
    for(final id in ['N26-U001-L04','N26-U039-L04','N26-U078-L07']) {
      final f=TrialFixture(id);await f.c.initialize();
      expect(f.lesson['designVersion'],id=='N26-U001-L04'?'fruit-dialogue-20261118-v1':'quality-rebuild-20261113-v2');
      f.c.playCourse();await f.settle();
      for(var i=0;i<80 && f.c.currentCard['summary']!=true;i++) {
        if(f.c.hasSpeechTarget) {await f.c.acceptUtterance(Uint8List(100));}
        else if(f.c.automaticState=='rest') {f.c.navigateCourse(1);}
        await f.settle();
      }
      expect(f.c.currentCard['summary'],true,reason:id);
      final passed=f.saves.where((x)=>x['outcome']=='passed').map((x)=>x['step']).toSet();
      expect(passed,isNotEmpty);
      final played=f.avatar.played.map((x)=>x['text']).toList();
      for(final s in (f.lesson['steps'] as List).where((s)=>passed.contains(s['id']))) {
        for(final audio in s['afterAudio'] as List) {
          expect(played,contains(content['assets'][audio]['text']),reason:'${s['id']} success teaching must play');
        }
      }
      f.close();
    }
  });
  test('skipping rebuilt practice does not claim the learner succeeded', () async {
    final f=TrialFixture('N26-U001-L04');await f.c.initialize();
    await f.stage('F402');await f.settle();final marker=f.avatar.played.length;
    f.c.navigateCourse(1);await f.settle();
    final choice=(f.lesson['steps'] as List).firstWhere((s)=>s['id']=='F402');
    for(final branch in choice['responseBranches']) {
      expect(f.avatar.played.skip(marker).map((x)=>x['text']),isNot(contains(branch['afterScript'][0]['text'])));
    }
    expect(f.saves.any((x)=>x['step']=='F402'&&x['outcome']=='skipped'),true);
    f.close();
  });
}
