import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath,pathToFileURL} from 'node:url';

const app=fileURLToPath(new URL('../',import.meta.url));
const ffmpeg=process.env.SNOW_FFMPEG||'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';
const {synthesize,assess,alignmentCues,readWave}=await import(pathToFileURL(path.resolve(app,'../server/services/tencent-speech.mjs')));
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const read=file=>JSON.parse(fs.readFileSync(file,'utf8').replace(/^\uFEFF/,''));
const save=(file,data)=>fs.writeFileSync(file,JSON.stringify(data,null,2)+'\n');
const args=process.argv.slice(2),produce=args.includes('--produce');
const position=args.indexOf('--output');
const output=path.resolve(position>=0?args[position+1]:path.join(app,'work/step-trial-media-20261201'));
assert(output.startsWith(path.join(app,'work')+path.sep));
const cache=path.join(output,'feedback-cache');fs.mkdirSync(cache,{recursive:true});
const media=path.join(output,'media');fs.mkdirSync(media,{recursive:true});
const sourceFile=path.join(app,'scene-preview/assets/guided/leo-feedback.json');
const sourceFileSha256=sha(fs.readFileSync(sourceFile));
const existing=read(sourceFile);
const additions={
 correct:['说得很自然。','这句已经顺了。','很好，我听明白了。','就是这样，继续聊。','这次很稳，接着来。'],
 early:['还没轮到你，就会说啦！','你已经想到前面了。','反应真快，说得也清楚。','我刚开口，你就接上了。','这句你已经熟了。'],
 unclear:['我在听，再轻松说一遍。','慢慢来，我等你。','再让我听一遍，好吗？','离麦克风近一点试试。','不用着急，我们再来。','把这句话说完整就好。'],
 closing:['今天练得很认真，先到这里。'],
};
const hintTexts={pen:'想借笔，就用刚才那句。',water:'要杯水，试试刚才那句。',repeat:'没听清，就请他再说一次。',thanks:'东西接到了，记得说声谢谢。'};
const jobs=[];
for(const category of ['correct','early'])for(const source of existing[category])jobs.push({category,source,text:source.text});
for(const [category,texts]of Object.entries(additions))for(const text of texts)jobs.push({category,text});
for(const source of [...existing.pronunciation,...existing.retry])jobs.push({category:'wordCorrection',source,text:source.text});
for(const source of existing.missing)jobs.push({category:'missingWord',source,text:source.text});
for(const source of existing.reviewContinue)jobs.push({category:'deferred',source,text:source.text});
for(const [key,text]of Object.entries(hintTexts))jobs.push({category:'openHints',key,text});
console.log(JSON.stringify({stage:'feedback-preflight',produce,voice:403008,existing:jobs.filter(j=>j.source).length,new:jobs.filter(j=>!j.source).length,output}));
if(!produce)process.exit(0);
assert(fs.existsSync(ffmpeg));

