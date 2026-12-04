import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {checkTrialReleaseScope, readTrialAsset, readTrialMedia} from './step-trial-public-assets.mjs';
import {stepLessonContract} from './step-lesson-contract.mjs';

const formalPilotRevision = 'step-trial-20261201-v22';
const root = fileURLToPath(new URL('../../media/trial-releases/' + formalPilotRevision, import.meta.url));
const previous = path.resolve(root, '../step-trial-20261201-v21/media');
const destination = path.join(root,'media'), registry = path.join(root,'registry');
const {manifest,index}=readTrialMedia(previous);
assert.equal(index.revision,'step-trial-20261201-v21');
const baseline = new Map(manifest.files.map(file=>[file.path,file]));
const feedback = fs.readFileSync(path.join(root,'feedback-pools.json'));
const pools = JSON.parse(feedback).pools;
const assets = new Map();
const teaching = new Set();
const encode = value=>Buffer.from(JSON.stringify(value,null,2)+'\n');
const sha256=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const add=(name,bytes)=>{
 const descriptor={path:name,sha256:sha256(bytes),bytes:bytes.length};
 const existing=assets.get(name);
 if(existing) assert.deepEqual(bytes,existing.bytes);
 else assets.set(name,{descriptor,bytes});
 return descriptor;
};
const catalog = {...index,revision:formalPilotRevision,feedbackPools:add('feedback-pools.json',feedback)};
delete catalog.openRetryFeedback;
function teachingClips(value, output) {
 if(!value || typeof value !== 'object') return;
 if(value.audio?.url) output.add(value.audio.url);
 for(const item of Object.values(value)) teachingClips(item,output);
}
const courseAssets={};
catalog.lessons = index.lessons.map(entry=>{
 const lesson = JSON.parse(readTrialAsset(previous,baseline.get(entry.url)));
 delete lesson.feedback;
 for(const step of lesson.steps) if(step.practice) delete step.practice.feedbackKey;
 assert.deepEqual(stepLessonContract(lesson,{sharedFeedback:true}),{passed:true,errors:[]});
 const paths = new Set();
 teachingClips(lesson,paths);
 courseAssets[entry.id]=paths.size;
 for (const name of paths) {
  teaching.add(name);
  add(name,readTrialAsset(previous,baseline.get(name)));
 }
 const {sha256,bytes}=add(entry.url,encode(lesson));
 return {...entry,sha256,bytes};
});
for(const clip of Object.values(pools).flat()){
 const audio=clip.audio;
 const descriptor=add(audio.url,fs.readFileSync(path.join(root,'feedback-audio',path.basename(audio.url))));
 assert.equal(descriptor.sha256,audio.sha256);
 assert.equal(descriptor.bytes,audio.bytes);
}
checkTrialReleaseScope(formalPilotRevision,catalog);
add('index.json',encode(catalog));
const inventory=encode({schema:'snow-speaks.step-assets/1',files:[...assets.values()].map(row=>row.descriptor).sort((a,b)=>a.path.localeCompare(b.path))});
fs.mkdirSync(destination);
fs.mkdirSync(registry);
for(const [name,{bytes}] of assets){
 const target=path.join(destination,name);
 fs.mkdirSync(path.dirname(target),{recursive:true});
 fs.writeFileSync(target,bytes,{flag:'wx'});
 if(name.startsWith('lessons/')) fs.writeFileSync(path.join(registry,path.basename(name)),bytes,{flag:'wx'});
}
fs.writeFileSync(path.join(destination,'asset-manifest.json'),inventory,{flag:'wx'});
const staged=readTrialMedia(destination);
for(const name of teaching) assert.deepEqual(readTrialAsset(destination,assets.get(name).descriptor),readTrialAsset(previous,baseline.get(name)));
const report={passed:true,revision:catalog.revision,base: index.revision,unchangedTeachingMp3:teaching.size,courseAssets,
 publicFeedbackCount:Object.values(pools).flat().length,publicFiles:staged.manifest.files.length,mediaManifestSha256:sha256(inventory),feedbackPools:catalog.feedbackPools};
fs.writeFileSync(path.join(root,'media-assembly.json'),encode(report),{flag:'wx'});
console.log(JSON.stringify(report));
