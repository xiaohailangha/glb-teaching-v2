import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {performance} from 'node:perf_hooks';
const directory=new URL('../scene-preview/web/trial-vad/',import.meta.url);
const bytesFixture=Uint8Array.of(12,25,38,51);
const defaultFetch=async()=>({ok:true,status:200,arrayBuffer:async()=>bytesFixture.buffer});
test('model-only rearm is an inference queue barrier and never duplicates or drops PCM',async()=>{
 let releaseFirst;
 const first=new Promise(resolve=>releaseFirst=resolve),feeds=[],messages=[];
 const session={async run(input){
   feeds.push({state:input.state.data[0],first:input.input.data[64]});
   if(feeds.length===1)await first;
   return {stateN:{data:new Float32Array(256).fill(input.state.data[0]+1)},output:{data:Float32Array.of(.7)}};
 }};
 const context=vm.createContext({self:{location:{href:new URL('neural-vad-worker.js',directory).href}},performance,URL,AbortController,fetch:defaultFetch,setTimeout,clearTimeout,
  postMessage:message=>messages.push(message),close:()=>{},
  ort:{env:{wasm:{}},Tensor:class{constructor(type,data,dims){this.data=data;this.dims=dims;}},InferenceSession:{async create(){return session;}}},
 });
 context.importScripts=(name)=>{if(name==='./ort.wasm.min.js')return;vm.runInContext(fs.readFileSync(new URL(name,directory),'utf8'),context);};
 vm.runInContext(fs.readFileSync(new URL('neural-vad-worker.js',directory),'utf8'),context);
 await new Promise(resolve=>setImmediate(resolve));
 await context.self.onmessage({data:{type:'reset',generation:1}});
 const bytes=new Uint8Array(2048);new DataView(bytes.buffer).setInt16(0,123,true);
 await context.self.onmessage({data:{type:'pcm',generation:1,pcm:bytes,capturedEndMs:64}});
 await context.self.onmessage({data:{type:'rearm',generation:1,atSample:512,reason:'listen'}});
 assert.equal(messages.filter(m=>m.type==='frame').length,0);
 releaseFirst();
 for(let n=0;n<50&&messages.filter(m=>m.type==='frame').length<2;n++)await new Promise(resolve=>setImmediate(resolve));
 const frames=messages.filter(m=>m.type==='frame'),rearms=messages.filter(m=>m.type==='model-rearmed');
 assert.equal(frames.length,2);assert.equal(frames.reduce((n,f)=>n+f.pcm.byteLength,0),2048);
 assert.deepEqual(frames.map(f=>f.capturedEndMs),[32,64]);
 assert.deepEqual(frames.map(f=>f.capturedEndSamples),[512,1024]);
 assert.equal(rearms.length,1);assert.equal(rearms[0].primedFrames,0);
 assert.equal(frames[0].modelEpoch,0);assert.equal(frames[1].modelEpoch,1);
 assert.equal(feeds.length,2);assert.deepEqual(feeds.map(f=>f.state),[0,0]);
});

async function workerHarness({create,close=()=>{},fetch=defaultFetch,backoffs=[]}={}){
 const timers=new Set();
 function schedule(callback,ms){
   if(ms===6500)return setTimeout(callback,ms);
   backoffs.push(ms);
   const token={};
   timers.add(token);
   queueMicrotask(()=>{if(timers.delete(token))callback();});
   return token;
 }
 function cancel(token){ if(!timers.delete(token))clearTimeout(token); }
 const messages=[];
 const session={async run(input){return {stateN:{data:new Float32Array(256)},output:{data:Float32Array.of(.8)}};}};
 const context=vm.createContext({self:{location:{href:new URL('neural-vad-worker.js',directory).href}},performance,URL,AbortController,fetch,setTimeout:schedule,clearTimeout:cancel,
  postMessage:message=>messages.push(message),close,
  ort:{env:{wasm:{}},Tensor:class{constructor(type,data,dims){this.data=data;this.dims=dims;}},InferenceSession:{create:create??(async()=>session)}}});
 context.importScripts=name=>{if(name!=='./ort.wasm.min.js')vm.runInContext(fs.readFileSync(new URL(name,directory),'utf8'),context);};
 vm.runInContext(fs.readFileSync(new URL('neural-vad-worker.js',directory),'utf8'),context);
 await new Promise(resolve=>setImmediate(resolve));
 const send=data=>context.self.onmessage({data});
 const flush=async count=>{for(let i=0;i<100&&messages.filter(m=>m.type==='frame').length<count;i++)await new Promise(resolve=>setImmediate(resolve));};
 return {messages,send,flush};
}

