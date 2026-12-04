// Read-only integrity check. Never starts services, produces media or calls cloud APIs.
import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';import assert from 'node:assert/strict';import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import {formalPilotIds,formalPilotRevision} from './step-trial-public-assets.mjs';
const app=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..'),base=path.resolve(app,'..');
const read=p=>JSON.parse(fs.readFileSync(p));const sha=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const docs=path.join(app,'docs/current'),allow=read(path.join(docs,'ASSET_ALLOWLIST.json'));
const rows=fs.readFileSync(path.join(docs,'protected-assets.sha256.jsonl'),'utf8').trim().split('\n').map(JSON.parse),formal=read(path.join(docs,'formal-assets.sha256.json'));
for(const row of rows){const file=path.resolve(base,row.repo,row.path);assert.equal(fs.statSync(file).size,row.bytes,'Size changed: '+file);assert.equal(sha(file),row.sha256,'Protected asset changed: '+file);}
for(const row of formal.found){assert.equal(fs.statSync(row.path).size,row.bytes,'Formal size changed: '+row.path);assert.equal(sha(row.path),row.sha256,'Formal asset changed: '+row.path);}
for(const link of allow.links){const p=path.join(base,link.repo,link.path);assert(fs.lstatSync(p).isSymbolicLink(),'Missing Junction '+p);assert.equal(fs.realpathSync(p).replaceAll('\\','/'),link.resolved.replaceAll('\\','/'));}
for(const group of allow.hardlinks){let identity;for(const row of group){const p=path.join(base,row.repo,row.path),s=fs.statSync(p,{bigint:true}),id=s.dev+':'+s.ino;identity??=id;assert.equal(id,identity,'Hardlink identity changed');assert(s.nlink>=2n);}}
const current=read(path.join(app,'records/development-live/step-trial-current.json'));
const trialRevision=current.release.revision??current.release;
const pilotRevisions=['step-trial-20261201-v12','step-trial-20261201-v13','step-trial-20261201-v14','step-trial-20261201-v15','step-trial-20261201-v16','step-trial-20261201-v17','step-trial-20261201-v18','step-trial-20261201-v19','step-trial-20261201-v20','step-trial-20261201-v21','step-trial-20261201-v22','step-trial-20261201-v23','step-trial-20261201-v24',formalPilotRevision];
assert(['step-trial-20261201-v11',...pilotRevisions].includes(trialRevision),'Unrecognized isolated trial');
if(pilotRevisions.includes(trialRevision)){
  const versions=current.backend.exactRegistryVersions;
  assert.deepEqual(Object.keys(versions).sort(),trialRevision==='step-trial-20261201-v15'?['U01-01']:formalPilotIds);
  assert(Object.values(versions).every(version=>/^[a-f0-9]{64}$/.test(version)),'Invalid formal pilot registry hash');
  assert(current.rollout.bulkProductionPaused&&current.rollout.automationPaused,'Pilot must keep broader production paused');
}
const catalog=read(path.join(base,'server/data/guided/published-courses.json'));assert.equal(catalog.courses.length,723);assert.equal(catalog.courses.filter(c=>c.status==='published').length,57);
const design=read(path.join(base,'server/data/guided/design-source.json'));assert.equal(design.lessons.length,723);
for(const repo of ['scene-preview','server','admin'])assert.equal(execFileSync('git',['branch','--format=%(refname:short)'],{cwd:path.join(base,repo),encoding:'utf8'}).trim(),'main','Only main may remain');
for(const archive of allow.archives)assert.equal(execFileSync('git',['rev-parse',archive.tag+'^{commit}'],{cwd:path.join(base,archive.repo),encoding:'utf8'}).trim(),archive.commit,'Immutable archive tag changed');
const media=read(path.join(base,'media/step-v11/asset-manifest.json'));assert.equal(media.files.filter(f=>f.path.startsWith('media/')).length,121);
console.log(JSON.stringify({passed:true,protectedFiles:rows.length,formalFiles:formal.found.length,catalog:723,published:57,pending:666,mainOnly:true,archivesVerified:allow.archives.length,canonicalMedia:121,junctions:allow.links.length,hardlinkGroups:allow.hardlinks.length,onlineWrites:0}));
