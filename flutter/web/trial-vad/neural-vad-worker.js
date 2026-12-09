/* Silero 5.1.2 streaming inference, 16 kHz / 512 samples, in this worker only.
 * Reference: pinned sources.json and upstream utils_vad.py (MIT).
 */
importScripts('./ort.wasm.min.js');
importScripts('./trial-input-gain.js');
importScripts('./trial-neural-model.js');
ort.env.wasm.numThreads = 1;
ort.env.wasm.proxy = false;
ort.env.wasm.wasmPaths = new URL('./', self.location.href).href;
let session, generation = 0, draining, disposing = false;
let model, requestedRearm=null, rearming=null, lastRearm=null, processedCursorSamples=0;
let pending = [], samples = [];
let captureCursorSamples = 0, protectUntilSample = 0;
let conditioner = new self.SnowInputGain();
const initializedAt = performance.now();
const startupAbort = new AbortController();
const fetchBackoffs = [400, 900];
function startupDelay(milliseconds) {
  if (disposing) return Promise.resolve();
  return new Promise(resolve => {
    const finish = () => {
      clearTimeout(timer);
      startupAbort.signal.removeEventListener('abort', finish);
      resolve();
    };
    const timer = setTimeout(finish, milliseconds);
    startupAbort.signal.addEventListener('abort', finish, {once:true});
  });
}
async function readModel() {
  for (let attempt = 0; !disposing; attempt++) {
    const controller = new AbortController();
    const abortFetch = () => controller.abort();
    startupAbort.signal.addEventListener('abort', abortFetch, {once:true});
    const timeout = setTimeout(abortFetch, 6500);
    try {
      const response = await fetch('./silero_vad.onnx', {signal:controller.signal});
      if (!response.ok || response.status !== 200) throw new Error('ONNX fetch HTTP ' + response.status);
      const bytes = new Uint8Array(await response.arrayBuffer());
      if (bytes.length === 0) throw new Error('Empty ONNX response');
      return bytes;
    } catch (error) {
      if (disposing) return;
      if (attempt === fetchBackoffs.length) throw error;
    } finally {
      clearTimeout(timeout);
      startupAbort.signal.removeEventListener('abort', abortFetch);
    }
    await startupDelay(fetchBackoffs[attempt]);
  }
}
async function initialize() {
  try {
    const bytes = await readModel();
    if (disposing) return;
    const options = {
      executionProviders: ['wasm'],
      graphOptimizationLevel: 'all',
      enableMemPattern: false,
      enableCpuMemArena: false,
    };
    try {
      session = await ort.InferenceSession.create(bytes, options);
    } catch (error) {
      if (disposing) return;
      await startupDelay(450);
      if (disposing) return;
      session = await ort.InferenceSession.create(bytes, options);
    }
    if (disposing) return;
    model = new self.SnowTrialNeuralModel(ort, session);
    postMessage({type:'ready', model:'silero-5.1.2', frameSamples:512, initializationMs:performance.now()-initializedAt});
  } catch (error) {
    if (disposing) return;
    const detail = String(error);
    const outOfMemory = /out of memory|outofmemory|cannot allocate memory/i.test(detail);
    postMessage({type:'error', phase:'init', code:outOfMemory ? 'oom' : 'init', outOfMemory,
      message:'神经人声检测未能准备好，请重试', detail});
  }
}
const ready = initialize();
function reset(serial) {
  generation = serial; pending = []; samples = [];
  captureCursorSamples = 0; protectUntilSample = 0;
  conditioner = new self.SnowInputGain();
  requestedRearm=null;rearming=null;lastRearm=null;processedCursorSamples=0;
  if(session)model=new self.SnowTrialNeuralModel(ort,session);
}
async function drain() {
  if(draining || disposing || !session) return;
  let finished;
  draining = new Promise(resolve => { finished = resolve; });
  try {
    while(!disposing && (pending.length||requestedRearm)) {
      const drainGeneration = generation;
      try {
        // A message cannot overwrite an in-flight inference's new state. Drain
        // older captured PCM first, then insert the reset at this queue barrier.
        if(requestedRearm&&(!pending.length||pending[0].capturedEndSamples>requestedRearm.atSample)){
          if(!pending.length&&captureCursorSamples<requestedRearm.atSample)break;
          const request=requestedRearm;requestedRearm=null;
          if(request.generation!==generation)continue;
          rearming=request;
          const current=model;await current.rearm(request.reason);
          if(rearming===request)rearming=null;
          if(disposing||current!==model||request.generation!==generation)continue;
          lastRearm=request;
          postMessage({type:'model-rearmed',generation,modelEpoch:model.modelEpoch,
            rearmCount:model.rearmCount,rearmReason:model.rearmReason,primedFrames:model.primedFrames,
            atCapturedSamples:processedCursorSamples,atCapturedMs:processedCursorSamples/16});
          continue;
        }
        if(!pending.length)break;
        const {frame, serial, capturedEndSamples, capturedEndMs} = pending.shift();
        if(serial !== generation) continue;
        const conditioned=conditioner.process(frame), pcm=conditioned.pcm;
        const started = performance.now();
        const current=model,rawProbability=await current.infer(pcm);
        if(disposing || serial !== generation || current !== model) continue;
        processedCursorSamples=capturedEndSamples;
        const bytes = new ArrayBuffer(1024), view = new DataView(bytes);
        for(let i=0;i<512;i++) view.setInt16(i*2,pcm[i],true);
        postMessage({type:'frame', generation:serial, pcm:bytes,
          capturedEndSamples,capturedEndMs,sampleTimeMs:capturedEndSamples/16,
          probability:capturedEndSamples<=protectUntilSample?0:rawProbability, rawProbability,
          gain:conditioned.gain,inputRms:conditioned.inputRms,outputPeak:conditioned.outputPeak,
          modelEpoch:model.modelEpoch,rearmCount:model.rearmCount,rearmReason:model.rearmReason,primedFrames:model.primedFrames,
          inferenceMs:performance.now()-started},[bytes]);
      } catch (error) {
        // A retired course may fail after the new course has already queued PCM.
        if (disposing || drainGeneration !== generation) continue;
        pending=[]; samples=[]; requestedRearm=null; rearming=null;
        postMessage({type:'error',phase:'inference',generation:drainGeneration,
          message:'人声检测暂时中断，请重试',detail:String(error)});
        break;
      }
    }
  } finally {
    draining = null;
    finished();
  }
}

