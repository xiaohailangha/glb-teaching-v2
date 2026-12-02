// Read-only integrity check. Never starts services, produces media or calls cloud APIs.
import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';import assert from 'node:assert/strict';import {fileURLToPath} from 'node:url';
const app=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..'),base=path.resolve(app,'..');
const read=p=>JSON.parse(fs.readFileSync(p));const sha=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const docs=path.join(app,'docs/current'),allow=read(path.join(docs,'ASSET_ALLOWLIST.json'));
const rows=fs.readFileSync(path.join(docs,'protected-assets.sha256.jsonl'),'utf8').trim().split('\n').map(JSON.parse),formal=read(path.join(docs,'formal-assets.sha256.json'));
for(const row of rows){const file=path.resolve(base,row.repo,row.path);assert.equal(fs.statSync(file).size,row.bytes,'Size changed: '+file);assert.equal(sha(file),row.sha256,'Protected asset changed: '+file);}
for(const row of formal.found){assert.equal(fs.statSync(row.path).size,row.bytes,'Formal size changed: '+row.path);assert.equal(sha(row.path),row.sha256,'Formal asset changed: '+row.path);}
for(const link of allow.links){const p=path.join(base,link.repo,link.path);assert(fs.lstatSync(p).isSymbolicLink(),'Missing Junction '+p);assert.equal(fs.realpathSync(p).replaceAll('\\','/'),link.resolved.replaceAll('\\','/'));}
for(const group of allow.hardlinks){let identity;for(const row of group){const p=path.join(base,row.repo,row.path),s=fs.statSync(p,{bigint:true}),id=s.dev+':'+s.ino;identity??=id;assert.equal(id,identity,'Hardlink identity changed');assert(s.nlink>=2n);}}
const current=read(path.join(app,'records/development-live/step-trial-current.json'));
assert.equal(current.release.revision??current.release,'step-trial-20261201-v11');
const catalog=read(path.join(base,'server/data/guided/published-courses.json'));assert.equal(catalog.courses.length,723);assert.equal(catalog.courses.filter(c=>c.status==='published').length,57);
console.log(JSON.stringify({passed:true,protectedFiles:rows.length,formalFiles:formal.found.length,catalog:723,published:57,pending:666,junctions:allow.links.length,hardlinkGroups:allow.hardlinks.length,onlineWrites:0}));
