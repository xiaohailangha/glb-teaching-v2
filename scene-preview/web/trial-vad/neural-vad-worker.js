/* Silero 5.1.2 streaming inference, 16 kHz / 512 samples, in this worker only.
 * Reference: pinned sources.json and upstream utils_vad.py (MIT).
 */
importScripts('./ort.wasm.min.js');
importScripts('./trial-input-gain.js');
importScripts('./trial-neural-model.js');
ort.env.wasm.numThreads = 1;
ort.env.wasm.proxy = false;
ort.env.wasm.wasmPaths = new URL('./', self.location.href).href;
let session, generation = 0, running = false;
let model, requestedRearm=null, rearming=null, lastRearm=null, processedCursorSamples=0;
let pending = [], samples = [];
let captureCursorSamples = 0, protectUntilSample = 0;
let conditioner = new self.SnowInputGain();
const ready = ort.InferenceSession.create(new URL('./silero_vad.onnx', self.location.href).href,
  {executionProviders:['wasm'], graphOptimizationLevel:'all'}).then(value => {
  session = value;model=new self.SnowTrialNeuralModel(ort,session);
  postMessage({type:'ready', model:'silero-5.1.2', frameSamples:512});
}).catch(error => postMessage({type:'error', message:'神经人声检测未能准备好，请重试', detail:String(error)}));
function reset(serial) {
  generation = serial; pending = []; samples = [];
  captureCursorSamples = 0; protectUntilSample = 0;
  conditioner = new self.SnowInputGain();
  requestedRearm=null;rearming=null;lastRearm=null;processedCursorSamples=0;
  if(session)model=new self.SnowTrialNeuralModel(ort,session);
}
async function drain() {
  if(running || !session) return;
  running = true;
  try {
    while(pending.length||requestedRearm) {
      // A message cannot overwrite an in-flight inference's new state. Drain
      // older captured PCM first, then insert the reset at this queue barrier.
      if(requestedRearm&&(!pending.length||pending[0].capturedEndSamples>requestedRearm.atSample)){
        if(!pending.length&&captureCursorSamples<requestedRearm.atSample)break;
        const request=requestedRearm;requestedRearm=null;
        if(request.generation!==generation)continue;
        rearming=request;
        const current=model;await current.rearm(request.reason);
        if(rearming===request)rearming=null;
        if(current!==model||request.generation!==generation)continue;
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
      if(serial !== generation||current!==model) continue;
      processedCursorSamples=capturedEndSamples;
      const bytes = new ArrayBuffer(1024), view = new DataView(bytes);
      for(let i=0;i<512;i++) view.setInt16(i*2,pcm[i],true);
      postMessage({type:'frame', generation:serial, pcm:bytes,
        capturedEndSamples,capturedEndMs,sampleTimeMs:capturedEndSamples/16,
        probability:capturedEndSamples<=protectUntilSample?0:rawProbability, rawProbability,
        gain:conditioned.gain,inputRms:conditioned.inputRms,outputPeak:conditioned.outputPeak,
        modelEpoch:model.modelEpoch,rearmCount:model.rearmCount,rearmReason:model.rearmReason,primedFrames:model.primedFrames,
        inferenceMs:performance.now()-started},[bytes]);
    }
  } catch(error) {
    pending=[]; samples=[];
    postMessage({type:'error', message:'人声检测暂时中断，请重试', detail:String(error)});
  } finally { running=false; }
}
self.onmessage = async event => {
  const data=event.data;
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
  if(data.type==='dispose') {pending=[];samples=[];await session?.release();close();return;}
  if(data.type!=='pcm') return;
  await ready;
  if(!session || data.generation!==generation) return;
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
  if(pending.length>64) {pending=[];samples=[];postMessage({type:'error',message:'人声检测积压，请重试本段'});return;}
  void drain();
};
