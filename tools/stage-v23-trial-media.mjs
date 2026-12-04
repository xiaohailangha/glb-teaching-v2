import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import { checkTrialReleaseScope, readTrialAsset, readTrialMedia} from './step-trial-public-assets.mjs';

const formalPilotRevision = 'step-trial-20261201-v23';
const root = fileURLToPath(new URL('../../media/trial-releases/' + formalPilotRevision, import.meta.url));
const previous = path.resolve(root, '../step-trial-20261201-v22/media');
const destination = path.join(root,'media'), registry = path.join(root,'registry');
const baseline = readTrialMedia(previous);
assert.equal(baseline.index.revision,'step-trial-20261201-v22');
const source = JSON.parse(fs.readFileSync(path.join(root,'feedback-pools.json')));
assert.deepEqual(Object.keys(source.pools),['opening']);
const encode = value=>Buffer.from(JSON.stringify(value,null,2)+'\n');
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const assets = new Map();
const add=(name,bytes)=>{
 assert(!assets.has(name),'Duplicate release asset '+name);
 const descriptor={path:name,sha256:sha(bytes),bytes:bytes.length};
 assets.set(name,{descriptor,bytes});
 return descriptor;
};
for(const entry of baseline.manifest.files){
 if(!['index.json','feedback-pools.json'].includes(entry.path))add(entry.path,readTrialAsset(previous,entry));
}
const feedback = {...baseline.feedback,pools:{opening:source.pools.opening,...baseline.feedback.pools}};
const catalog = {...baseline.index,revision:formalPilotRevision,feedbackPools:add('feedback-pools.json',encode(feedback))};
for(const {audio} of source.pools.opening){
 const entry=add(audio.url,fs.readFileSync(path.join(root,'feedback-audio',path.basename(audio.url))));
 assert.equal(entry.sha256,audio.sha256);
 assert.equal(entry.bytes,audio.bytes);
}
checkTrialReleaseScope(formalPilotRevision,catalog);
add('index.json',encode(catalog));
const manifestBytes=encode({schema:'snow-speaks.step-assets/1',files:[...assets.values()].map(row=>row.descriptor).sort((a,b)=>a.path.localeCompare(b.path))});
fs.mkdirSync(destination);
fs.mkdirSync(registry);
for(const [name,{bytes}] of assets){
 const target=path.join(destination,name);
 fs.mkdirSync(path.dirname(target),{recursive:true});
 fs.writeFileSync(target,bytes,{flag:'wx'});
 if(name.startsWith('lessons/')) fs.writeFileSync(path.join(registry,path.basename(name)),bytes,{flag:'wx'});
}
fs.writeFileSync(path.join(destination,'asset-manifest.json'),manifestBytes,{flag:'wx'});
const staged=readTrialMedia(destination);
const {opening,...unchangedPools}=staged.feedback.pools;
assert.deepEqual(unchangedPools,baseline.feedback.pools);
assert.deepEqual(staged.index.lessons,baseline.index.lessons);
for(const entry of baseline.manifest.files){
 if(!['index.json','feedback-pools.json'].includes(entry.path)){
  assert.deepEqual(readTrialAsset(destination,entry),readTrialAsset(previous,entry));
 }
}
const unchangedFeedbackMp3=new Set(Object.values(unchangedPools).flat().map(clip=>clip.audio.sha256)).size;
const unchangedTeachingMp3=baseline.manifest.files.filter(file=>file.path.endsWith('.mp3')).length-unchangedFeedbackMp3;
assert.equal(unchangedFeedbackMp3,410);
assert.equal(unchangedTeachingMp3,79);
const report={passed:true,revision:catalog.revision,base:baseline.index.revision,unchangedTeachingMp3,unchangedFeedbackMp3,unchangedLessonFiles:3,newOpeningMp3:opening.length,publicFiles:staged.manifest.files.length,
  mediaManifestSha256:sha(manifestBytes),feedbackPools:catalog.feedbackPools};
fs.writeFileSync(path.join(root,'media-assembly.json'),encode(report),{flag:'wx'});
console.log(JSON.stringify(report));
