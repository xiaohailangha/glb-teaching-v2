// Assemble approved formal media into a fresh local build. Never edits the library.
import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';import{fileURLToPath}from'node:url';
const app=fileURLToPath(new URL('../',import.meta.url)),project=path.resolve(app,'..');
const manifest=JSON.parse(fs.readFileSync(path.join(app,'docs/current/formal-assets.sha256.json')));
const sha=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const build=process.argv[2]&&path.resolve(process.argv[2]),verifyOnly=process.argv.includes('--verify-only');
if(!verifyOnly&&(!build||!build.startsWith(path.join(app,'work')+path.sep)||/[/\\](?:v11-20261202|formal-classroom-web-v9)(?:[/\\]|$)/.test(build)))throw Error('Provide a fresh App/work build directory or --verify-only');
for(const row of manifest.found){
 const source=path.resolve(row.path);
 if(!source.startsWith(path.join(project,'media','formal-57')+path.sep)||sha(source)!==row.sha256)throw Error('Formal library hash mismatch '+row.ref);
 if(!/^assets\/guided\/(?:published\/)?[A-Za-z0-9_][A-Za-z0-9_.-]*\.(?:json|mp3|wav)$/.test(row.ref))throw Error('Unsafe formal asset reference');
 if(!verifyOnly){const destination=path.join(build,'assets',row.ref);fs.mkdirSync(path.dirname(destination),{recursive:true});fs.copyFileSync(source,destination);if(sha(destination)!==row.sha256)throw Error('Staged file differs');}
}
console.log(JSON.stringify({passed:true,formalCourses:57,files:manifest.found.length,verifyOnly,libraryWritten:false}));
