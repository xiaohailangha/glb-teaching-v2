import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/features/lesson/presentation/adult_course_panel.dart';
import 'package:snow_speaks/features/lesson/presentation/ipa_text.dart';
import 'package:snow_speaks/features/lesson/presentation/learning_text.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_navigation.dart';
import 'package:snow_speaks/features/lesson/presentation/teaching_status_panel.dart';

import 'classroom_layout_rules_test.dart' show loadTrialFonts;
import 'teaching_trial_test.dart' show TrialFixture;

// Read-only evidence: no production services, acceptance claims or renderer edits.
const _captureKey = ValueKey('three-course-audit-frame');
Map<String, double> _rect(Rect r) => {
  'left': r.left, 'top': r.top, 'width': r.width, 'height': r.height,
};

Widget _frame(TrialFixture f, Size size, EdgeInsets safe) {
  final layout = LessonLayout(size, safe: safe, teachingTrial: true);
  final control = LessonLayout.controlSize(size);
  return MaterialApp(debugShowCheckedModeBanner:false, home: MediaQuery(data: MediaQueryData(size:size,padding:safe), child: Scaffold(backgroundColor:const Color(0xFF55595B), body: RepaintBoundary(
    key: _captureKey,
    child: ColoredBox(color:const Color(0xFF55595B), child: Stack(children: [
      Positioned.fromRect(rect:layout.reading,
        child:AnimatedBuilder(animation:f.c,
          builder:(context,_)=>AdultCoursePanel(controller:f.c))),
      Positioned(
        left: layout.reading.left,
        right: layout.margin + control * 2.2 + 12,
        bottom: layout.navigationBottom, height: 64,
        child: Material(color: Colors.transparent,
          child: TeachingStatusPanel(controller: f.c)),
      ),
      Positioned(right: layout.margin, bottom: layout.navigationBottom,
        child: Material(color: Colors.transparent,
          child: LessonNavigation(controller: f.c))),
    ])),
  ))));
}

Map<String, dynamic> _measure(WidgetTester tester, TrialFixture f) {
  final failures = <String>[];
  final english = <Map<String, dynamic>>[];
  for (final e in find.byType(LearningText).evaluate()) {
    final w = e.widget as LearningText;
    final root = find.byWidget(w);
    final rich = find.descendant(of: root,
      matching: find.byKey(const ValueKey('learning-shaped-text'))).first;
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: rich, matching: find.byType(RichText)).first);
    final actual = paragraph.text.style?.fontSize;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: w.text.length));
    final tops = boxes.map((b) => (b.top * 100).round()).toSet();
    final origin=paragraph.localToGlobal(Offset.zero);
    final record = <String, dynamic>{
      'text': w.text, 'requestedSize': w.size, 'actualSize': actual,
      'fontFamily': paragraph.text.style?.fontFamily,
      'lineHeight': paragraph.text.style?.height, 'lineCount': tops.length,
      'rect': _rect(tester.getRect(root)),
      'glyphRects': [for(final b in boxes) _rect(b.toRect().shift(origin))],
    };
    if (actual != null && actual < w.size - .01) {
      failures.add('font-shrink: ${w.text}: ${w.size} -> $actual');
    }
    final label = f.c.teachingWordClass(w.text);
    if (label != null && w.trailing != null) {
      final labels = find.descendant(of: root, matching: find.text(label));
      if (labels.evaluate().isNotEmpty && boxes.isNotEmpty) {
        final labelRect = tester.getRect(labels.first);
        final firstBottom = paragraph.localToGlobal(Offset(0, boxes.first.bottom)).dy;
        record['label'] = label;
        record['labelRect'] = _rect(labelRect);
        record['labelOnFirstLine'] = labelRect.top < firstBottom;
        if (labelRect.top >= firstBottom) failures.add('word-class-wrapped: ${w.text}');
      }
    }
    english.add(record);
  }
  final ipa = <Map<String, dynamic>>[];
  for (final e in find.byType(IpaText).evaluate()) {
    final w = e.widget as IpaText;
    final rect = tester.getRect(find.byWidget(w));
    final candidates = english.where((en) {
      final r = en['rect'] as Map;
      return (r['top'] as double) + (r['height'] as double) <= rect.top + .5 &&
        (r['left'] as double) < rect.right &&
        (r['left'] as double) + (r['width'] as double) > rect.left;
    }).toList()..sort((a,b) => ((b['rect'] as Map)['top'] as double)
      .compareTo((a['rect'] as Map)['top'] as double));
    final owner = candidates.where((en) => f.c.reviewIpa(en['text']) == w.text).firstOrNull;
    final nearest = owner ?? candidates.firstOrNull;
    final record = <String, dynamic>{
      'text': w.text, 'fontSize': w.style?.fontSize,
      'fontFamily': w.style?.fontFamily, 'rect': _rect(rect),
      'minimumTargetHeight': w.minimumTargetHeight,
      'ownerText': nearest?['text'], 'exactWordOwner': owner != null,
      'visibleChips': [for(final chip in find.descendant(of:find.byWidget(w),
        matching:find.byType(DecoratedBox)).evaluate())
        _rect(tester.getRect(find.byWidget(chip.widget)))],
      'hitTargets': [for(final target in find.descendant(of:find.byWidget(w),
        matching:find.byType(InkWell)).evaluate())
        _rect(tester.getRect(find.byWidget(target.widget)))],
    };
    if (nearest != null) {
      final r = nearest['rect'] as Map;
      record['wordToIpaBoxGap'] = rect.top - (r['top'] as double) - (r['height'] as double);
      if (owner != null && (owner['actualSize'] as double? ?? 0) <= (w.style?.fontSize ?? 0)) {
        failures.add('word-not-larger-than-ipa: ${owner['text']}');
      }
    } else {
      failures.add('ipa-without-preceding-word: ${w.text}');
    }
    ipa.add(record);
  }
  final gaps = <Map<String,dynamic>>[];
  for (var i=1;i<english.length;i++) {
    final previous=english[i-1], current=english[i];
    final a=previous['rect'] as Map, b=current['rect'] as Map;
    gaps.add({'from':previous['text'],'to':current['text'],
      'verticalBoxGap':(b['top'] as double)-(a['top'] as double)-(a['height'] as double),
      'sameColumn':((a['left'] as double)-(b['left'] as double)).abs()<2});
  }
  final captions=<Map<String,dynamic>>[];
  for(final key in ['live-caption-label','live-caption-text']) {
    final finder=find.byKey(ValueKey(key));
    if(finder.evaluate().isEmpty) continue;
    final widget=tester.widget<Text>(finder);
    final p=tester.renderObject<RenderParagraph>(find.descendant(of:finder,
      matching:find.byType(RichText)).first);
    captions.add({'key':key,'fontFamily':widget.style?.fontFamily,
      'fontSize':widget.style?.fontSize,'height':widget.style?.height,
      'rect':_rect(tester.getRect(finder)),
      'alphabeticBaseline':p.localToGlobal(Offset(0,
        p.getDryBaseline(p.constraints, TextBaseline.alphabetic) ?? 0)).dy});
  }
  return {'english':english,'ipa':ipa,'adjacentExpressionGaps':gaps,
    'caption':captions,'violations':failures};
}

