import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {command,remote,upload} from './remote.mjs';
import {addTrialWakeRoute,addTrialWeatherRoute,rewriteTrialSnippet,trialWakeRoute} from './step-natural-nginx.mjs';
import {checkTrialReleaseScope,formalPilotReleaseRoot,formalPilotRevision,readTrialAsset,readTrialMedia} from './step-trial-public-assets.mjs';

const root=fileURLToPath(new URL('../',import.meta.url));
process.chdir(root);
const args=process.argv.slice(2),options={};
for(let i=0;i<args.length;i++){
  if(args[i]==='--apply')options.apply=true;
  else if(args[i]==='--frontend-only')options.frontendOnly=true;
  else if(['--build','--backend','--media','--verification','--baseline-dir'].includes(args[i]))options[args[i].slice(2)]=path.resolve(args[++i]);
  else throw Error('Unknown publisher option: '+args[i]);
}
for(const name of ['build','backend','media','verification','baseline-dir'])if(!options[name])throw Error('Required --'+name);
const sha=b=>crypto.createHash('sha256').update(b).digest('hex');
const readJSON=async file=>JSON.parse(await fs.readFile(file,'utf8'));
const release=await readJSON(path.join(options.build,'scene-release.json'));
if(!/^step-trial-20261201-v(?:[7-9]|[1-9]\d+)$/.test(release.revision))throw Error('V7-or-newer trial release required');
if(release.revision===formalPilotRevision){
  const expected={build:'web',backend:'backend/candidate-backend.json',media:'media',verification:'evidence/verification.json','baseline-dir':'deploy'};
  for(const [option,relative] of Object.entries(expected)){
    if(await fs.realpath(options[option])!==path.join(formalPilotReleaseRoot,relative))throw Error('Formal pilot release artifacts must stay in the external release root');
  }
}
if(!(await fs.readFile(path.join(options.build,'index.html'),'utf8')).includes('<base href="/scene/step-trial/">'))throw Error('Independent trial base is missing');
for(const name of ['main.dart.js',release.mainFile])if(sha(await fs.readFile(path.join(options.build,name)))!==release.mainSha256)throw Error('Frontend hash mismatch');
const backend=await readJSON(options.backend),verification=await readJSON(options.verification);
if(release.revision===formalPilotRevision&&!options.frontendOnly&&
 (path.dirname(await fs.realpath(backend.directory))!==path.join(formalPilotReleaseRoot,'backend')||
 path.dirname(await fs.realpath(backend.archive))!==path.join(formalPilotReleaseRoot,'backend')))throw Error('Formal pilot backend archive must stay in the external release root');
const {manifest:media,manifestBytes:mediaBytes,index}=readTrialMedia(options.media);
checkTrialReleaseScope(release.revision,index);
if(backend.schema!=='snow-speaks.step-trial-backend/2'||backend.protocol!==2||backend.listen!=='127.0.0.1:5298'||backend.secretsBundled||backend.formalServerBundled||JSON.stringify(backend.frontend)!==JSON.stringify(release))throw Error('Independent backend contract mismatch');
if(sha(await fs.readFile(backend.archive))!==backend.archiveSha256)throw Error('Backend archive mismatch');
for(const entry of backend.files){
  const bytes=await fs.readFile(path.join(backend.directory,entry.path));
  if(bytes.length!==entry.bytes||sha(bytes)!==entry.sha256)throw Error('Backend file differs: '+entry.path);
}
if(!backend.files.some(row=>row.path==='services/trial-readonly-auth.mjs'))throw Error('Readonly auth is required');
if(!verification.passed||verification.releaseMainSha256!==release.mainSha256||verification.mediaManifestSha256!==sha(mediaBytes)||verification.backendContentSha256!==backend.contentSha256)throw Error('Verification must approve these exact frontend, media and backend hashes');
const expectedRegistry=media.files.filter(entry=>entry.path.startsWith('lessons/')).map(entry=>path.basename(entry.path)).sort();
const actualRegistry=(await fs.readdir(path.join(backend.directory,'registry'))).sort();
if(JSON.stringify(actualRegistry)!==JSON.stringify(expectedRegistry))throw Error('Installed registry differs from authorized trial catalog');
for(const entry of media.files){
  for(const directory of [options.media,path.join(options.build,'assets/step-trial')]){
    readTrialAsset(directory,entry);
  }
  if(entry.path.startsWith('lessons/')){
    if(sha(await fs.readFile(path.join(backend.directory,'registry',path.basename(entry.path))))!==entry.sha256)throw Error('Lesson registry version differs from frontend');
  }
}
const neural=await readJSON(path.join(options.build,'trial-runtime-assets.json'));
if(!/^[a-f0-9]{16}$/.test(neural.key)||(await fs.readFile(path.join(options.build,'main.dart.js'),'utf8')).includes(neural.key)===false)throw Error('VAD build key differs');
for(const entry of neural.files){
 const bytes=await fs.readFile(path.join(options.build,'trial-vad',neural.key,entry.name));
 if(bytes.length!==entry.bytes||sha(bytes)!==entry.sha256)throw Error('VAD resource integrity failure');
}
const folder=options['baseline-dir'],baseline=await readJSON(path.join(folder,'remote-baseline.json'));
const protection=await readJSON(path.join(folder,'protection-baseline.json'));
if(options.frontendOnly&&baseline.trialUpgrade?.backendContentSha256!==backend.contentSha256)throw Error('Frontend-only publication must use the exact live backend');
const sameRevision=baseline.trialRelease.revision===release.revision;
const legacy=baseline.protection??baseline;
const snippet='/etc/nginx/snippets/pillrill-glb-teaching.conf';
const wakeRouting=release.revision==='step-trial-20261201-v43'&&
  ['step-trial-20261201-v42','step-trial-20261201-v43'].includes(baseline.trialRelease.revision)&&
  !options.frontendOnly&&!!baseline.trialUpgrade&&
  baseline.trialUpgrade.backendContentSha256!==backend.contentSha256&&
  backend.files.some(row=>row.path==='services/trial-wake-http.mjs')&&
  !baseline.nginx[snippet].includes(trialWakeRoute);