async function dispose() {
  if (disposing) return;
  disposing = true;
  startupAbort.abort();
  pending=[]; samples=[]; requestedRearm=null;
  try {
    // Wait for both an in-flight initialization and any session.run to finish
    // before releasing the native session. The page owns the terminate fallback.
    await ready;
    await draining;
    await session?.release();
    postMessage({type:'disposed'});
  } catch (error) {
    postMessage({type:'disposed',detail:String(error)});
  } finally {
    session = model = null;
    close();
  }
}
self.onmessage = async event => {
  const data=event.data;
  if(data.type==='dispose') {await dispose();return;}
  if(disposing)return;
  if(data.type==='reset') {reset(data.generation); return;}
  if(data.type==='protect') {if(data.generation===generation)protectUntilSample=data.untilSample;return;}
  if(data.type==='rearm') {
    if(data.generation===generation&&Number.isInteger(data.atSample)&&data.atSample>=0){
      // Multiple retire/target/listen controls at one PCM boundary share one
      // reset. No stale control may move the barrier backwards.
      const latest=requestedRearm??rearming??lastRearm;
      if(latest&&latest.generation===generation&&latest.atSample>=data.atSample)return;
      requestedRearm={generation,atSample:data.atSample,reason:data.reason};void drain();
    }
    return;
  }
  if(data.type!=='pcm') return;
  await ready;
  if(disposing || !session || data.generation!==generation) return;
  const bytes=data.pcm instanceof ArrayBuffer?data.pcm:data.pcm.buffer;
  const view=new DataView(bytes,data.pcm.byteOffset||0,data.pcm.byteLength||bytes.byteLength);
  for(let i=0;i+1<view.byteLength;i+=2)samples.push(view.getInt16(i,true));
  // Only sample sequence controls inference/gates. Arrival time is diagnostic,
  // calibrated separately for every packet; it never extends a mute window.
  while(samples.length>=512){
    captureCursorSamples+=512;
    const frame=Int16Array.from(samples.splice(0,512));
    pending.push({frame,serial:generation,capturedEndSamples:captureCursorSamples,
      capturedEndMs:typeof data.capturedEndMs==='number'?data.capturedEndMs-samples.length/16:null});
  }
  // Fail visibly instead of dropping a delayed first consonant or half sentence.
  if(pending.length>64) {pending=[];samples=[];postMessage({type:'error',phase:'inference',generation,message:'人声检测积压，请重试本段'});return;}
  void drain();
};
