// Pinned, same-origin runtime assets. No runtime CDN or floating model version.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {execFileSync} from 'node:child_process';
const output=path.resolve('scene-preview/web/trial-vad');
const work=path.resolve('work/vad-download');
await fs.mkdir(output,{recursive:true});await fs.mkdir(work,{recursive:true});
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const tarUrl='https://registry.npmjs.org/onnxruntime-web/-/onnxruntime-web-1.20.1.tgz';
const integrity='TePF6XVpLL1rWVMIl5Y9ACBQcyCNFThZON/jgElNd9Txb73CIEGlklhYR3UEr1cp5r0rbGI6nDwwrs79g7WjoA==';
let archive;
try{archive=await fs.readFile(path.join(work,'ort.tgz'));}catch{
 const response=await fetch(tarUrl);if(!response.ok)throw Error('ONNX Runtime download failed');
 archive=Buffer.from(await response.arrayBuffer());
}
if(crypto.createHash('sha512').update(archive).digest('base64')!==integrity)throw Error('Pinned ONNX Runtime package integrity mismatch');
await fs.writeFile(path.join(work,'ort.tgz'),archive);
execFileSync('tar',['-xzf',path.join(work,'ort.tgz'),'-C',work]);
const files=[];
for(const name of ['ort.wasm.min.js','ort-wasm-simd-threaded.mjs','ort-wasm-simd-threaded.wasm']){
 const bytes=await fs.readFile(path.join(work,'package/dist',name));await fs.writeFile(path.join(output,name),bytes);
 files.push({name,bytes:bytes.length,sha256:sha(bytes),source:tarUrl});
}
const commit='6478567951ae5c9979ad7b234185b5515f4be7a1';
for(const [name,url] of [
 ['silero_vad.onnx',`https://raw.githubusercontent.com/snakers4/silero-vad/${commit}/src/silero_vad/data/silero_vad.onnx`],
 ['SILERO-LICENSE.txt',`https://raw.githubusercontent.com/snakers4/silero-vad/${commit}/LICENSE`],
 ['ONNXRUNTIME-LICENSE.txt','https://cdn.jsdelivr.net/gh/microsoft/onnxruntime@v1.20.1/LICENSE'],
 ['ONNXRUNTIME-ThirdPartyNotices.txt','https://cdn.jsdelivr.net/gh/microsoft/onnxruntime@v1.20.1/ThirdPartyNotices.txt'],
]){
 const result=await fetch(url);if(!result.ok)throw Error('VAD asset download failed: '+name);
 const bytes=Buffer.from(await result.arrayBuffer());await fs.writeFile(path.join(output,name),bytes);
 files.push({name,bytes:bytes.length,sha256:sha(bytes),source:url});
}
await fs.writeFile(path.join(output,'sources.json'),JSON.stringify({schema:'snow-speaks.trial-vad-assets/1',
 sileroVersion:'5.1.2',sileroCommit:commit,onnxRuntimeVersion:'1.20.1',onnxRuntimePackageSha512:integrity,
 sampleRate:16000,frameSamples:512,contextSamples:64,stateShape:[2,1,128],licenses:'MIT',files},null,2)+'\n');
console.log(JSON.stringify({output,files:files.length,bytes:files.reduce((sum,item)=>sum+item.bytes,0)}));