function wave(pcm){const h=Buffer.alloc(44);h.write('RIFF');h.writeUInt32LE(pcm.length+36,4);h.write('WAVEfmt ',8);h.writeUInt32LE(16,16);h.writeUInt16LE(1,20);h.writeUInt16LE(1,22);h.writeUInt32LE(16000,24);h.writeUInt32LE(32000,28);h.writeUInt16LE(2,32);h.writeUInt16LE(16,34);h.write('data',36);h.writeUInt32LE(pcm.length,40);return Buffer.concat([h,pcm]);}
const pools={},proofs=[];let generated=0,reused=0;
for(const job of jobs){
 const key=sha(JSON.stringify({voice:403008,text:job.text,version:'step-feedback-1'}));
 const stem=path.join(cache,key);let source;
 if(fs.existsSync(stem+'.json')&&fs.existsSync(stem+'.wav')){
  source=read(stem+'.json');assert.equal(source.text,job.text);source.wav=fs.readFileSync(stem+'.wav');assert.equal(sha(source.wav),source.wavSha256);reused++;
 }else{
  let wav,cues;
  if(job.source){wav=Buffer.from(job.source.inlineAudio,'base64');assert.equal(sha(wav),job.source.sha256);cues=job.source.cues;reused++;}
  else{const audio=await synthesize(job.text,{voice:403008,speed:0});wav=audio.wav;const report=await assess(wav,{text:job.text,language:'zh',strictness:2});const measured=alignmentCues(report,readWave(wav).duration,'zh');assert(measured.usable,'Feedback alignment missing: '+job.text);cues=measured.cues;save(stem+'.alignment.json',report);generated++;}
  source={text:job.text,cues,wavSha256:sha(wav),original:job.source?'accepted-leo-feedback':'new-tencent-leo-403008'};
  fs.writeFileSync(stem+'.wav',wav,{flag:'wx'});save(stem+'.json',source);source.wav=wav;
 }
 const {pcm,duration}=readWave(source.wav);let first=0,last=pcm.length/2-1;
 while(first<last&&pcm.readInt16LE(first*2)===0)first++;
 while(last>first&&pcm.readInt16LE(last*2)===0)last--;
 const from=Math.max(0,first-400),to=Math.min(pcm.length/2,last+1+1280),offset=from/16000,length=(to-from)/16000;
 const clipFile=stem+'.clip.wav',mp3=stem+'.mp3';fs.writeFileSync(clipFile,wave(pcm.subarray(from*2,to*2)));
 execFileSync(ffmpeg,['-nostdin','-v','error','-i',clipFile,'-map_metadata','-1','-ac','1','-ar','16000','-codec:a','libmp3lame','-b:a','64k','-write_xing','1','-id3v2_version','3','-y',mp3],{stdio:['ignore','ignore','pipe']});
 const bytes=fs.readFileSync(mp3),digest=sha(bytes),name=digest+'.mp3';const target=path.join(media,name);
 if(fs.existsSync(target))assert.equal(sha(fs.readFileSync(target)),digest);else fs.writeFileSync(target,bytes,{flag:'wx'});
 const decoded=execFileSync(ffmpeg,['-nostdin','-v','error','-i',mp3,'-f','s16le','-ac','1','-ar','16000','pipe:1'],{maxBuffer:2e6});
 assert(Math.abs(decoded.length-(to-from)*2)<=64);
 let xx=0,yy=0,xy=0;const original=pcm.subarray(from*2,to*2);for(let i=0;i<Math.min(original.length,decoded.length);i+=2){const x=original.readInt16LE(i),y=decoded.readInt16LE(i);xx+=x*x;yy+=y*y;xy+=x*y;}const correlation=xy/Math.sqrt(xx*yy);assert(correlation>.98);
 const cues=source.cues.filter(c=>c.time<=length+offset).map(c=>({...c,time:Math.max(0,c.time-offset)}));
 cues.push({time:length,id:0});
 const clip={id:'feedback-'+job.category+'-'+(job.key||key.slice(0,12)),speech:{lang:'zh',text:job.text},board:{},audio:{url:'media/'+name,sha256:digest,bytes:bytes.length,duration:length},visemes:cues,captionTimeline:[[0,job.text]],focusTimeline:[]};
 if(job.category==='openHints')(pools.openHints??={})[job.key]=clip;else(pools[job.category]??=[]).push(clip);
 proofs.push({text:job.text,category:job.category,source:source.original,sourceSha256:source.wavSha256,audioSha256:digest,duration:length,originalDuration:duration,correlation,visemes:cues.length});
 console.log(JSON.stringify({stage:'feedback-ready',done:proofs.length,total:jobs.length,category:job.category,text:job.text,generated,reused}));
}
assert(pools.correct.length>=11&&pools.early.length>=11&&pools.unclear.length>=6);
pools.uncertain=pools.unclear.filter(clip=>['慢慢来，我等你。','不用着急，我们再来。'].includes(clip.speech.text));
assert.equal(pools.uncertain.length,2);
pools.wordFocus=pools.wordCorrection.filter(clip=>clip.speech.text==='留意这个词的读音。');
assert.equal(pools.wordFocus.length,1,'A word example needs its explicit cached word-focused guide');
const index=read(path.join(output,'index.json'));
for(const entry of index.lessons){
 const file=path.join(output,entry.url),lesson=read(file);lesson.feedback=pools;
 for(const step of lesson.steps)if(step.practice?.mode==='open')step.practice.feedbackKey=step.practice.taskIntent.includes('感谢')?'thanks':lesson.id.includes('borrow')?'pen':lesson.id.includes('water')?'water':'repeat';
 save(file,lesson);const data=fs.readFileSync(file);entry.sha256=sha(data);entry.bytes=data.length;
}
save(path.join(output,'index.json'),index);
const manifest=read(path.join(output,'asset-manifest.json')),files=new Map(manifest.files.map(f=>[f.path,f]));
for(const name of ['index.json',...index.lessons.map(l=>l.url),...proofs.map(p=>'media/'+p.audioSha256+'.mp3')]){const data=fs.readFileSync(path.join(output,name));files.set(name,{path:name,sha256:sha(data),bytes:data.length});}
save(path.join(output,'asset-manifest.json'),{...manifest,files:[...files.values()]});
assert.equal(sha(fs.readFileSync(sourceFile)),sourceFileSha256);
save(path.join(output,'feedback-production-report.json'),{passed:true,generated,reused,newRecordings:proofs.filter(p=>p.source==='new-tencent-leo-403008').length,acceptedRecordingsReused:proofs.filter(p=>p.source==='accepted-leo-feedback').length,sourceFileSha256,counts:Object.fromEntries(Object.entries(pools).map(([key,value])=>[key,Array.isArray(value)?value.length:Object.keys(value).length])),proofs,allExternal:true,oldSourcesUnmodified:true});
console.log(JSON.stringify({stage:'feedback-complete',generated,reused,clips:proofs.length,allExternal:true}));