test('wall-clock jumps and resampling packet sizes cannot extend a 180ms sample guard',async()=>{
 const h=await workerHarness();
 await h.send({type:'reset',generation:1});
 await h.send({type:'protect',generation:1,untilSample:2880});
 const lengths=[512,768,256,2048],walls=[100000,100000-900000,100000+7200000,100000-86400000];
 for(let i=0;i<lengths.length;i++){
  await h.send({type:'pcm',generation:1,pcm:new Uint8Array(lengths[i]*2),capturedEndMs:walls[i]});
 }
 await h.flush(7);
 const frames=h.messages.filter(m=>m.type==='frame');
 assert.deepEqual(frames.map(m=>m.capturedEndSamples),[512,1024,1536,2048,2560,3072,3584]);
 assert(frames.slice(0,5).every(m=>m.probability===0));
 assert(frames.slice(5).every(m=>m.probability>.7));
 assert.equal(frames.reduce((n,m)=>n+m.pcm.byteLength,0),7168);
});

test('each worker initializes one memory-bounded ONNX session and reuses it across course resets',async()=>{
 let creates=0,releases=0,closes=0;
 const h=await workerHarness({
  create:async(bytes,options)=>{
   creates++;
   assert.deepEqual(Array.from(bytes),Array.from(bytesFixture));
   assert.deepEqual(Array.from(options.executionProviders),['wasm']);
   assert.equal(options.enableCpuMemArena,false);
   assert.equal(options.enableMemPattern,false);
   return {
    async run(input){return {stateN:{data:new Float32Array(256)},output:{data:Float32Array.of(.8)}};},
    async release(){releases++;},
   };
  },
  close:()=>{assert.equal(releases,1);closes++;},
 });
 for(const generation of [1,2,3]){
  await h.send({type:'reset',generation});
  await h.send({type:'pcm',generation,pcm:new Uint8Array(1024)});
  await h.flush(generation);
 }
 assert.deepEqual(h.messages.filter(row=>row.type==='frame').map(row=>row.generation),[1,2,3]);
 assert.equal(h.messages.filter(row=>row.type==='ready').length,1);
 assert.equal(creates,1);
 await h.send({type:'dispose'});
 await h.send({type:'dispose'});
 assert.equal(h.messages.at(-1).type,'disposed');
 assert.equal(releases,1);
 assert.equal(closes,1);
});

test('dispose during initialization suppresses ready and waits for release before replying and closing',async()=>{
 let resolveSession,finishRelease,releaseCalls=0,closed=false;
 const creating=new Promise(resolve=>{resolveSession=resolve;});
 const releasing=new Promise(resolve=>{finishRelease=resolve;});
 const h=await workerHarness({create:async()=>creating,close:()=>{closed=true;}});
 const disposing=h.send({type:'dispose'});
 resolveSession({release(){releaseCalls++;return releasing;}});
 await new Promise(resolve=>setImmediate(resolve));
 assert.equal(releaseCalls,1);
 assert.equal(closed,false);
 assert.deepEqual(h.messages,[]);
 finishRelease();
 await disposing;
 assert.deepEqual(h.messages.map(row=>row.type),['disposed']);
 assert.equal(closed,true);
});

test('dispose during inference suppresses the stale frame and releases after the native run settles',async()=>{
 let resume,entered=false,released=false,closed=false;
 const inference=new Promise(resolve=>{resume=resolve;});
 const h=await workerHarness({create:async()=>({
  async run(){entered=true;return inference;},
  async release(){released=true;},
 }),close:()=>{assert.equal(released,true);closed=true;}});
 await h.send({type:'reset',generation:1});
 await h.send({type:'pcm',generation:1,pcm:new Uint8Array(1024)});
 const disposing=h.send({type:'dispose'});
 await new Promise(resolve=>setImmediate(resolve));
 assert.equal(entered,true);
 assert.equal(released,false);
 resume({stateN:{data:new Float32Array(256)},output:{data:Float32Array.of(.8)}});
 await disposing;
 assert.deepEqual(h.messages.map(row=>row.type),['ready','disposed']);
 assert.equal(closed,true);
});

