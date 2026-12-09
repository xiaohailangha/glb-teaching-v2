import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/services.dart';

class NarrationTiming {
  NarrationTiming(this.text, this.revealAt);
  final String text;
  final List<double> revealAt;
  int visibleAt(double seconds) {
    var n = 0;
    while (n < revealAt.length && revealAt[n] <= seconds) { n++; }
    return n;
  }
  static Future<Map<String,dynamic>>? _pack;
  static Future<Map<String,dynamic>> _loadPack() => _pack ??= rootBundle
      .loadString('assets/captions/timings.json')
      .then((s)=>jsonDecode(s) as Map<String,dynamic>)
      .catchError((Object _) => <String,dynamic>{});
  static Future<void> preload() async { await _loadPack(); }
  static Future<NarrationTiming> load(Map audio) async {
    final text = (audio['text'] ?? (audio['symbol'] == null ? '' : '/${audio['symbol']}/')).toString();
    // An isolated phoneme is one indivisible sound, including diphthongs.
    if (audio['text'] == null && audio['symbol'] != null) {
      return NarrationTiming(text, List<double>.filled(text.length, 0));
    }
    List words = audio['wordTimings'] as List? ?? [];
    if (words.isEmpty && audio['sha256'] != null) {
      final pack = await _loadPack();
      final entry = pack[audio['sha256']];
      if (entry is Map && entry['text'] == text) words = entry['words'] as List;
    }
    final cues = audio['cues'] as List? ?? [];
    final start = cues.where((c)=>c['id'] != 0).firstOrNull?['time'] as num? ?? 0;
    final end = (audio['speechEndMs'] as num? ?? ((cues.lastOrNull?['time'] as num? ?? 1)*1000))/1000;
    return fromWords(text, words, start.toDouble(), end.toDouble());
  }
  static NarrationTiming fromWords(String text, List words, double start, double end) {
    final times = List<double>.filled(text.length, double.nan);
    var cursor = 0;
    for (final word in words) {
      final token = word['word'].toString();
      final at = text.toLowerCase().indexOf(token.toLowerCase(), cursor);
      if (token.isEmpty || at < 0) continue;
      final begin = (word['start'] as num).toDouble(), finish = (word['end'] as num).toDouble();
      for (var i=cursor;i<at;i++) { times[i] = cursor==0 ? begin : times[cursor-1]; }
      for (var i=0;i<token.length;i++) { times[at+i] = begin + (finish-begin)*i/token.length; }
      cursor = at + token.length;
    }
    if (cursor == 0) {
      // Legacy clips without alignment still follow the real audio clock.
      for(var i=0;i<text.length;i++) { times[i]=start+math.max(0,end-start)*i/math.max(1,text.length); }
    } else {
      for(var i=cursor;i<text.length;i++) { times[i]=times[cursor-1]; }
    }
    for(var i=1;i<times.length;i++) { times[i]=math.max(times[i-1],times[i]); }
    return NarrationTiming(text,times);
  }
}
