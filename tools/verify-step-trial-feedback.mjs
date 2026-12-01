import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
const root=path.resolve(process.argv[2]||'work/step-trial-media-20261201');
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'));
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const report=read(path.join(root,'feedback-production-report.json'));
assert.equal(report.passed,true);
assert.equal(sha(fs.readFileSync('scene-preview/assets/guided/leo-feedback.json')),report.sourceFileSha256,'Accepted feedback source changed');
const index=read(path.join(root,'index.json')),seen=new Set();
const correctedWords=new Set();
const key=text=>(text.toLowerCase().replaceAll('’',"'").match(/[a-z]+(?:'[a-z]+)?/g)||[]).join(' ');
for(const entry of index.lessons){
 const bytes=fs.readFileSync(path.join(root,entry.url));assert.equal(sha(bytes),entry.sha256);assert.equal(bytes.length,entry.bytes);
 const lesson=JSON.parse(bytes),pools=lesson.feedback;
 assert(pools.correct.length>=11&&pools.early.length>=11&&pools.unclear.length>=6);
 assert(pools.wordFocus?.length===1&&pools.wordFocus[0].speech.text==='留意这个词的读音。','Correction word guide must explicitly describe a word');
 const clips=Object.values(pools).flatMap(pool=>Array.isArray(pool)?pool:Object.values(pool));
 for(const clip of clips){
  assert(clip.speech.text&&!/[\r\n]/.test(clip.speech.text));
  assert(!('inlineAudio' in clip));assert(clip.visemes.length>2);
  assert(clip.visemes.every((cue,index)=>cue.time>=0&&cue.time<=clip.audio.duration+.001&&(index===0||cue.time>=clip.visemes[index-1].time)));
  const media=fs.readFileSync(path.join(root,clip.audio.url));assert.equal(media.length,clip.audio.bytes);assert.equal(sha(media),clip.audio.sha256);seen.add(clip.audio.sha256);
 }
 for(const step of lesson.steps)if(step.practice?.mode==='open')assert(pools.openHints[step.practice.feedbackKey]);
 for(const step of lesson.steps)if(step.practice?.mode==='repeat')for(const word of key(step.practice.target).split(' ')){
  const name=Object.keys(lesson.replays).find(text=>key(text)===word),clip=lesson.replays[name];assert(clip,'No isolated correction for '+word);
  const bytes=fs.readFileSync(path.join(root,clip.audio.url));assert.equal(sha(bytes),clip.audio.sha256);assert(clip.visemes.length>=2);correctedWords.add(word);
 }
 for(const step of lesson.steps)if(step.practice?.mode==='repeat'&&key(step.practice.target).split(' ').length>1){
  assert(Object.keys(lesson.replays).some(text=>key(text)===key(step.practice.target)),'No full target replay after word correction: '+step.practice.target);
 }
}
assert(report.proofs.every(proof=>proof.correlation>.98&&proof.visemes>2));
const manifest=read(path.join(root,'asset-manifest.json'));
for(const file of manifest.files){const bytes=fs.readFileSync(path.join(root,file.path));assert.equal(sha(bytes),file.sha256);assert.equal(bytes.length,file.bytes);}
console.log(JSON.stringify({passed:true,lessons:index.lessons.length,uniqueFeedbackAudio:seen.size,counts:report.counts,newRecordings:report.proofs.filter(p=>p.source==='new-tencent-leo-403008').length,reusedAccepted:report.proofs.filter(p=>p.source==='accepted-leo-feedback').length,isolatedCorrectionWords:[...correctedWords],allHashesAndDurations:true,oldAcceptedSourceUnchanged:true,publicFiles:manifest.files.length}));
