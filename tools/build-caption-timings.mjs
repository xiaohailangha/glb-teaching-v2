import fs from 'node:fs';
const base='D:/AI语言训练/server';
const current=JSON.parse(fs.readFileSync(base+'/data/teaching-pilot/current.json'));
const output='scene-preview/assets/captions/timings.json';
const existing=fs.existsSync(output)?JSON.parse(fs.readFileSync(output)):{};
const aligned=new Map();
for(const a of Object.values(current.assets))if(a.wordTimings?.length)aligned.set(a.sha256,a.wordTimings);
for(const dir of ['data/teaching-pilot/evidence','work/three-course-pilot/evidence','work/three-course-redesign-20261112/evidence','work/complex-trials-20261112/evidence','work/rich-trials-20261112/evidence','work/fruit-dialogue-20261118/evidence']){
 if(!fs.existsSync(base+'/'+dir))continue;
 for(const f of fs.readdirSync(base+'/'+dir).filter(f=>f.endsWith('.json'))){
  const e=JSON.parse(fs.readFileSync(base+'/'+dir+'/'+f));
  if(e.asset?.sha256&&e.assessment?.Words?.length)aligned.set(e.asset.sha256,e.assessment.Words.filter(w=>w.MatchTag===0).map(w=>({word:w.Word,start:w.MemBeginTime/1000,end:w.MemEndTime/1000})));
 }
}
const out={},missing=[];
for(const a of Object.values(current.assets)){
 // The shipped timings are keyed by immutable audio hash. Keep accepted
 // entries when an older production batch's local evidence is unavailable.
 const cached=existing[a.sha256];
 const words=cached?.text===a.text && cached.words?.length?cached.words:aligned.get(a.sha256);
 if(words?.length)out[a.sha256]={text:a.text,words};else missing.push({id:a.id,text:a.text,sha256:a.sha256});
}
fs.mkdirSync('scene-preview/assets/captions',{recursive:true});
fs.writeFileSync(output,JSON.stringify(out));
fs.writeFileSync('work/caption-timing-coverage.json',JSON.stringify({total:Object.keys(current.assets).length,aligned:Object.keys(out).length,missing},null,2));
console.log(JSON.stringify({total:Object.keys(current.assets).length,aligned:Object.keys(out).length,missing:missing.length,examples:missing.slice(0,10)}));