if(sameRevision&&((!options.frontendOnly&&!wakeRouting)||baseline.trialRelease.mainSha256===release.mainSha256))throw Error('A same-revision publication requires a new frontend and the installed backend or the isolated V43 wake upgrade');
const weatherRouting=release.revision==='step-trial-20261201-v27'&&baseline.trialRelease.revision==='step-trial-20261201-v26';
if(weatherRouting&&(!baseline.trialUpgrade||options.frontendOnly))throw Error('Weather requires the isolated V26 backend upgrade');
const nginx=weatherRouting?addTrialWeatherRoute(baseline.nginx[snippet]):
  wakeRouting?addTrialWakeRoute(baseline.nginx[snippet]):
  baseline.trialUpgrade?baseline.nginx[snippet]:rewriteTrialSnippet(baseline.nginx[snippet]);
const closed=rewriteTrialSnippet(wakeRouting?nginx:baseline.nginx[snippet],{closed:true});
const inventory=[];
async function walk(directory,relative=''){
  for(const entry of (await fs.readdir(directory,{withFileTypes:true})).sort((a,b)=>a.name.localeCompare(b.name))){
    const rel=relative?relative+'/'+entry.name:entry.name,absolute=path.join(directory,entry.name);
    if(entry.isDirectory())await walk(absolute,rel);
    else if(entry.isFile()){
      const bytes=await fs.readFile(absolute);inventory.push({path:rel,bytes:bytes.length,sha256:sha(bytes)});
    }else throw Error('Symlinks are not allowed in the candidate web archive');
  }
}
await walk(options.build);
const webArchive=path.join(folder,'web.tar.gz');
await command('tar',['-czf',webArchive,'-C',options.build,'.']);
const manifest={schema:'snow-speaks.step-natural-publication/1',release,backend,media:media.files,neural,
  nicknameCacheOnly:false,weatherRouting,wakeRouting,frontendOnly:options.frontendOnly===true,
  trialUpgrade:baseline.trialUpgrade??null,
  verification,webFiles:inventory,webArchiveSha256:sha(await fs.readFile(webArchive)),
  baseline:{...protection,formalTree:baseline.formalTree,trialRelease:baseline.trialRelease,
    certificates:baseline.protection?.certificates??legacy.certificates,dataTree:legacy.dataTree,dependencies:legacy.dependencies,modelCors:legacy.modelCors},
  snippetPath:snippet,nginxOriginal:baseline.nginx[snippet],nginxCandidate:nginx,nginxClosed:closed,
  intentionalConfigurationChanges:weatherRouting||wakeRouting||!baseline.trialUpgrade?[snippet]:[],formalStaticAndBackendChangesAllowed:false};
await fs.writeFile(path.join(folder,'publication-manifest.json'),JSON.stringify(manifest,null,2)+'\n');
await fs.writeFile(path.join(folder,'nginx.candidate.conf'),nginx);
await fs.writeFile(path.join(folder,'nginx.closed.conf'),closed);
const summary={prepared:true,revision:release.revision,mainSha256:release.mainSha256,backendContentSha256:backend.contentSha256,mediaManifestSha256:sha(mediaBytes),webFiles:inventory.length,formalFiles:baseline.formalTree.files,trialPort:5298,applied:false};
if(!options.apply){console.log(JSON.stringify(summary));process.exit(0);}
const id=release.revision+'-'+backend.contentSha256.slice(0,12)+
  (sameRevision?'-'+release.mainSha256.slice(0,12):'');
const destination='/root/snow-step-natural-'+id;
await remote(`set -eu\ntest ! -L '${destination}'\ninstall -d -m 700 '${destination}'`,'snow-step-natural-stage-directory');
// The upload helper grants one short-lived key and removes it in finally;
// concurrent invocations would race, so this is deliberately one serial batch.
await upload([[webArchive,destination+'/web.tar.gz'],
  ...(!options.frontendOnly?[[backend.archive,destination+'/backend.tar.gz']]:[]),
  [path.join(folder,'publication-manifest.json'),destination+'/manifest.json'],
  [path.join(root,'tools/apply-step-natural-trial.py'),destination+'/apply.py']]);
const output=await remote(`set -eu\npython3 '${destination}/apply.py' '${destination}'`,'snow-step-natural-isolated-publication');
const report=JSON.parse(output.trim());
await fs.writeFile(path.join(folder,'published.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify(report));
