import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Sentences stay still while speaking; long sentences split at natural pauses.
class NarrationCaption extends StatefulWidget {
  const NarrationCaption({super.key, required this.text, required this.width, this.visibleCharacters});
  final ValueListenable<String> text;
  final ValueListenable<int>? visibleCharacters;
  final double width;
  @override
  State<NarrationCaption> createState()=>_NarrationCaptionState();
}
class _NarrationCaptionState extends State<NarrationCaption> {
  String _displayText(String text) => text.replaceAll(RegExp(r'[，。,\.]'), '');
  String _key='';
  List<int> _ends=[];
  void _measure(String text, TextStyle style, TextScaler scaler) {
    final key='$text/${widget.width}/${style.fontSize}/${scaler.scale(20)}';
    if(key==_key)return;
    _key=key;_ends=[];
    final painter=TextPainter(textDirection:TextDirection.ltr,textScaler:scaler);
    var start=0,end=1,pause=0;
    while(end<=text.length){
      painter.text=TextSpan(text:_displayText(text.substring(start,end)),style:style);painter.layout();
      if(painter.width>widget.width-2 && end>start+1){
        var cut=pause>start?pause:end-1;
        final space=text.lastIndexOf(' ',cut-1);
        if(pause<=start && space>start && RegExp(r'[A-Za-z]').hasMatch(text[cut]))cut=space+1;
        _ends.add(cut);start=cut;end=start+1;pause=start;
      }else{
        final char=text[end-1];
        if(RegExp(r'[，,；;：:]').hasMatch(char))pause=end;
        final sentence=RegExp(r'[。！？!?]').hasMatch(char) ||
            (char=='.' && (end==text.length || text[end]==' '));
        if(sentence){_ends.add(end);start=end;pause=end;}
        end++;
      }
    }
    if(start<text.length)_ends.add(text.length);
    painter.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final reduced=MediaQuery.disableAnimationsOf(context);
    final style=TextStyle(fontFamily:'NotoSansSC',fontFamilyFallback:const ['NotoSansIPA'],
      fontSize:(widget.width*.052).clamp(14.0,22.0),height:1.4,color:const Color(0xFFD6D6D6),fontWeight:FontWeight.w400,
      shadows:const [Shadow(color:Color(0x55000000),blurRadius:2,offset:Offset(0,1))]);
    return IgnorePointer(child:RepaintBoundary(child:ValueListenableBuilder<String>(
      valueListenable:widget.text,builder:(context,text,_){
        _measure(text,style,MediaQuery.textScalerOf(context));
        Widget render(int count){
          count=count.clamp(0,text.length);
          var start=0,end=0;
          for(final boundary in _ends){end=boundary;if(count<=boundary)break;start=boundary;}
          final sentence=count==0?'':_displayText(text.substring(start,end)).trim();
          return SizedBox(width:widget.width,height:MediaQuery.textScalerOf(context).scale(style.fontSize!)*1.4,
            child:AnimatedSwitcher(duration:reduced?Duration.zero:const Duration(milliseconds:220),
              switchInCurve:Curves.easeInOut,switchOutCurve:Curves.easeInOut,
              child:Text(sentence,key:ValueKey('$text/$start/$sentence'),
                maxLines:1,softWrap:false,overflow:TextOverflow.clip,textAlign:TextAlign.center,style:style)));
        }
        return KeyedSubtree(key:const ValueKey('character-narration-caption'),
          child:widget.visibleCharacters==null?render(text.length):ValueListenableBuilder<int>(
            valueListenable:widget.visibleCharacters!,builder:(context,count,_)=>render(count)));
      })));
  }
}
