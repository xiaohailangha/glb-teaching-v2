import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
function git(args,input){const r=spawnSync('git',args,{input,maxBuffer:128*1024*1024});if(r.status!==0)throw Error('Git index inspection failed');return r.stdout;}
const forbidden=[];
for(const file of fs.existsSync('.secrets') ? fs.readdirSync('.secrets') : []){
 if(!file.endsWith('.json'))continue;
 try{
  const visit=(value,key='')=>{
   if(typeof value==='string'&&/secret(id|key)|password|token|private.?key/i.test(key)&&value.length>=12)forbidden.push(Buffer.from(value));
   else if(value&&typeof value==='object')for(const [k,v]of Object.entries(value))visit(v,k);
  };
  visit(JSON.parse(fs.readFileSync('.secrets/'+file,'utf8').replace(/^\uFEFF/,'')));
 }catch{/* Non-JSON local credentials are excluded by path and private-key markers. */}
}
const files=git(['diff','--cached','--name-only','--diff-filter=ACMR','-z']).toString('utf8').split('\0').filter(Boolean);
let bytes=0;
if(files.some(file=>/[\r\n]/.test(file)))throw Error('Ambiguous staged filename');
for(const file of files){
 if(/(^|\/)(\.secrets|node_modules|\.dart_tool|work|outputs)(\/|$)|\.(apk|aab|jks|keystore|p12|pem|key)$/.test(file))throw Error('Private or generated file staged: '+file);
}
// Read sizes first so a large commit never fills one aggregate stdout buffer.
const metadata=files.length?git(['cat-file','--batch-check'],files.map(file=>':'+file).join('\n')+'\n').toString('utf8').trimEnd().split('\n'):[];
const entries=files.map((file,index)=>{
 const [oid,type,length]=metadata[index].split(' '),size=Number(length);
 if(type!=='blob'||!Number.isSafeInteger(size)||size<0)throw Error('Invalid Git index object');
 if(size>50*1024*1024)throw Error('Large non-LFS blob staged: '+file);
 return {file,oid,size};
});
for(let next=0;next<entries.length;){
 const batch=[];let batchBytes=0;
 while(next<entries.length&&(batch.length===0||batchBytes+entries[next].size+128<=32*1024*1024)){
  const entry=entries[next++];batch.push(entry);batchBytes+=entry.size+128;
 }
 const objects=git(['cat-file','--batch'],batch.map(entry=>':'+entry.file).join('\n')+'\n');
 let cursor=0;
 for(const {file,oid,size:expectedSize} of batch){
 const lineEnd=objects.indexOf(10,cursor),header=objects.subarray(cursor,lineEnd).toString().split(' '),size=Number(header[2]);
 if(lineEnd<0||header[0]!==oid||header[1]!=='blob'||size!==expectedSize)throw Error('Invalid Git index object');
 const start=lineEnd+1,end=start+size;if(end>=objects.length||objects[end]!==10)throw Error('Incomplete Git index object');
 const data=objects.subarray(start,end);cursor=end+1;bytes+=data.length;
 if(forbidden.some(secret=>data.includes(secret))||/-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----/.test(data.toString('utf8')))throw Error('Credential material detected in staged file: '+file);
 }
 if(cursor!==objects.length)throw Error('Unexpected Git index object data');
}
console.log(JSON.stringify({stagedFiles:files.length,stagedBytes:bytes,credentialScan:'passed',secretValuesPrinted:false}));