test('startup reports an out of memory code with the underlying browser cause intact',async()=>{
 const h=await workerHarness({create:async()=>{
  throw Error('no available backend found. ERR: [wasm] RangeError: Out of memory');
 }});
 const [start]=h.messages;
 assert.equal(start.type,'error');
 assert.equal(start.phase,'init');
 assert.equal(start.code,'oom');
 assert.equal(start.outOfMemory,true);
 assert.match(start.detail,/RangeError: Out of memory/);
 await h.send({type:'dispose'});
 assert.equal(h.messages.at(-1).type,'disposed');
});

test('late native rejection from a prior generation leaves freshly queued PCM in place',async()=>{
 let failOld,calls=0;
 const oldRun=new Promise((resolve,reject)=>{failOld=reject;});
 const h=await workerHarness({create:async()=>({async run(){
  if(++calls===1)return oldRun;
  return {stateN:{data:new Float32Array(256)},output:{data:Float32Array.of(.8)}};
 }})});
 await h.send({type:'reset',generation:1});
 await h.send({type:'pcm',generation:1,pcm:new Uint8Array(1024)});
 await h.send({type:'reset',generation:2});
 await h.send({type:'pcm',generation:2,pcm:new Uint8Array(1024)});
 failOld(new Error('retired inference rejected'));
 await h.flush(1);
 assert.equal(calls,2);
 assert.deepEqual(h.messages.map(row=>row.type),['ready','frame']);
 assert.equal(h.messages.at(-1).generation,2);
});

test('rearm at an incomplete PCM frame waits only for its sample boundary, never wall time',async()=>{
 const h=await workerHarness();await h.send({type:'reset',generation:4});
 await h.send({type:'pcm',generation:4,pcm:new Uint8Array(512),capturedEndMs:Date.now()-3600000});
 await h.send({type:'rearm',generation:4,atSample:256,reason:'listen'});
 await h.send({type:'pcm',generation:4,pcm:new Uint8Array(512),capturedEndMs:Date.now()+3600000});
 await h.flush(1);
 const rearm=h.messages.find(m=>m.type==='model-rearmed'),frame=h.messages.find(m=>m.type==='frame');
 assert(rearm);assert.equal(frame.modelEpoch,1);assert.equal(frame.capturedEndSamples,512);
 await h.send({type:'reset',generation:5});
 await h.send({type:'protect',generation:4,untilSample:90000000}); // stale control
 await h.send({type:'pcm',generation:5,pcm:new Uint8Array(1024),capturedEndMs:-90000000});
 await h.flush(2);
 const fresh=h.messages.filter(m=>m.type==='frame').at(-1);
 assert.equal(fresh.generation,5);assert.equal(fresh.capturedEndSamples,512);assert(fresh.probability>.7);
});

test('duplicate same-boundary rearms reset once before and after the barrier',async()=>{
 const h=await workerHarness();await h.send({type:'reset',generation:1});
 await h.send({type:'rearm',generation:1,atSample:0,reason:'target'});
 await h.send({type:'rearm',generation:1,atSample:0,reason:'listen'});
 await h.send({type:'rearm',generation:1,atSample:0,reason:'teacher-start'});
 await h.send({type:'pcm',generation:1,pcm:new Uint8Array(1024)});await h.flush(1);
 await h.send({type:'rearm',generation:1,atSample:0,reason:'late-duplicate'});
 await h.send({type:'pcm',generation:1,pcm:new Uint8Array(1024)});await h.flush(2);
 assert.equal(h.messages.filter(m=>m.type==='model-rearmed').length,1);
 assert(h.messages.filter(m=>m.type==='frame').every(f=>f.modelEpoch===1&&f.primedFrames===0));
});

