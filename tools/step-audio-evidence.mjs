import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import {execFileSync} from 'node:child_process';

const read=file=>JSON.parse(fs.readFileSync(file,'utf8'));
const hash=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const correctionMeasurements=new Map();
function measureCorrection(prefix){
  if(correctionMeasurements.has(prefix))return correctionMeasurements.get(prefix);
  const wav=fs.readFileSync(prefix+'.wav');let pcm;
  for(let at=12;at+8<=wav.length;){const size=wav.readUInt32LE(at+4);if(wav.toString('ascii',at,at+4)==='data'){pcm=wav.subarray(at+8,at+8+size);break;}at+=8+size+(size%2);}
  assert(pcm&&pcm.length%2===0,'Correction proof needs original aligned PCM');
  const decoded=execFileSync(process.env.SNOW_FFMPEG||'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe',
    ['-nostdin','-v','error','-i',prefix+'.mp3','-f','s16le','-ac','1','-ar','16000','pipe:1'],{maxBuffer:1024*1024});
  let xy=0,xx=0,yy=0;for(let at=0;at<Math.min(pcm.length,decoded.length);at+=2){const x=pcm.readInt16LE(at),y=decoded.readInt16LE(at);xy+=x*y;xx+=x*x;yy+=y*y;}
  const proof={originalSamples:pcm.length/2,decodedSamples:decoded.length/2,correlation:xy/Math.sqrt(xx*yy)};
  assert(Number.isFinite(proof.correlation),'Correction PCM has no measurable sound');correctionMeasurements.set(prefix,proof);return proof;
}
export function shiftMeasuredAlignment(source,offsetSeconds,duration){
  const result=structuredClone(source);
  for(const word of result.Words??[])for(const row of [word,...(word.PhoneInfos??[])]){
    row.MemBeginTime=Math.max(0,Number(row.MemBeginTime)-offsetSeconds*1000);
    row.MemEndTime=Math.min(duration*1000,Number(row.MemEndTime)-offsetSeconds*1000);
  }
  return result;
}
export function readStepAudioEvidence(directory,clip){
  assert(clip.audio?.url&&/^[a-f0-9]{64}$/.test(clip.audio.sha256),'External verified clip is required');
  const stem=path.basename(clip.audio.url,'.mp3');
  const proofFile=path.join(directory,'cache',stem+'.proof.json');
  if(!fs.existsSync(proofFile)){
    const reportFile=path.join(directory,'word-correction-report.json');
    assert(fs.existsSync(reportFile),'No measured proof for '+clip.speech?.text+' ('+stem+')');
    const report=read(reportFile),record=report.evidence?.find(item=>item.audioSha256===clip.audio.sha256);
    assert(record,'No measured word correction evidence: '+clip.speech?.text);
    const cache=path.join(directory,'word-correction-cache');
    const name=fs.readdirSync(cache).find(name=>name.endsWith('.mp3')&&hash(fs.readFileSync(path.join(cache,name)))===clip.audio.sha256);
    assert(name,'No matching word correction cache');
    const prefix=path.join(cache,name.slice(0,-4)),alignment=read(prefix+'.alignment.json');
    return {proof:{schema:'snow-speaks.legacy-word-correction/1',config:{voice:403008,speed:0,language:'en',text:clip.speech.text},
      audio:clip.audio,alignment,weakArticle:record.contextualArticle===true,
      contextualContentSlice:record.source==='accepted-lesson-word-boundary'&&record.word!=='a',
      proof:measureCorrection(prefix),sourceCorrection:record},
      proofFile:reportFile,alignment,localWav:fs.existsSync(prefix+'.wav')?prefix+'.wav':null};
  }
  const proof=read(proofFile),bytes=fs.readFileSync(path.join(directory,clip.audio.url));
  assert.equal(hash(bytes),clip.audio.sha256);assert.equal(bytes.length,clip.audio.bytes);
  let alignment=proof.alignment;
  const key=proof.key??stem;
  if(!alignment){
    const source=read(path.join(directory,'cache',key+'.alignment.json'));
    alignment=shiftMeasuredAlignment(source,proof.proof?.removedLeadingSeconds??0,clip.audio.duration);
  }
  const localWav=path.join(directory,'cache',key+'.clip.wav');
  return {proof:{...proof,alignment},proofFile,alignment,localWav:fs.existsSync(localWav)?localWav:null};
}
