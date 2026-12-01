import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath,pathToFileURL} from 'node:url';
const app=fileURLToPath(new URL('../',import.meta.url));
const {readWave,assess,alignmentCues,synthesize}=await import(pathToFileURL(path.resolve(app,'../server/services/tencent-speech.mjs')));
const ffmpeg=process.env.SNOW_FFMPEG||'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';
const root=path.resolve(process.argv[2]||path.join(app,'work/step-trial-media-20261201'));
assert(root.startsWith(path.join(app,'work')+path.sep));
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'));
const save=(file,value)=>fs.writeFileSync(file,JSON.stringify(value,null,2)+'\n');
const words=text=>(text.toLowerCase().replaceAll('’',"'").match(/[a-z]+(?:'[a-z]+)?/g)||[]);
const key=text=>words(text).join(' ');
const index=read(path.join(root,'index.json')),lessons=index.lessons.map(entry=>({entry,lesson:read(path.join(root,entry.url))}));
const cache=path.join(root,'word-correction-cache');fs.mkdirSync(cache,{recursive:true});
const known=new Map();
for(const {lesson}of lessons)for(const [text,clip]of Object.entries(lesson.replays))if(words(text).length===1&&!clip.id?.startsWith('correction-word-'))known.set(key(text),clip);
const needed=new Set(lessons.flatMap(({lesson})=>lesson.steps.filter(step=>step.practice?.mode==='repeat').flatMap(step=>words(step.practice.target))));
const evidence=[];
let ttsCalls=0,assessmentCalls=0;
function wave(pcm){const h=Buffer.alloc(44);h.write('RIFF');h.writeUInt32LE(pcm.length+36,4);h.write('WAVEfmt ',8);h.writeUInt32LE(16,16);h.writeUInt16LE(1,20);h.writeUInt16LE(1,22);h.writeUInt32LE(16000,24);h.writeUInt32LE(32000,28);h.writeUInt16LE(2,32);h.writeUInt16LE(16,34);h.write('data',36);h.writeUInt32LE(pcm.length,40);return Buffer.concat([h,pcm]);}
for(const word of needed){
 if(known.has(word)){evidence.push({word,source:'existing-accepted-isolated-clip',audioSha256:known.get(word).audio.sha256});continue;}
 const candidates=lessons.flatMap(({lesson})=>lesson.steps.filter(step=>step.speech?.lang==='en'&&words(step.speech.text).includes(word))).sort((a,b)=>words(a.speech.text).length-words(b.speech.text).length);
 const source=candidates[0];assert(source,'No accepted contextual audio for '+word);
 const stem=path.join(root,'cache',path.basename(source.audio.url,'.mp3'));
 const original=fs.readFileSync(stem+'.wav'),metadata=read(stem+'.raw.json'),alignment=read(stem+'.alignment.json');
 assert.equal(sha(original),metadata.wavSha256);
 const row=alignment.Words.find(row=>key(String(row.ReferenceWord??row.Word).replace(/_\d+$/,''))===word);
 assert(row&&Number(row.MatchTag)===0&&row.PhoneInfos?.length,'Missing accepted word alignment for '+word);
 const starts=[row.MemBeginTime,...row.PhoneInfos.map(p=>p.MemBeginTime)].map(Number),ends=[row.MemEndTime,...row.PhoneInfos.map(p=>p.MemEndTime)].map(Number);
 const {pcm}=readWave(original),from=Math.max(0,Math.floor(Math.min(...starts)*16)-400),to=Math.min(pcm.length/2,Math.ceil(Math.max(...ends)*16)+400);
 assert(from<to);
 // Very short articles stay in their real sentence pronunciation. Add digital
 // silence for the assessor's minimum duration; never borrow a neighbour word.
 const leading=800,trailing=Math.max(800,5600-(to-from)-leading);
 const expected=Buffer.concat([Buffer.alloc(leading*2),pcm.subarray(from*2,to*2),Buffer.alloc(trailing*2)]),duration=expected.length/32000;
 const sourceKey=sha(JSON.stringify({word,wav:sha(original),from,to,leading,trailing,version:2}));
 const prefix=path.join(cache,sourceKey);let wavFile=prefix+'.wav',reportFile=prefix+'.alignment.json',mp3=prefix+'.mp3';
 const clipped=wave(expected);
 if(fs.existsSync(wavFile))assert.equal(sha(fs.readFileSync(wavFile)),sha(clipped));else fs.writeFileSync(wavFile,clipped,{flag:'wx'});
 let measured=fs.existsSync(reportFile)?read(reportFile):await assess(clipped,{text:word,language:'en',strictness:2});
 if(!fs.existsSync(reportFile))assessmentCalls++;
 if(!fs.existsSync(reportFile))save(reportFile,measured);
 const contextualClipAccuracy=measured.PronAccuracy;
 let selectedDuration=duration,selectedWave=clipped,selectedExpected=expected,sourceType='accepted-lesson-word-boundary';
 if(word!=='a'&&measured.PronAccuracy<65){
  const isolated=path.join(cache,sha(JSON.stringify({voice:403008,text:word+'.',kind:'isolated-word-1'})));
  const raw=isolated+'.source.wav';
  if(!fs.existsSync(raw)){const voice=await synthesize(word+'.',{voice:403008,speed:0});fs.writeFileSync(raw,voice.wav,{flag:'wx'});ttsCalls++;}
  const originalWord=readWave(fs.readFileSync(raw)).pcm;let first=0,last=originalWord.length/2-1;
  while(first<last&&originalWord.readInt16LE(first*2)===0)first++;
  while(last>first&&originalWord.readInt16LE(last*2)===0)last--;
  selectedExpected=originalWord.subarray(Math.max(0,first-400)*2,Math.min(originalWord.length/2,last+1+1280)*2);
  selectedWave=wave(selectedExpected);selectedDuration=selectedExpected.length/32000;
  wavFile=isolated+'.wav';reportFile=isolated+'.alignment.json';mp3=isolated+'.mp3';
  if(fs.existsSync(wavFile))assert.equal(sha(fs.readFileSync(wavFile)),sha(selectedWave));else fs.writeFileSync(wavFile,selectedWave,{flag:'wx'});
  if(fs.existsSync(reportFile))measured=read(reportFile);else{measured=await assess(selectedWave,{text:word,language:'en',strictness:2});assessmentCalls++;save(reportFile,measured);}
  assert(measured.PronAccuracy>=65,'Isolated teacher word did not meet pronunciation gate: '+word);
  sourceType='new-isolated-leo-403008';
 }
 const mapped=alignmentCues(measured,selectedDuration,'en');assert(mapped.usable,'Word clip cannot use invented timings: '+word);
 execFileSync(ffmpeg,['-nostdin','-v','error','-i',wavFile,'-map_metadata','-1','-ac','1','-ar','16000','-codec:a','libmp3lame','-b:a','64k','-write_xing','1','-id3v2_version','3','-y',mp3],{stdio:['ignore','ignore','pipe']});
 const bytes=fs.readFileSync(mp3),digest=sha(bytes),media=path.join(root,'media',digest+'.mp3');
 if(fs.existsSync(media))assert.equal(sha(fs.readFileSync(media)),digest);else fs.writeFileSync(media,bytes,{flag:'wx'});
 const decoded=execFileSync(ffmpeg,['-nostdin','-v','error','-i',mp3,'-f','s16le','-ac','1','-ar','16000','pipe:1'],{maxBuffer:1e6});
 assert(Math.abs(decoded.length-selectedExpected.length)<=64);let xy=0,xx=0,yy=0;for(let i=0;i<Math.min(decoded.length,selectedExpected.length);i+=2){const x=selectedExpected.readInt16LE(i),y=decoded.readInt16LE(i);xy+=x*y;xx+=x*x;yy+=y*y;}const correlation=xy/Math.sqrt(xx*yy);assert(correlation>.98);
 const clip={id:'correction-word-'+word.replaceAll("'",''),speech:{lang:'en',text:word},board:{en:word},audio:{url:'media/'+digest+'.mp3',sha256:digest,bytes:bytes.length,duration:selectedDuration},visemes:mapped.cues,captionTimeline:[[0,word]],focusTimeline:[[Math.min(...mapped.phones.map(p=>p.start)),word,0],[Math.max(...mapped.phones.map(p=>p.end)),'',null]]};
 known.set(word,clip);
 evidence.push({word,source:sourceType,contextualArticle:word==='a',contextualClipAccuracy,sourceWordAccuracy:row.PronAccuracy,sourceText:source.speech.text,sourceWavSha256:sha(original),sourceAudioSha256:source.audio.sha256,fromSeconds:from/16000,toSeconds:to/16000,silentLeadingSeconds:leading/16000,silentTrailingSeconds:trailing/16000,sourceWordFrom:Math.min(...starts)/1000,sourceWordTo:Math.max(...ends)/1000,wordAccuracy:measured.PronAccuracy,sourceWordPhones:row.PhoneInfos.map(p=>p.Phone),measuredWordPhones:mapped.phones.map(p=>p.phone),mouthCues:mapped.cues.length,audioSha256:digest,correlation});
 console.log(JSON.stringify({stage:'isolated-correction-ready',word,source:source.speech.text,from:from/16000,to:to/16000,score:measured.PronAccuracy}));
}
for(const {entry,lesson}of lessons){
 const targets=new Set(lesson.steps.filter(step=>step.practice?.mode==='repeat').flatMap(step=>words(step.practice.target)));
 for(const word of targets){const found=Object.keys(lesson.replays).find(text=>key(text)===word);if(!found||lesson.replays[found].id?.startsWith('correction-word-'))lesson.replays[found||word]=known.get(word);}
 save(path.join(root,entry.url),lesson);const bytes=fs.readFileSync(path.join(root,entry.url));entry.sha256=sha(bytes);entry.bytes=bytes.length;
}
save(path.join(root,'index.json'),index);const manifest=read(path.join(root,'asset-manifest.json')),files=new Map(),referenced=new Set(['index.json',...index.lessons.map(entry=>entry.url)]);
function collect(value){if(Array.isArray(value))value.forEach(collect);else if(value&&typeof value==='object'){if(value.audio?.url)referenced.add(value.audio.url);Object.values(value).forEach(collect);}}
for(const {lesson}of lessons)collect(lesson);
for(const file of referenced){const bytes=fs.readFileSync(path.join(root,file));files.set(file,{path:file,sha256:sha(bytes),bytes:bytes.length});}
save(path.join(root,'asset-manifest.json'),{...manifest,files:[...files.values()]});
save(path.join(root,'word-correction-report.json'),{passed:true,allRepeatWordsCovered:true,needed:[...needed],evidence,thisRun:{ttsCalls,assessmentCalls},newWordClips:evidence.filter(item=>item.source!=='existing-accepted-isolated-clip').length,oldAcceptedAudioUntouched:true,articleNote:'Contextual article a keeps its accepted /ə/ source phone; an isolated alphabet-A SOE score is not the quality gate for this article.'});
console.log(JSON.stringify({passed:true,words:needed.size,newWordClips:evidence.filter(item=>item.source!=='existing-accepted-isolated-clip').length,ttsCalls,assessmentCalls}));