void main() {
  testWidgets('export all three-course board visual measurements and phone frames', (tester) async {
    await loadTrialFonts();
    await (FontLoader('MaterialIcons')..addFont(
      rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output=Directory('work/three-course-visual-audit')..createSync(recursive:true);
    final records=<Map<String,dynamic>>[];
    for(final id in ['N26-U001-L04','N26-U039-L04','N26-U078-L07']) {
      final f=TrialFixture(id); await f.c.initialize(); f.c.courseMode=true;
      for(final size in [const Size(832,364),const Size(844,390),
        const Size(1180,820),const Size(1920,1080)]) {
        tester.view.physicalSize=size;
        final safe=size.height<450 ? const EdgeInsets.fromLTRB(47,0,47,21) : EdgeInsets.zero;
        for(var index=0;index<f.c.steps.length;index++) {
          f.c.coursePosition=index; f.c.prepareStage();
          final card=f.c.currentCard;
          final variants=<String,List<dynamic>>{'board':List.of(f.c.board)};
          if(card['afterBoard'] is List) variants['afterBoard']=List.of(card['afterBoard']);
          for(final branch in card['responseBranches'] ?? const []) {
            variants['response-${branch['id']}']=List.of(branch['afterBoard']);
          }
          if(card['emptyExpressionBoard'] is List) variants['emptyExpressionBoard']=List.of(card['emptyExpressionBoard']);
          if(card['expressionBoards'] is Map) {
            for(final entry in (card['expressionBoards'] as Map).entries) {
              variants['expression-${variants.length}']=List.of(entry.value);
            }
          }
          for(final variant in variants.entries) {
            f.c.board=variant.value;
            f.c.reviewPage=0;
            f.c.liveTranscript='We made a commitment to send the report on Friday, and we need more time.';
            await tester.pumpWidget(_frame(f,size,safe));
            await tester.pump(const Duration(milliseconds:400));
            final pageCount=card['summary']==true ? f.c.reviewPageCount : 1;
            for(var page=0;page<pageCount;page++) {
              f.c.reviewPage=page; f.c.notifyListeners();
              await tester.pump(const Duration(milliseconds:400));
              final name='$id-${card['id']}-${variant.key}-p$page-${size.width.toInt()}x${size.height.toInt()}';
              final row=<String,dynamic>{'name':name,'course':id,'stage':card['id'],
                'variant':variant.key,'page':page,'viewport':[size.width,size.height],
                ..._measure(tester,f)};
              final error=tester.takeException();
              if(error!=null) row['renderError']=error.toString();
              if(size.height<450) {
                await tester.runAsync(() async {
                  final boundary=tester.renderObject<RenderRepaintBoundary>(find.byKey(_captureKey));
                  final image=await boundary.toImage(pixelRatio:1);
                  final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
                  File('${output.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
                  image.dispose();
                });
                row['png']='$name.png';
              }
              records.add(row);
            }
          }
        }
      }
      await tester.pumpWidget(const SizedBox()); f.close();
    }
    File('${output.path}/measurements.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({'scope':'read-only widget render; not continuous playback or device acceptance',
        'records':records}));
  }, timeout: const Timeout(Duration(minutes:10)));
}
