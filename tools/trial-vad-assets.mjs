import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
const root=fileURLToPath(new URL('../',import.meta.url));
const hash=value=>crypto.createHash('sha256').update(value).digest('hex');
export function trialVadAssets(){
 const directory=path.join(root,'scene-preview/web/trial-vad');
 const files=fs.readdirSync(directory,{withFileTypes:true}).map(entry=>{
  if(!entry.isFile()||!/^[A-Za-z0-9_.-]+$/.test(entry.name))throw Error('Unexpected neural resource');
  const bytes=fs.readFileSync(path.join(directory,entry.name));
  return {name:entry.name,bytes:bytes.length,sha256:hash(bytes)};
 }).sort((a,b)=>a.name.localeCompare(b.name,'en'));
 const source=JSON.parse(fs.readFileSync(path.join(directory,'sources.json')));
 for(const item of source.files){
  const file=files.find(candidate=>candidate.name===item.name);
  if(!file||file.bytes!==item.bytes||file.sha256!==item.sha256)throw Error('Pinned neural dependency differs: '+item.name);
 }
 const key=hash(JSON.stringify(files)).slice(0,16);
 return {directory,key,files,silero:source.sileroVersion,onnxRuntime:source.onnxRuntimeVersion};
}
if(path.resolve(process.argv[1]??'')===fileURLToPath(import.meta.url)){
 const assets=trialVadAssets();
 console.log(process.argv.includes('--key')?assets.key:JSON.stringify(assets,null,2));
}
