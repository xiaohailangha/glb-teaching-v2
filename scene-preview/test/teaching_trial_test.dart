import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/core/avatar/scene/automatic_reader.dart';
import 'package:snow_speaks/features/lesson/application/teaching_trial_controller.dart';

import 'package:snow_speaks/core/avatar/scene/speech_client.dart';
import 'support/classroom_doubles.dart' show Reader, Avatar;

final content = jsonDecode(
  File('test/fixtures/content/teaching-pilot/current.json').readAsStringSync(),
) as Map<String, dynamic>;

class TrialFixture {
  TrialFixture(this.id);
  final String id;
  int answers = 0;
  Completer<void>? saveGate, oralGate;
  Completer<void>? audioGate;
  String? delayedAudio;
  final saves = <Map<String, dynamic>>[],
      routes = <String>[],
      flowEvidence = <Map<String, dynamic>>[],
      responses = <Map<String, dynamic>>[];
  Map<String, dynamic> get lesson => Map<String, dynamic>.from(
    (content['lessons'] as List).firstWhere((l) => l['id'] == id),
  );
  late final api = AuthApi(
    origin: Uri.parse('https://example.test'),
    client: MockClient((r) async {
      final route = r.url.path.split('/').last;
      routes.add(route);
      final d = r.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(r.body) as Map<String, dynamic>;
      Object result;
      if (route == 'course') {
        result = {
          ...lesson,
          'revision': content['revision'],
          'words': lesson['words'] ?? jsonDecode(
            File('test/fixtures/trial-vocabulary.json').readAsStringSync(),
          )[id],
          'flowEvidence': flowEvidence,
          'visits': [],
          'englishIds': lesson['englishIds'] ?? content['englishIds'],
        };
      } else if (route == 'summary') {
        result = {
          'counts': {'follow': answers, 'supported': 0, 'transfer': 0},
          'review': [],
          'audio': [],
        };
      } else if (route == 'audio') {
        if (r.url.queryParameters['id'] == delayedAudio) await audioGate?.future;
        result = {'asset': content['assets'][r.url.queryParameters['id']]};
      } else if (route == 'progress') {
        await saveGate?.future;
        saves.add(d);
        result = {'ok': true};
      } else if (route == 'phoneme') {
        result = {
          'asset': content['assets'].values.firstWhere(
            (a) => a['language'] == 'en',
          ),
        };
      } else if (route == 'oral') {
        answers++;
        await oralGate?.future;
        final step = (lesson['steps'] as List).firstWhere(
          (s) => s['id'] == d['step'],
        );
        result = responses.isNotEmpty
            ? responses.removeAt(0)
            : {
                'status': 'passed',
                'attempt': d['attempt'],
                'heard': d['reference'],
                for (final branch in step['responseBranches'] ?? const [])
                  if ((branch['answers'] as List).contains(d['reference']))
                    'responseBranch': branch['id'],
                'evidenceLevel': step['transfer'] == true
                    ? 'transfer'
                    : (step['models'] as List).isEmpty
                    ? 'supported-expression'
                    : 'followed-model',
                'wordFeedback': [
                  for (final w in RegExp(
                    r'[a-z]+',
                  ).allMatches((d['reference'] as String).toLowerCase()))
                    {'word': w[0], 'status': 'good'},
                ],
              };
      } else {
        throw StateError('Unexpected route $route');
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode(result)),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  late final avatar = Avatar();
  late final c = TeachingTrialController(
    api: api,
    avatar: avatar,
    id: id,
    onSelect: (_) async {},
    readerFactory: (_) => Reader(),
    feedbackDelay: Duration.zero,
    narrationGap: Duration.zero,
  );
  Future<void> settle() async {
    for (var i = 0; i < 1000; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      if (!c.playing && !c.answering) {
        await Future<void>.delayed(const Duration(milliseconds: 3));
        if (!c.playing && !c.answering) return;
      }
    }
  }

  Future<void> stage(String id) async {
    c.coursePosition = c.steps.indexWhere((s) => s['id'] == id);
    c.courseMode = true;
    c.coursePaused = false;
    if (!c.reader.enabled) await c.reader.start();
    await c.enter();
  }

  void close() {
    c.dispose();
    avatar.dispose();
    api.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('disposing during audio verification cannot repopulate the cache', () async {
    final client = SpeechClient();
    final a = Map<String,dynamic>.from((content['assets'] as Map).values.firstWhere((x)=>x['language']=='en'));
    final bytes = File('test/fixtures/content/teaching-pilot/${a['file']}').readAsBytesSync();
    final pending = client.prepareVerified({...a,'kind':'teaching-pilot','expectedRevision':content['revision'],'revision':content['revision'],'inlineAudio':base64Encode(bytes)});
    final rejected = expectLater(pending, throwsStateError);
    await client.dispose();
    await rejected;
    expect(client.cache, isEmpty);
  });
  test('warm verified audio reuses bytes but rejects changed payload under the same hash', () async {
    final client=SpeechClient();
    final a=Map<String,dynamic>.from((content['assets'] as Map).values.firstWhere((x)=>x['language']=='en'));
    final bytes=File('test/fixtures/content/teaching-pilot/${a['file']}').readAsBytesSync();
    final item={...a,'kind':'teaching-pilot','expectedRevision':content['revision'],'revision':content['revision'],'inlineAudio':base64Encode(bytes)};
    final first=await client.prepareVerified(item),second=await client.prepareVerified({...item});
    expect(identical(first.bytes,second.bytes),true);
    final changed=Uint8List.fromList(bytes);changed[changed.length-1]^=1;
    await expectLater(client.prepareVerified({...item,'inlineAudio':base64Encode(changed)}),throwsStateError);
  });
  test('background pause resumes exact audio position and repeated inactive events do not reset it', () async {
    final f=TrialFixture('N26-U084-L01');await f.c.initialize();
    final gate=Completer<void>();f.avatar.audio=gate;
    final original=f.stage('B05');await Future<void>.delayed(const Duration(milliseconds:10));
    f.avatar.audioPosition=2.75;f.c.pauseCourse();f.avatar.audioPosition=0;f.c.pauseCourse();
    f.c.playCourse();await Future<void>.delayed(const Duration(milliseconds:10));
    expect(f.avatar.played.last['startSeconds'],2.75);
    gate.complete();await original;await f.settle();f.close();
  });
  test('background return while waiting or viewing vocabulary never replays narration', () async {
    final f=TrialFixture('N26-U084-L01');await f.c.initialize();await f.stage('B05');await f.settle();
    var count=f.avatar.played.length;f.c.pauseCourse();f.c.playCourse();await f.settle();
    expect(f.avatar.played.length,count);expect(f.c.automaticState,'waiting');
    await f.stage('B21');await f.settle();f.c.navigateCourse(1);count=f.avatar.played.length;
    f.c.pauseCourse();f.c.playCourse();await f.settle();expect(f.avatar.played.length,count);expect(f.c.reviewPage,1);f.close();
  });
  test('summary loads even when its narration is immediately skipped for vocabulary', () async {
    final f=TrialFixture('N26-U057-L06');await f.c.initialize();
    f.c.coursePosition=f.c.steps.length-2;f.c.prepareStage();
    f.avatar.audio=Completer<void>();f.c.navigateCourse(1);
    f.c.navigateCourse(1);await Future<void>.delayed(const Duration(milliseconds:20));
    expect(f.c.reviewPage,1);expect(f.c.learningSummary,isNotEmpty);
    f.avatar.audio!.complete();await f.settle();expect(f.c.reviewPage,1);f.close();
  });
  test('arrows immediately reach adjacent pages regardless of conditions and backward listening pages stay', () async {
    for (final lesson in content['lessons'] as List) {
      final f=TrialFixture(lesson['id']); await f.c.initialize();
      for (var index=f.c.steps.length-1; index>0; index--) {
        final prior=index-1;
        f.c.coursePosition=index;f.c.prepareStage();
        f.c.navigateCourse(-1);await f.settle();
        expect(f.c.coursePosition,prior,reason:'${lesson['id']} from $index');
        await Future<void>.delayed(const Duration(milliseconds:5));
        expect(f.c.coursePosition,prior,reason:'backward must not bounce forward');
        final gate=Completer<void>();f.avatar.audio=gate;
        f.c.navigateCourse(1);
        expect(f.c.coursePosition,index,reason:'forward must not skip conditional pages');
        await Future<void>.delayed(const Duration(milliseconds:5));
        expect(f.c.coursePosition,index,reason:'the adjacent page must actually play before continuing');
        f.c.pauseCourse();gate.complete();f.avatar.audio=null;await f.settle();
      }
      f.close();
    }
  });
  test('progress includes every vocabulary page and reverses by the same increment', () async {
    for(final lesson in content['lessons'] as List){
      final f=TrialFixture(lesson['id']);await f.c.initialize();
      f.c.configureReviewPageSize(2);
      final route=f.c.steps;
      final increment=1/(route.length+f.c.reviewPageCount-2);
      final seen=<double>[];
      for(final stage in route){f.c.coursePosition=f.c.steps.indexOf(stage);f.c.prepareStage();seen.add(f.c.courseProgress);}
      for(var page=1;page<f.c.reviewPageCount;page++){f.c.navigateCourse(1);seen.add(f.c.courseProgress);}
      expect(seen.first,0);expect(seen.last,1);
      for(var i=1;i<seen.length;i++)expect(seen[i]-seen[i-1],closeTo(increment,1e-9));
      while(f.c.reviewPage>0){final before=f.c.courseProgress;f.c.navigateCourse(-1);expect(before-f.c.courseProgress,closeTo(increment,1e-9));}
      f.c.navigateCourse(-1);await f.settle();expect(f.c.courseProgress,closeTo(seen[route.length-2],1e-9));
      f.close();
    }
  });
  test('rich courses complete rests, optional words, extensions and conditional use', () async {
    for (final id in ['N26-U057-L06','N26-U071-L03','N26-U084-L08']) {
      final f=TrialFixture(id); await f.c.initialize();
      f.c.wordEvidence.add('not'); // supplied prerequisite, not fabricated production progress
      f.c.playCourse(); await f.settle();
      for(var i=0;i<60 && f.c.currentCard['summary']!=true;i++) {
        if(f.c.hasSpeechTarget) {await f.c.acceptUtterance(Uint8List(100));}
        else if(f.c.automaticState=='rest') {f.c.navigateCourse(1);}
        await f.settle();
      }
      expect(f.c.currentCard['summary'],true,reason:id);
      final passed=f.saves.where((s)=>s['outcome']=='passed').map((s)=>s['step']).toList();
      final expected=f.c.steps.where((s)=>(s['answers'] as List).isNotEmpty && s['reviewTarget']!=true).map((s)=>s['id']).toList();
      expect(passed,expected,reason:id);
      expect(f.c.review,isEmpty);
      f.close();
    }
  });
  test('known words retain explanation without a redundant speaking prompt', () async {
    final f=TrialFixture('N26-U057-L06');await f.c.initialize();f.c.wordEvidence.add('postpone');
    await f.stage('S102');await f.settle();
    final all=f.avatar.played.map((x)=>x['text']).toList();
    expect(all,contains('postpone the meeting'));
    expect(all, isNot(contains('这次只说表示推迟的这个词。')));
    expect(f.saves.any((x)=>x['step']=='S102'&&x['outcome']=='heard'),true);
    expect(f.saves.any((x)=>x['step']=='S102'&&x['outcome']=='passed'),false);
    expect(f.c.currentCard['id'],'S103');f.close();
  });
  test('arrows immediately skip optional practice and interrupt pending page audio', () async {
    final f=TrialFixture('N26-U084-L08');await f.c.initialize();await f.stage('C108');await f.settle();
    f.c.navigateCourse(1);await f.settle();
    expect(f.avatar.played.where((x)=>x['text']=='There has been a misunderstanding.').length,0);
    expect(f.saves.any((x)=>x['step']=='C108'&&x['outcome']=='skipped'),true);
    expect(f.c.currentCard['id'],'C109');
    await f.stage('C108');await f.settle();final before=f.avatar.played.length;
    f.avatar.audio=Completer<void>();f.c.navigateCourse(1);await Future<void>.delayed(const Duration(milliseconds:10));f.c.navigateCourse(1);
    expect(f.c.currentCard['id'],'C110');
    f.avatar.audio!.complete();await f.settle();
    expect(f.avatar.played.skip(before).where((x)=>x['text']=='There has been a misunderstanding.'),isEmpty);f.close();
  });
  test('configured alternative success conditions require words and one successful path', () async {
    final f=TrialFixture('N26-U071-L03');await f.c.initialize();
    final cond=f.c.steps.firstWhere((s)=>s['id']=='T116')['condition'] as Map;
    f.c.firstPass.addAll(['T103','T114']);expect(f.c.conditionNeeded(cond),false);
    f.c.wordEvidence.addAll(['lower','cost','slower','delivery','partly']);expect(f.c.conditionNeeded(cond),true);
    f.c.firstPass.remove('T114');expect(f.c.conditionNeeded(cond),false);
    f.c.firstPass.add('T115');expect(f.c.conditionNeeded(cond),true);f.close();
  });
  test('redesigned request keeps both choices and all three courses advance through new tasks', () async {
    for (final id in ['N26-U003-L03','N26-U004-L04','N26-U005-L03']) {
      final f = TrialFixture(id);
      await f.c.initialize();
      f.c.playCourse();
      await f.settle();
      for (var i=0;i<30 && f.c.currentCard['summary'] != true;i++) {
        if (f.c.hasSpeechTarget) await f.c.acceptUtterance(Uint8List(100));
        await f.settle();
      }
      expect(f.c.currentCard['summary'],true,reason:id);
      expect(f.saves.where((s)=>s['outcome']=='passed').length,id=='N26-U003-L03'?2:3);
      if (id=='N26-U004-L04') {
        await f.stage('R21');
        expect(jsonEncode(f.c.board),contains('Can you help, please?'));
        expect(jsonEncode(f.c.board),contains('Can you help?'));
      }
      f.close();
    }
  });
  test('all new experiment recordings pass the real playback integrity and timing gate', () async {
    final client = SpeechClient();
    final assets = (content['assets'] as Map).values.where((a) => (a['id'] as String).startsWith('redesign-20261112-'));
    expect(assets.length, 52);
    for (final a in assets) {
      final bytes = File('test/fixtures/content/teaching-pilot/${a['file']}').readAsBytesSync();
      final clip = await client.prepareVerified({...Map<String, dynamic>.from(a), 'kind':'teaching-pilot', 'expectedRevision':content['revision'], 'revision':content['revision'], 'inlineAudio':base64Encode(bytes)});
      expect(clip.bytes, bytes, reason:a['text']);
      expect(clip.cues, isNotEmpty, reason:a['text']);
    }
  });
  test('all complex course recordings pass the real playback integrity and timing gate', () async {
    final client = SpeechClient();
    final assets = (content['assets'] as Map).values.where((a) => (a['id'] as String).startsWith('complex-20261112-'));
    expect(assets.length, 175);
    for (final a in assets) {
      final bytes = File('test/fixtures/content/teaching-pilot/${a['file']}').readAsBytesSync();
      final clip = await client.prepareVerified({...Map<String, dynamic>.from(a), 'kind':'teaching-pilot', 'expectedRevision':content['revision'], 'revision':content['revision'], 'inlineAudio':base64Encode(bytes)});
      expect(clip.bytes, bytes, reason:a['text']);
      expect(clip.cues, isNotEmpty, reason:a['text']);
    }
  });
  test('rich recordings pass playback integrity, timing and quality gates', () async {
    final client = SpeechClient();
    final assets = (content['assets'] as Map).values.where((a) => (a['id'] as String).startsWith('rich-20261112-'));
    expect(assets.length, greaterThan(250));
    for (final a in assets) {
      final bytes = File('test/fixtures/content/teaching-pilot/${a['file']}').readAsBytesSync();
      final clip = await client.prepareVerified({...Map<String, dynamic>.from(a), 'kind':'teaching-pilot', 'expectedRevision':content['revision'], 'revision':content['revision'], 'inlineAudio':base64Encode(bytes)});
      expect(clip.bytes, bytes, reason:a['text']);
      expect(clip.cues, isNotEmpty, reason:a['text']);
      expect(a['quality']['accuracy'],greaterThanOrEqualTo(90));
      expect(a['quality']['completion'],greaterThanOrEqualTo(.98));
    }
  });
  test('rich review prioritises unresolved meaning and preserves its full board', () async {
    final f=TrialFixture('N26-U057-L06');await f.c.initialize();
    f.c.recordEvidence({'status':'repair','type':'pronunciation','word':'postpone'},step:'S103');
    f.c.recordEvidence({'status':'repair','type':'meaning','word':'remind'},step:'S117');
    await f.stage('S119');
    expect(f.c.selectedReviewSource,'S117');
    expect(f.c.board, f.c.steps.firstWhere((s)=>s['id']=='S117')['board']);
    expect(f.c.review.keys,containsAll(['S103','S117']));
    f.close();
  });
  test('real verified speech accepts this revision and rejects retired or tampered assets',() async {
    final client=SpeechClient();
    for(final lang in ['zh','en']){
      final a=Map<String,dynamic>.from((content['assets'] as Map).values.firstWhere((a)=>a['language']==lang));
      final bytes=File('test/fixtures/content/teaching-pilot/${a['file']}').readAsBytesSync();
      final item={...a,'kind':'teaching-pilot','expectedRevision':content['revision'],'revision':content['revision'],'inlineAudio':base64Encode(bytes)};
      final clip=await client.prepareVerified(item);expect(clip.bytes,bytes);expect(clip.cues,isNotEmpty);
      await expectLater(client.prepareVerified({...item,'revision':'teacher-plan-20261106-v5'}),throwsStateError);
      await expectLater(client.prepareVerified({...item,'sha256':'0'*64}),throwsStateError);
      final future = await client.prepareVerified({...item,'expectedRevision':'configured-course-v2','revision':'configured-course-v2'});expect(future.bytes,bytes);
      await expectLater(client.prepareVerified({...item,'expectedRevision':null}),throwsStateError);
    }
  });
  test('quiet onset stays in pre-roll until the word pause completes', () {
    Uint8List pcm(int length, int sample) {
      final bytes = Uint8List(length);
      final view = ByteData.sublistView(bytes);
      for (var i = 0; i < length; i += 2) {
        view.setInt16(i, sample, Endian.little);
      }
      return bytes;
    }

    final gate = UtteranceGate(threshold: .010, preRollBytes: 12800);
    gate.pauseBytes = 11200;
    for (var i = 0; i < 10; i++) {
      gate.add(pcm(1600, 200));
    }
    expect(gate.lead.length, 12800);
    gate.add(pcm(3200, 1500));
    final result = gate.add(pcm(11200, 0));
    expect(result, isNotNull);
    expect(result!.length, greaterThan(3200));
  });
  test('board survives every clip and the real speech-end callback without changing the target', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    f.c.coursePosition = f.c.steps.indexWhere((s) => s['id'] == 'B06');
    f.c.prepareStage();
    final board = jsonEncode(f.c.teachingCard!['board']);
    final hold = Completer<void>();
    f.avatar.audio = hold;
    f.c.playCourse();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(jsonEncode(f.c.teachingCard!['board']), board);
    hold.complete();
    await f.settle();
    expect(f.c.courseDisplay, 'despite the difficulty');
    expect(f.c.automaticState, 'waiting');
    expect(jsonEncode(f.c.teachingCard!['board']), board);
    expect(f.avatar.played.map((a) => a['text']).last, contains('你来一次'));
    expect(
      f.avatar.played.where((a) => a['language'] == 'en').map((a) => a['text']),
      ['despite', 'despite the difficulty'],
    );
    final callback = f.avatar.played.last['onSpeechReady'] as void Function();
    final generation = f.c.reader.requestGeneration;
    callback();
    expect(f.c.reader.requestGeneration, generation);
  });
  test('local success returns to the full expression without another English model', () async {
    final f = TrialFixture('N26-U006-L04');
    addTearDown(f.close);
    await f.c.initialize();
    await f.stage('A03');
    f.responses.addAll([
      {
        'status': 'repair',
        'attempt': 'local-first',
        'repair': 'local-first',
        'target': 'banana',
        'original': f.c.chosenPrompt,
        'word': 'banana',
        'message': '改法：中间音节重一些。',
        'audio': [content['englishIds']['banana']],
      },
      {
        'status': 'passed',
        'returnToSentence': true,
        'original': f.c.chosenPrompt,
        'message': '这一处清楚了，回到原表达。',
        'audio': [],
      },
    ]);
    await f.c.acceptUtterance(Uint8List(100));
    expect(f.c.courseDisplay, 'banana');
    final before = f.avatar.played.length;
    await f.c.acceptUtterance(Uint8List(100));
    expect(f.c.courseDisplay, 'I want an apple and a banana.');
    expect(f.avatar.played.length, before);
    expect(f.c.automaticState, 'waiting');
    expect(f.saves.where((s) => s['outcome'] == 'passed'), isEmpty);
  });
  test('arrows switch immediately while audio, progress and assessment are pending', () async {
    final f = TrialFixture('N26-U006-L04');
    addTearDown(f.close);
    await f.c.initialize();
    final hold = Completer<void>();
    f.avatar.audio = hold;
    f.saveGate = Completer<void>();
    f.c.playCourse();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.c.navigateCourse(1);
    expect(f.c.currentCard['id'], 'A02');
    f.c.navigateCourse(1);
    expect(f.c.currentCard['id'], 'A03');
    hold.complete();
    f.avatar.audio = null;
    await f.settle();
    f.oralGate = Completer<void>();
    final submitted = f.c.acceptUtterance(Uint8List(100));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.c.navigateCourse(1);
    expect(f.c.currentCard['id'], 'A04');
    f.oralGate!.complete();
    await submitted;
    await f.settle();
    expect(f.c.currentCard['id'], 'A04');
    f.saveGate!.complete();
    await f.c.flushProgress();
  });
  test('word audition preserves the authored board and resumes the current listening turn', () async {
    final f = TrialFixture('N26-U006-L04');
    addTearDown(f.close);
    await f.c.initialize();
    await f.stage('A03');
    final original = jsonEncode(f.c.teachingCard!['board']);
    final count = f.avatar.played.length;
    await f.c.preview([content['englishIds']['and']]);
    expect(f.avatar.played.length, count + 1);
    expect(f.c.courseDisplay, f.c.chosenPrompt);
    expect(f.c.automaticState, 'waiting');
    expect(jsonEncode(f.c.teachingCard!['board']), original);
    expect(f.saves, isEmpty);
  });
  test('late word download after IPA and navigation never steals the new section', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    await f.stage('B05');
    final word = content['englishIds']['although'] as String;
    f.c.audio.remove(word);
    f.delayedAudio = word;
    f.audioGate = Completer<void>();
    final lateWord = f.c.preview([word]);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final phone = f.c.previewPhoneme('d');
    f.c.navigateCourse(1);
    f.c.navigateCourse(-1);
    f.c.navigateCourse(1);
    await f.settle();
    final count = f.avatar.played.length;
    f.audioGate!.complete();
    await Future.wait([lateWord, phone]);
    expect(f.c.currentCard['id'], 'B06');
    expect(f.avatar.played.length, count);
  });
  test('disposing during a word download does not play or refill audio after completion', () async {
    final f = TrialFixture('N26-U084-L01');
    await f.c.initialize();
    await f.stage('B05');
    final word = content['englishIds']['although'] as String;
    f.c.audio.remove(word);
    f.delayedAudio = word;
    f.audioGate = Completer<void>();
    final pending = f.c.preview([word]);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.c.dispose();
    final count = f.avatar.played.length;
    f.audioGate!.complete();
    await pending;
    expect(f.avatar.played.length, count);
    expect(f.c.audio, isEmpty);
    f.avatar.dispose();
    f.api.dispose();
  });
  test('another tap while resume is loading preserves its pending seek position', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    final firstGate = Completer<void>(), resumeGate = Completer<void>();
    f.avatar.audio = firstGate;
    final narration = f.stage('B05');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.avatar.audioPosition = 2.75;
    final first = f.c.previewPhoneme('d');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.avatar.audio = resumeGate;
    firstGate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(f.avatar.played.last['startSeconds'], 2.75);
    f.avatar.audioPosition = 0;
    final second = f.c.previewPhoneme('ɪ');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    resumeGate.complete();
    await Future.wait([narration, first, second]);
    expect(f.avatar.played.where((a) => a.containsKey('startSeconds')).map((a) => a['startSeconds']), [2.75, 2.75]);
  });
  test('rapid phoneme taps interrupt speech and only the latest preview remains active', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    final gate = Completer<void>();
    f.avatar.audio = gate;
    final narration = f.stage('B05');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.avatar.audioPosition = 2.75;
    final first = f.c.previewPhoneme('d');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    f.avatar.audioPosition = .2;
    final second = f.c.previewPhoneme('ɪ');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(f.avatar.played.last['symbol'], 'ɪ');
    expect(f.avatar.played.where((a) => a['kind'] == 'local-phonetic-reference'), hasLength(2));
    final count = f.avatar.played.length;
    gate.complete();
    await Future.wait([narration, first, second]);
    expect(f.avatar.played.length, greaterThan(count));
    expect(f.avatar.played[count]['startSeconds'], 2.75);
    expect(f.c.playing, false);
    expect(f.c.automaticState, 'waiting');
  });
  test('tapping the character after a finished section does not replay it', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    await f.stage('B09');
    final count = f.avatar.played.length;
    f.c.replayLesson();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(f.avatar.played.length, count);
  });
  test('though only asks for the word, optional word never counts down and both rests hold', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    await f.stage('B04');
    expect(f.c.chosenPrompt, 'though');
    expect(
      f.avatar.played.where((a) => a['language'] == 'en').last['text'],
      'Though this is difficult, I can try.',
    );
    await f.stage('B11');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(f.c.currentCard['id'], 'B11');
    expect(f.c.automaticState, 'waiting');
    for (final id in ['B09', 'B14']) {
      await f.stage(id);
      expect(f.c.currentCard['id'], id);
      expect(f.c.automaticState, 'rest');
    }
  });
  test('supported use selects an actual successful full expression and review only selects unresolved evidence', () async {
    final f = TrialFixture('N26-U084-L01');
    addTearDown(f.close);
    await f.c.initialize();
    f.c.achievements['B04'] = 'followed-model';
    f.c.spokenExamples['B04']='though';
    await f.stage('B13');
    expect(f.c.chosenPrompt, 'Although this is difficult, I can try.');
    f.c.achievements['B10']='followed-model';
    f.c.spokenExamples['B10']='This is difficult. However, I can try.';
    await f.stage('B13');
    expect(f.c.chosenPrompt,'This is difficult. However, I can try.');
    await f.stage('B20');
    expect(f.c.hasSpeechTarget, false);
    expect(f.c.currentCard['summary'], true);
    f.c.review['B18'] = 'among';
    await f.stage('B20');
    expect(f.c.chosenPrompt, 'among friends');
    expect(f.c.selectedReviewSource, 'B18');
  });
  test('two complete lessons use the new order and keep full vocabulary at the end', () async {
    for (final id in ['N26-U006-L04', 'N26-U084-L01']) {
      final f = TrialFixture(id);
      await f.c.initialize();
      f.c.playCourse();
      await f.settle();
      for (var i = 0; i < 50 && f.c.currentCard['summary'] != true; i++) {
        if (f.c.automaticState == 'rest' || f.c.currentCard['optional'] == true)
          f.c.navigateCourse(1);
        else if (f.c.hasSpeechTarget)
          await f.c.acceptUtterance(Uint8List(100));
        await f.settle();
      }
      expect(
        f.c.currentCard['summary'],
        true,
        reason:
            '${f.c.currentCard['id']} ${f.c.automaticState} ${f.c.automaticFeedback} answers=${f.answers}',
      );
      await f.c.flushProgress();
      expect(f.c.courseReviewWords.length, id.contains('006') ? 8 : 19);
      expect(f.routes, isNot(contains('action')));
      expect(f.c.achievements.values, isNot(contains('independent')));
      f.close();
    }
  });
}
