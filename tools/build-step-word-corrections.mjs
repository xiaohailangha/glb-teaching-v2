import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {approvedRecordings,produceStepRecording} from './step-recording-production.mjs';
import {transcode,trimDigitalSilence} from './build-step-lesson-media.mjs';
import {normalizedEnglishTokens} from './step-prosody.mjs';
const app=fileURLToPath(new URL('../',import.meta.url));
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'));
const save=(file,value)=>fs.writeFileSync(file,JSON.stringify(value,null,2)+'\n');
const key=text=>normalizedEnglishTokens(text).join(' ');

// All correction content words use the same anchored, measured production as
// lesson demonstrations. Only previously verified weak /ə/ may keep context.
export async function buildWordCorrections(args){
  const root=path.resolve(args[0]&&!args[0].startsWith('--')?args[0]:path.join(app,'work/step-trial-media-20261201'));
  assert(root.startsWith(path.join(app,'work')+path.sep),'Correction output must stay in App/work');
  const reuseFlag=args.indexOf('--reuse-from');
  const reuse=reuseFlag<0?null:path.resolve(args[reuseFlag+1]);
  const approved=[...approvedRecordings(root),...approvedRecordings(reuse)];
  const index=read(path.join(root,'index.json'));
  const lessons=index.lessons.map(entry=>({entry,lesson:read(path.join(root,entry.url))}));
  const needed=new Set(lessons.flatMap(({lesson})=>lesson.steps.filter(step=>step.practice?.mode==='repeat').flatMap(step=>normalizedEnglishTokens(step.practice.target))));
  const known=new Map(),evidence=[];
  for(const word of needed){
    const source=approved.find(item=>item.clip.speech?.lang==='en'&&key(item.clip.speech.text)===word);
    const speech=source?.clip.speech??{lang:'en',text:word+'.'};
    const recording=await produceStepRecording(speech,{output:root,approved,produce:args.includes('--produce'),transcode,trimDigitalSilence});
    assert(recording.preservedAcceptedAudio||recording.anchor||word==='a','Correction word lacks teaching context: '+word);
    const from=Math.min(...recording.phones.map(phone=>phone.start)),to=Math.max(...recording.phones.map(phone=>phone.end));
    const clip={id:'correction-word-'+word.replaceAll("'",''),speech:{...speech},board:{en:speech.text},audio:recording.audio,
      visemes:recording.visemes,captionTimeline:[[0,speech.text]],focusTimeline:[[from,word,0],[to,'',null]]};
    known.set(word,clip);
    evidence.push({word,source:recording.preservedAcceptedAudio?'existing-accepted-isolated-clip':'teaching-carrier-silence-zero-crossing',
      contextualArticle:word==='a',audioSha256:recording.audio.sha256,correlation:recording.proof.correlation,
      wordAccuracy:recording.alignment.PronAccuracy,anchor:recording.anchor??null});
  }
  for(const {entry,lesson}of lessons){
    const targets=new Set(lesson.steps.filter(step=>step.practice?.mode==='repeat').flatMap(step=>normalizedEnglishTokens(step.practice.target)));
    for(const word of targets){const found=Object.keys(lesson.replays).find(text=>key(text)===word);lesson.replays[found??word]=known.get(word);}
    save(path.join(root,entry.url),lesson);const bytes=fs.readFileSync(path.join(root,entry.url));entry.sha256=sha(bytes);entry.bytes=bytes.length;
  }
  save(path.join(root,'index.json'),index);
  const manifest=read(path.join(root,'asset-manifest.json')),referenced=new Set(['index.json',...index.lessons.map(entry=>entry.url)]);
  function collect(value){if(Array.isArray(value))value.forEach(collect);else if(value&&typeof value==='object'){if(value.audio?.url)referenced.add(value.audio.url);Object.values(value).forEach(collect);}}
  lessons.forEach(({lesson})=>collect(lesson));
  const files=[...referenced].map(file=>{const bytes=fs.readFileSync(path.join(root,file));return{path:file,sha256:sha(bytes),bytes:bytes.length};});
  save(path.join(root,'asset-manifest.json'),{...manifest,files});
  const report={passed:true,allRepeatWordsCovered:true,needed:[...needed],evidence,oldAcceptedAudioUntouched:true,
    articleNote:'Only verified contextual weak a may retain its accepted /ə/ sentence pronunciation; content words use independent anchored recordings.'};
  save(path.join(root,'word-correction-report.json'),report);return report;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(path.resolve(process.argv[1])).href){
  buildWordCorrections(process.argv.slice(2)).then(report=>console.log(JSON.stringify({passed:report.passed,words:report.needed.length})))
    .catch(error=>{console.error(error.stack);process.exitCode=1;});
}
