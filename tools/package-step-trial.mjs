import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {gzipSync} from 'node:zlib';
import {fileURLToPath} from 'node:url';
import {packageSceneWeb} from './package-scene-web.mjs';
import {trialVadAssets} from './trial-vad-assets.mjs';
import {stepLessonContract} from './step-lesson-contract.mjs';
import {checkTrialReleaseScope,formalPilotReleaseRoot,formalPilotRevision,readTrialAsset,readTrialMedia} from './step-trial-public-assets.mjs';

const root=fileURLToPath(new URL('../',import.meta.url));
if(!process.argv[2]||!process.argv[3]||!process.argv[4])throw Error('Provide revision, a fresh mutable build directory and an explicit verified media directory. Never package in a frozen published baseline.');
const build=path.resolve(process.argv[3]);
const media=path.resolve(process.argv[4]);
const revision=process.argv[2];
if(/[/\\]work[/\\](?:v(?:9|10|11)-20261202|formal-classroom-web-v9|step-natural-20261201)(?:[/\\]|$)/.test(build))throw Error('Published baseline is immutable; copy the frontend to a fresh candidate directory first.');
if(!/^step-trial-20261201-v[1-9]\d*$/.test(revision))throw Error('Unexpected trial revision');
const neuralUpgrade=Number(revision.split('-v').at(-1))>=4;
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
if(!fs.readFileSync(path.join(build,'index.html'),'utf8').includes('<base href="/scene/step-trial/">'))throw Error('Unexpected build');
const resolvedBuild=fs.realpathSync(build),formalPilot=revision===formalPilotRevision;
if(!fs.lstatSync(build).isDirectory())throw Error('Trial build must be a real directory');
if(formalPilot){
 if(resolvedBuild!==path.join(formalPilotReleaseRoot,'web')||fs.realpathSync(media)!==path.join(formalPilotReleaseRoot,'media'))throw Error('Keep the formal pilot Web and media in the external trial release root');
}else if(!resolvedBuild.startsWith(fs.realpathSync(path.join(root,'work'))+path.sep)){
 throw Error('Legacy trial build must be under App work');
}
if(fs.existsSync(path.join(build,'assets/step-trial')))throw Error('Expected a fresh trial Web build');
const {manifest:mediaManifest,index,feedback}=readTrialMedia(media);
checkTrialReleaseScope(revision,index);
if (index.revision !== undefined && index.revision !== revision) throw Error('Trial media revision differs from the Web build');
const trialFiles=mediaManifest.files;
const stagedAssets=trialFiles.map(file=>{
 const bytes=readTrialAsset(media,file);
 if(file.path.startsWith('lessons/')){
  const contract=stepLessonContract(JSON.parse(bytes), {sharedFeedback: !!feedback});
  if(!contract.passed)throw Error('Complete demonstration or lesson contract missing: '+JSON.stringify(contract.errors));
 }
 return {file,bytes};
});

