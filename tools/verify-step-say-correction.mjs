import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {pathToFileURL} from 'node:url';
import {prosodyQa,normalizedEnglishTokens} from './step-prosody.mjs';
import {readStepAudioEvidence} from './step-audio-evidence.mjs';

const ffmpegDefault='D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';
// The complete sentence was accepted by the user and must never be replaced.
export const acceptedSayAgainSha256='fc5fcfcce9c190ef2b6334dbf10f87bc99efdf4a45778b42b3d8407f6c844a79';
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'));
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const near=(a,b,message)=>assert(Math.abs(a-b)<.000001,message);
function wavePcm(wave){
  assert.equal(wave.toString('ascii',0,4),'RIFF');assert.equal(wave.toString('ascii',8,12),'WAVE');let pcm,format;
  for(let at=12;at+8<=wave.length;){const kind=wave.toString('ascii',at,at+4),size=wave.readUInt32LE(at+4),begin=at+8;assert(begin+size<=wave.length,'Truncated WAV');
    if(kind==='fmt ')format={codec:wave.readUInt16LE(begin),channels:wave.readUInt16LE(begin+2),rate:wave.readUInt32LE(begin+4),bits:wave.readUInt16LE(begin+14)};
    if(kind==='data')pcm=wave.subarray(begin,begin+size);at=begin+size+(size%2);}
  assert.deepEqual(format,{codec:1,channels:1,rate:16000,bits:16});assert(pcm?.length);return pcm;
}
function inside(root,relative){assert(typeof relative==='string'&&!path.isAbsolute(relative));const file=path.resolve(root,relative);assert(file.startsWith(root+path.sep),'Proof path leaves media root');return file;}
export function verifyNaturalBoundary(pcm,at){
  assert(Number.isInteger(at)&&at>=64&&at+64<pcm.length/2,'Boundary outside source');const before=pcm.readInt16LE((at-1)*2),now=pcm.readInt16LE(at*2);
  assert(now===0||(before<=0&&now>=0)||(before>=0&&now<=0),'Boundary is not a zero crossing');let peak=0;
  for(let i=at-64;i<=at+64;i++)peak=Math.max(peak,Math.abs(pcm.readInt16LE(i*2)));assert(peak<=16,'Boundary crosses audible sound');return peak;
}
export function verifyDecodedWaveform(expected,actual){
  assert(Math.abs(expected.length-actual.length)<=64,'Decoded sample count differs from exact source slice');let xy=0,xx=0,yy=0;
  for(let i=0;i<Math.min(expected.length,actual.length);i+=2){const x=expected.readInt16LE(i),y=actual.readInt16LE(i);xy+=x*y;xx+=x*x;yy+=y*y;}
  const value=xy/Math.sqrt(xx*yy);assert(value>=.98,'MP3 waveform differs from complete source slice');return value;
}
export function verifySayCorrection(directory,{decodeAudio,ffmpeg=process.env.SNOW_FFMPEG||ffmpegDefault}={}){
  const root=path.resolve(directory),lesson=read(path.join(root,'lessons/sample-ask-repeat.json'));
  const clip=lesson.replays?.say,full=lesson.replays?.['say again?'],guide=lesson.feedback?.wordFocus?.[0];
  assert(clip&&full&&guide,'Guide, word and complete target assets are all required');assert.equal(guide.speech?.lang,'zh');assert(/词/.test(guide.speech.text),'Guide must explain a word-level correction');
  assert.deepEqual(normalizedEnglishTokens(clip.speech?.text),['say']);assert.deepEqual(normalizedEnglishTokens(full.speech?.text),['say','again']);
  assert.equal(full.audio.sha256,acceptedSayAgainSha256,'Accepted complete Say again? recording changed');
  const manifest=read(path.join(root,'asset-manifest.json'));
  const decode=decodeAudio??(file=>execFileSync(ffmpeg,['-nostdin','-v','error','-i',file,'-ac','1','-ar','16000','-f','s16le','pipe:1'],{maxBuffer:2e6}));
  const sequence=[guide,clip,full].map((asset,index)=>{
    assert(/^media\/[a-f0-9]{64}\.mp3$/.test(asset.audio?.url),'External cached MP3 is required');const file=inside(root,asset.audio.url),bytes=fs.readFileSync(file);
    assert.equal(sha(bytes),asset.audio.sha256);assert.equal(bytes.length,asset.audio.bytes);
    assert(manifest.files.some(row=>row.path===asset.audio.url&&row.sha256===asset.audio.sha256&&row.bytes===bytes.length),'Correction sequence asset missing from preload manifest');
    assert(asset.visemes?.length>=2&&asset.visemes.at(-1).id===0,'Correction asset requires complete mouth cues');assert(asset.visemes.every(c=>c.time>=0&&c.time<=asset.audio.duration),'Mouth cue exceeds local clip');
    const pcm=decode(file);near(pcm.length/32000,asset.audio.duration,'Correction asset duration changed');return {kind:['guide','word','full-target'][index],text:asset.speech.text,audioSha256:asset.audio.sha256,duration:pcm.length/32000,pcm};
  });
  const correction=read(path.join(root,'word-correction-report.json')).evidence.find(row=>row.word==='say');
  assert.equal(correction?.source,'teaching-context-anchor','Continuous-utterance hard-cut fallback is forbidden');assert.equal(correction.audioSha256,clip.audio.sha256);
  const evidence=readStepAudioEvidence(root,clip),proof=evidence.proof,anchor=proof.anchor;assert.equal(proof.schema,'snow-speaks.step-audio-proof/2');assert(anchor?.losslessPcmSlice===true);
  assert.equal(proof.config.voice,403008);assert.equal(proof.config.speed,0);assert.equal(anchor.config?.voice,403008);assert.equal(anchor.config?.speed,0);assert.equal(anchor.config.text,anchor.text);
  assert(/\p{Script=Han}/u.test(anchor.text)||normalizedEnglishTokens(anchor.text).length>1,'Bare word synthesis is forbidden');
  const sourceWave=fs.readFileSync(inside(root,anchor.sourceWavPath)),localWave=fs.readFileSync(inside(root,anchor.localPcmPath));assert.equal(sha(sourceWave),anchor.sourceWavSha256);assert.equal(sha(localWave),proof.proof.wavSha256);
  const source=wavePcm(sourceWave),local=wavePcm(localWave),from=anchor.fromSample,to=anchor.toSample;
  assert(Number.isInteger(from)&&Number.isInteger(to)&&from>0&&to>from&&to<=source.length/2);const exact=source.subarray(from*2,to*2);assert(exact.equals(local),'Final PCM must exactly equal the untouched teaching-source slice');
  const leadingPeak=verifyNaturalBoundary(source,from),trailingPeak=verifyNaturalBoundary(source,to);
  for(const [name,milliseconds]of [['leading',anchor.leadingMarginMs],['trailing',anchor.trailingMarginMs]])assert(milliseconds>=40-.01&&milliseconds<=60+.01,name+' padding must remain40–60ms');
  near((anchor.acousticTargetStart-from/16000)*1000,anchor.leadingMarginMs,'Leading source margin is inconsistent');near((to/16000-anchor.acousticTargetEnd)*1000,anchor.trailingMarginMs,'Trailing source margin is inconsistent');assert(from/16000>anchor.previousCarrierEnd,'Teaching carrier leaked into word clip');
  const chinese=anchor.sourceAlignment?.Words?.filter(w=>/\p{Script=Han}/u.test(w.ReferenceWord||w.Word||''));assert(chinese?.length&&chinese.every(w=>w.PhoneInfos?.length),'Measured teaching carrier alignment is required');near(Math.max(...chinese.map(w=>Number(w.MemEndTime)/1000)),anchor.previousCarrierEnd,'Carrier boundary does not match measured prefix');
  const rough=anchor.sourceEnglishRoughAlignment?.Words;assert(rough?.length===1&&Number(rough[0].MatchTag)===0);assert.deepEqual(rough[0].PhoneInfos.map(p=>p.Phone),['s','ey']);
  near(Math.min(...rough[0].PhoneInfos.map(p=>p.MemBeginTime/1000))+anchor.roughOffsetSeconds,anchor.firstTargetStart,'Original source phone onset was rewritten');near(Math.max(...rough[0].PhoneInfos.map(p=>p.MemEndTime/1000))+anchor.roughOffsetSeconds,anchor.lastTargetEnd,'Original source phone ending was rewritten');
  const measured=evidence.alignment.Words;assert.equal(measured.length,1);assert.equal(Number(measured[0].MatchTag),0);assert(measured[0].PhoneInfos.every(p=>Number(p.MatchTag)===0));assert.deepEqual(measured[0].PhoneInfos.map(p=>p.Phone),['s','ey']);assert(evidence.alignment.PronAccuracy>=80,'Final isolated word was not clearly assessed');
  const qa=prosodyQa('say',evidence.alignment);assert(qa.passed);assert(qa.lastPhoneEnd<=clip.audio.duration,'Word audio truncates its final phone');const decodedCorrelation=verifyDecodedWaveform(exact,sequence[1].pcm);assert.equal(exact.length/2,proof.proof.originalSamples);assert.equal(sequence[1].pcm.length/2,proof.proof.decodedSamples);
  const fullEvidence=readStepAudioEvidence(root,full);assert(prosodyQa(full.speech.text,fullEvidence.alignment).passed);assert(full.visemes.some(c=>c.time>clip.audio.duration),'Complete sentence lacks its second word');
  return {passed:true,lessonId:lesson.id,target:'Say again?',word:'say',sequence:sequence.map(({pcm,...rest})=>rest),teachingContext:anchor.text,sourceWavSha256:anchor.sourceWavSha256,sourcePcmSliceExact:true,fromSample:from,toSample:to,leadingMarginMs:anchor.leadingMarginMs,trailingMarginMs:anchor.trailingMarginMs,leadingBoundaryPeak:leadingPeak,trailingBoundaryPeak:trailingPeak,finalWordAccuracy:evidence.alignment.PronAccuracy,measuredPhones:measured[0].PhoneInfos.map(p=>p.Phone),phoneSpan:qa.voicedSpan,decodedCorrelationWithCompleteSelectedSource:decodedCorrelation,acceptedCompleteSentenceHashPreserved:true,audioFilesModified:false,newTtsCalls:0,newAssessmentCalls:0,phoneListeningAcceptance:false,scope:'Offline source-PCM, real SOE and cached guide → word → full-sentence asset verification; live retry sequencing and iPhone listening require their own tests.'};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(path.resolve(process.argv[1])).href){const root=path.resolve(process.argv[2]||'../media/step-v11'),report=verifySayCorrection(root);if(process.argv.includes('--write-report'))fs.writeFileSync(path.join(root,'say-correction-verification.json'),JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify(report,null,2));}
