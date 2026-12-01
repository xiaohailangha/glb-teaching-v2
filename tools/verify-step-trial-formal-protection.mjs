import fs from 'node:fs/promises';
import path from 'node:path';
import {remote} from './remote.mjs';

if(!process.argv[2]||!process.argv[3])throw Error('Usage: node tools/verify-step-trial-formal-protection.mjs <baseline.json> <report.json>');
const baseline=JSON.parse(await fs.readFile(process.argv[2],'utf8'));
const current=JSON.parse(await fs.readFile('records/development-live/step-trial-current.json','utf8'));
const expected={formalTree:baseline.formalTree,backendFiles:baseline.backendFiles,model:baseline.model,release:current.release};
const result=await remote(`python3 <<'SNOW_FORMAL_READ_ONLY'
import pathlib,hashlib,json,os,urllib.request,urllib.error
expected=json.loads(r'''${JSON.stringify(expected)}''')
root=pathlib.Path('/opt/glb-teaching');scene=root/'build/web/scene'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
rows=[];size=0
for p in sorted(scene.rglob('*')):
 rel=p.relative_to(scene).as_posix()
 if rel=='step-trial' or rel.startswith('step-trial/'):continue
 if p.is_symlink():rows.append([rel,'symlink',os.readlink(p)])
 elif p.is_file():
  n=p.stat().st_size;size+=n;rows.append([rel,n,sha(p)])
tree=dict(files=len(rows),bytes=size,sha256=hashlib.sha256(json.dumps(rows,separators=(',',':'),ensure_ascii=False).encode()).hexdigest())
assert tree==expected['formalTree'],'Formal static tree changed'
assert all(sha(pathlib.Path(name))==digest for name,digest in expected['backendFiles'].items()),'Installed API or Nginx changed'
models={}
for kind in ['scene','model']:
 try:data=json.loads(urllib.request.urlopen('http://127.0.0.1:5296/api/assets/'+kind+'-manifest',timeout=15).read())
 except urllib.error.HTTPError as e:models[kind]=dict(status=e.code);continue
 stable={key:data[key] for key in ['version','revision','size','chunkSize'] if key in data};stable['parts']=[{key:p[key] for key in ['size','sha256'] if key in p} for p in data.get('parts',[])]
 models[kind]=dict(revision=data.get('revision'),size=data.get('size'),parts=len(stable['parts']),contentContractSha256=hashlib.sha256(json.dumps(stable,sort_keys=True).encode()).hexdigest())
assert models==expected['model'],'Model content contract changed'
trial=json.loads((scene/'step-trial/scene-release.json').read_text())
assert trial==expected['release'],'Live trial changed during candidate work'
print(json.dumps(dict(passed=True,readOnly=True,formalTree=tree,installedBackendAndNginxFiles=len(expected['backendFiles']),installedBackendAndNginxUnchanged=True,modelContractUnchanged=True,liveTrialRevision=trial['revision'],candidatePublished=False)))
SNOW_FORMAL_READ_ONLY`,'snow-step-candidate-formal-protection');
const report=JSON.parse(result.trim());
await fs.writeFile(path.resolve(process.argv[3]),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify(report));