test('in-flight inference from a cancelled generation cannot emit or contaminate the fresh recurrent state',async()=>{
 let release;
 const held=new Promise(resolve=>release=resolve),feeds=[],messages=[];
 const session={async run(input){
   feeds.push({first:input.input.data[64],state:input.state.data[0],context:input.input.data[0]});
   if(feeds.length===1)await held;
   return {stateN:{data:new Float32Array(256).fill(99)},output:{data:Float32Array.of(.9)}};
 }};
 const context=vm.createContext({self:{location:{href:new URL('neural-vad-worker.js',directory).href}},performance,URL,AbortController,fetch:defaultFetch,setTimeout,clearTimeout,
  postMessage:m=>messages.push(m),close:()=>{},
  ort:{env:{wasm:{}},Tensor:class{constructor(type,data,dims){this.data=data;this.dims=dims;}},InferenceSession:{async create(){return session;}}}});
 context.importScripts=name=>{if(name!=='./ort.wasm.min.js')vm.runInContext(fs.readFileSync(new URL(name,directory),'utf8'),context);};
 vm.runInContext(fs.readFileSync(new URL('neural-vad-worker.js',directory),'utf8'),context);
 await new Promise(resolve=>setImmediate(resolve));
 const send=data=>context.self.onmessage({data});
 await send({type:'reset',generation:1});
 await send({type:'pcm',generation:1,pcm:new Uint8Array(1024).fill(5)});
 await send({type:'reset',generation:2});
 await send({type:'pcm',generation:2,pcm:new Uint8Array(1024)});
 release();
 for(let n=0;n<50&&!messages.some(m=>m.type==='frame');n++)await new Promise(resolve=>setImmediate(resolve));
 const frames=messages.filter(m=>m.type==='frame');
 assert.equal(frames.length,1);assert.equal(frames[0].generation,2);
 assert.equal(feeds.length,2);assert.equal(feeds[1].state,0);assert.equal(feeds[1].context,0);
});


test('transient model fetch and incomplete body back off before passing bytes to ORT twice',async()=>{
 const backoffs=[];
 let gets=0, creates=0;
 const h=await workerHarness({backoffs,fetch:async(url,options)=>{
  assert.equal(url,'./silero_vad.onnx');
  assert.equal(options.signal.aborted,false);
  if(++gets===1)return {ok:false,status:503};
  if(gets===2)return {ok:true,status:200,arrayBuffer:async()=>{throw Error('network body broke');}};
  return defaultFetch();
 },create:async bytes=>{
  assert.deepEqual(Array.from(bytes),Array.from(bytesFixture));
  if(++creates===1)throw Error('transient WASM allocation');
  return {async release(){}};
 }});
 assert.deepEqual([gets,creates,backoffs],[3,2,[400,900,450]]);
 assert.deepEqual(h.messages.map(event=>event.type),['ready']);
 await h.send({type:'dispose'});
});

test('three fetch failures report init without creating an ORT session',async()=>{
 let calls=0;
 const h=await workerHarness({fetch:async()=>{calls++;throw Error('bad network');},
   create:()=>assert.fail('ORT ran before reading ONNX')});
 assert.equal(calls,3);
 assert.deepEqual(h.messages.map(event=>[event.type,event.phase]),[['error','init']]);
 await h.send({type:'dispose'});
});

test('disposing aborts an in-flight download and prevents retry or initialization',async()=>{
 let calls=0,aborted=false;
 const h=await workerHarness({fetch:(_, {signal})=>new Promise((resolve,reject)=>{
  calls++;
  signal.addEventListener('abort',()=>{aborted=true;reject(Error('cancelled'));});
 }),create:()=>assert.fail('disposed worker initialized')});
 await h.send({type:'dispose'});
 assert.equal(calls,1);
 assert.equal(aborted,true);
 assert.deepEqual(h.messages.map(event=>event.type),['disposed']);
});

test('page warmup uses the exact published ORT and Silero filenames',()=>{
 const warmup=fs.readFileSync(new URL('../scene-preview/lib/core/avatar/scene/trial_vad_warmup_web.dart',import.meta.url),'utf8');
 const resources=warmup.match(/const _resources = \[([\s\S]*?)\];/)[1];
 const names=[...resources.matchAll(/'([^']+)'/g)].map(row=>row[1]);
 assert.deepEqual(names,['ort.wasm.min.js','ort-wasm-simd-threaded.mjs','ort-wasm-simd-threaded.wasm','silero_vad.onnx']);
 for(const name of names)assert(fs.existsSync(new URL(name,directory)),name);
});