// Generated asset manifests contain strings, lists and maps for this app.
// Prune retired lesson/image entries in this isolated output, never in source.
function codecRead(bytes){
 let at=0;
 const size=()=>{const n=bytes[at++];if(n<254)return n;if(n===254){const v=bytes.readUInt16LE(at);at+=2;return v;}const v=bytes.readUInt32LE(at);at+=4;return v;};
 const read=()=>{const type=bytes[at++];if(type===0)return null;if(type===1)return true;if(type===2)return false;
  if(type===7){const n=size(),v=bytes.subarray(at,at+n).toString('utf8');at+=n;return v;}
  if(type===12)return Array.from({length:size()},read);
  if(type===13){const out={};for(let n=size();n>0;n--)out[read()]=read();return out;}
  throw Error('Unsupported manifest value '+type);
 };const value=read();if(at!==bytes.length)throw Error('Manifest trailing bytes');return value;
}
function codecWrite(value){
 const chunks=[];
 const size=n=>{if(n<254)chunks.push(Buffer.from([n]));else if(n<=65535){const b=Buffer.alloc(3);b[0]=254;b.writeUInt16LE(n,1);chunks.push(b);}else{const b=Buffer.alloc(5);b[0]=255;b.writeUInt32LE(n,1);chunks.push(b);}};
 const write=v=>{if(v===null){chunks.push(Buffer.from([0]));return;}
  if(typeof v==='boolean'){chunks.push(Buffer.from([v?1:2]));return;}
  if(typeof v==='string'){const b=Buffer.from(v);chunks.push(Buffer.from([7]));size(b.length);chunks.push(b);return;}
  if(Array.isArray(v)){chunks.push(Buffer.from([12]));size(v.length);for(const x of v)write(x);return;}
  chunks.push(Buffer.from([13]));const entries=Object.entries(v);size(entries.length);for(const [k,x]of entries){write(k);write(x);}
 };write(value);return Buffer.concat(chunks);
}
const manifestPath=path.join(build,'assets/AssetManifest.bin');
const manifest=codecRead(fs.readFileSync(manifestPath));
for(const key of Object.keys(manifest)){
 if(key.startsWith('assets/guided/')||key.startsWith('assets/avatar/images/'))delete manifest[key];
}
const encoded=codecWrite(manifest);
if(JSON.stringify(codecRead(encoded))!==JSON.stringify(manifest))throw Error('Manifest round trip failed');
fs.writeFileSync(manifestPath,encoded);
fs.writeFileSync(manifestPath+'.json',JSON.stringify(encoded.toString('base64')));
for(const name of ['assets/assets/guided','assets/assets/avatar/images','voice-review.html']){
 const target=path.resolve(build,name);
 if(!target.startsWith(build+path.sep))throw Error('Unsafe generated path');
 if(fs.existsSync(target)){
  if(fs.lstatSync(target).isSymbolicLink()||!fs.realpathSync(target).startsWith(fs.realpathSync(build)+path.sep))throw Error('Unsafe generated target');
  fs.rmSync(target,{recursive:true});
 }
}
for(const {file,bytes} of stagedAssets){
 const target=path.join(build,'assets/step-trial',file.path);
 fs.mkdirSync(path.dirname(target),{recursive:true});fs.writeFileSync(target,bytes);
}
for(const name of fs.readdirSync(build)){
 if(/^(?:main\.[a-f0-9]{16}\.dart\.js|flutter_bootstrap\.[a-f0-9]{16}\.js|index\.[a-f0-9]{16}\.html)(?:\.gz)?$/.test(name)){
  fs.unlinkSync(path.join(build,name));
 }
}
if(neuralUpgrade){
 const resources=trialVadAssets();
 if(!fs.readFileSync(path.join(build,'main.dart.js'),'utf8').includes(resources.key))throw Error('Build neural asset key differs from source; rebuild required');
 const target=path.resolve(build,'trial-vad',resources.key);
 if(!target.startsWith(path.resolve(build,'trial-vad')+path.sep))throw Error('Unsafe neural resource path');
 fs.mkdirSync(target,{recursive:true});
 for(const file of resources.files){
  fs.copyFileSync(path.join(resources.directory,file.name),path.join(target,file.name));
  if(/\.(onnx|mjs)$/.test(file.name)){
   const filePath=path.join(target,file.name);
   fs.writeFileSync(filePath+'.gz',gzipSync(fs.readFileSync(filePath),{level:6}));
   const stat=fs.statSync(filePath);fs.utimesSync(filePath+'.gz',stat.atime,stat.mtime);
  }
  const flat=path.join(build,'trial-vad',file.name);
  if(fs.existsSync(flat)){
   if(sha(fs.readFileSync(flat))!==file.sha256)throw Error('Stale generated neural file');
   fs.unlinkSync(flat);
  }
 }
 fs.writeFileSync(path.join(build,'trial-runtime-assets.json'),JSON.stringify(resources, (key,value)=>key==='directory'?undefined:value,2)+'\n');
}
const release=packageSceneWeb(path.join(root,'scene-preview'),revision,build,'/scene/step-trial/');
// This independent worker retires only its own registration and touches no
// formal app cache. It is not a course or account-data migration.
const worker="self.addEventListener('install',e=>e.waitUntil(self.skipWaiting()));\nself.addEventListener('activate',e=>e.waitUntil(self.registration.unregister()));\n";
for(const name of ['flutter_service_worker.js','retire_service_worker.js'])fs.writeFileSync(path.join(build,name),worker);
const releaseSummary=formalPilot?path.join(formalPilotReleaseRoot,'frontend-release.json'):path.join(root,'work/step-trial-candidate.json');
fs.writeFileSync(releaseSummary,JSON.stringify(release,null,2)+'\n');
if(neuralUpgrade){
 const resources=trialVadAssets();
 for(const file of resources.files){
  const bytes=fs.readFileSync(path.join(build,'trial-vad',resources.key,file.name));
  if(bytes.length!==file.bytes||sha(bytes)!==file.sha256)throw Error('Neural VAD resource integrity failure: '+file.name);
 }
 if(!fs.existsSync(path.join(build,'trial-vad',resources.key,'neural-vad-worker.js')))throw Error('Missing isolated VAD worker');
}
console.log(JSON.stringify({...release,legacyLessonsAndImagesBundled:false,trialMediaFiles:trialFiles.length,
 trialEffectFiles:Object.keys(feedback?.effects??{}).length},null,2));
