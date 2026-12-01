import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {lintLessonScript} from './lint-lesson-script.mjs';
import {validatedTtsText,normalizedEnglishTokens,prosodyQa,extractAnchoredWordPcm,alignedEnglishWords} from './step-prosody.mjs';
import {readStepAudioEvidence} from './step-audio-evidence.mjs';

const app=fileURLToPath(new URL('../',import.meta.url));
const {synthesize,assess,alignmentCues,readWave,pcmWave,versions}=await import(pathToFileURL(path.resolve(app,'../server/services/tencent-speech.mjs')));
const hash=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'));
const save=(file,value)=>{assert(!fs.existsSync(file),'Refusing to overwrite existing recording proof: '+file);fs.writeFileSync(file,JSON.stringify(value,null,2)+'\n',{flag:'wx'});};
const soundKey=text=>normalizedEnglishTokens(text).join(' ');
const options={provider:'tencent',model:versions.tts,voice:403008,speed:0,rate:16000,pcm:'s16le-mono'};

export function recordingPlan(speech,{anchorPrefix='先听这个词：'}={}){
  const ttsText=validatedTtsText(speech),words=normalizedEnglishTokens(ttsText);
  const anchored=speech.lang==='en'&&words.length===1&&words[0]!=='a';
  const synthesisText=anchored?anchorPrefix+words[0]+'。':ttsText;
  const config={...options,language:speech.lang,text:ttsText};
  const key=hash(JSON.stringify({schema:'natural-step-recording/2',config,synthesisText,anchored}));
  return {key,config,ttsText,synthesisText,anchored};
}

function qualifiedReuse(approved,speech){
  for(const item of approved){
    if(item.clip.speech?.lang!==speech.lang||item.clip.speech.text!==speech.text)continue;
    try{
      const evidence=readStepAudioEvidence(item.directory,item.clip),proof=evidence.proof;
      assert(!proof.contextualContentSlice,'Content words cannot reuse coarticulated context cuts');
      assert.equal(proof.config.voice,403008);assert.equal(proof.config.speed,0);
      assert.equal(proof.ttsText??proof.config.text,validatedTtsText(speech));
      if(speech.lang==='en')assert(prosodyQa(speech.text,evidence.alignment,{syllables:speech.syllables,weakArticle:proof.weakArticle===true}).passed);
      assert(proof.proof.correlation>=.98);
      return {...item,...evidence};
    }catch{}
  }
  return null;
}

export function approvedRecordings(directory){
  if(!directory)return [];
  const index=read(path.join(directory,'index.json')),result=[];
  for(const entry of index.lessons){
    const bytes=fs.readFileSync(path.join(directory,entry.url));assert.equal(hash(bytes),entry.sha256);
    const lesson=JSON.parse(bytes);
    for(const clip of [...lesson.steps,...Object.values(lesson.replyClips??{}),...Object.values(lesson.replays??{})]){
      if(clip.speech&&clip.audio)result.push({directory,lesson,clip});
    }
  }
  return result;
}

function copyImmutable(from,to){
  fs.mkdirSync(path.dirname(to),{recursive:true});
  if(fs.existsSync(to))assert.equal(hash(fs.readFileSync(to)),hash(fs.readFileSync(from)),'Existing immutable audio differs');
  else fs.copyFileSync(from,to,fs.constants.COPYFILE_EXCL);
}

export async function produceStepRecording(speech,{output,approved=[],produce=false,anchorPrefix,
  transcode,trimDigitalSilence}={}){
  const plan=recordingPlan(speech,{anchorPrefix}),stem=path.join(output,'cache',plan.key);
  const proofFile=stem+'.proof.json';
  if(fs.existsSync(proofFile)){
    const item=read(proofFile),bytes=fs.readFileSync(path.join(output,item.audio.url));
    assert.equal(hash(bytes),item.audio.sha256);assert.deepEqual(item.config,plan.config);
    if(speech.lang==='en')assert(prosodyQa(speech.text,item.alignment,{syllables:speech.syllables,weakArticle:item.weakArticle===true}).passed);
    return {...item,phones:alignmentCues(item.alignment,item.audio.duration,speech.lang).phones,reused:true};
  }
  const old=qualifiedReuse(approved,speech);
  if(old){
    const audio={...old.clip.audio};
    copyImmutable(path.join(old.directory,audio.url),path.join(output,audio.url));
    const measured=alignmentCues(old.alignment,audio.duration,speech.lang);assert(measured.usable);
    const item={schema:'snow-speaks.step-audio-proof/2',key:plan.key,config:plan.config,displayText:speech.text,ttsText:plan.ttsText,
      audio,duration:audio.duration,alignment:old.alignment,visemes:measured.cues,proof:old.proof.proof,
      preservedAcceptedAudio:true,...(old.proof.weakArticle?{weakArticle:true}:{}),sourceAudioSha256:old.clip.audio.sha256,sourceProofSha256:hash(fs.readFileSync(old.proofFile))};
    save(proofFile,item);
    const publicProof=path.join(output,'cache',path.basename(audio.url,'.mp3')+'.proof.json');
    if(!fs.existsSync(publicProof))save(publicProof,item);
    if(old.localWav)copyImmutable(old.localWav,stem+'.clip.wav');
    return {...item,phones:measured.phones,reused:true};
  }
  assert(produce,'New or unqualified audio requires --produce: '+speech.text);
  assert(!(speech.lang==='en'&&normalizedEnglishTokens(speech.text).length===1&&!plan.anchored),
    'Weak article a must reuse verified contextual audio; never synthesize the alphabet letter');
  const sourceFile=stem+'.source.wav',sourceMetadata=stem+'.source.json';
  let synthesis;
  if(fs.existsSync(sourceFile)){
    synthesis=read(sourceMetadata);assert.equal(synthesis.synthesisText,plan.synthesisText);
    assert.equal(hash(fs.readFileSync(sourceFile)),synthesis.wavSha256);
  }else{
    const result=await synthesize(plan.synthesisText,{voice:403008,speed:0});
    fs.writeFileSync(sourceFile,result.wav,{flag:'wx'});
    synthesis={synthesisText:plan.synthesisText,wavSha256:hash(result.wav),duration:readWave(result.wav).duration,voice:403008,speed:0};
    save(sourceMetadata,synthesis);
  }
  const fullWave=fs.readFileSync(sourceFile),source=readWave(fullWave);let alignment,duration,anchor;
  const clipped=stem+'.clip.wav';
  if(plan.anchored){
    const prefixFile=stem+'.carrier.alignment.json';
    let prefix;
    if(fs.existsSync(prefixFile))prefix=read(prefixFile);
    else{prefix=await assess(fullWave,{text:plan.synthesisText,language:'zh',strictness:2});save(prefixFile,prefix);}
    const prefixRows=[];
    for(const row of prefix.Words??[]){
      const text=row.ReferenceWord||row.Word||'';
      if(normalizedEnglishTokens(text).join(' ')===soundKey(plan.ttsText))break;
      if(Number(row.MatchTag)===0&&/\p{Script=Han}/u.test(text))prefixRows.push(row);
    }
    const prefixPhones=prefixRows.flatMap(row=>row.PhoneInfos??[]);
    assert(prefixPhones.length,'Teaching carrier requires real Chinese phoneme alignment');
    const carrierEnd=Math.max(...prefixPhones.map(phone=>Number(phone.MemEndTime)/1000));
    let quietStart=null,roughFrom=null;
    for(let at=Math.ceil(carrierEnd*16000);at<Math.min(source.pcm.length/2,(carrierEnd+1.2)*16000);at++){
      if(Math.abs(source.pcm.readInt16LE(at*2))<=16){quietStart??=at;if(at-quietStart>=1280){roughFrom=quietStart+640;break;}}
      else quietStart=null;
    }
    assert(roughFrom!==null,'No pure-silence valley after measured teaching carrier');
    const rough=pcmWave(source.pcm.subarray(roughFrom*2));
    const roughFile=stem+'.rough.alignment.json';let roughAlignment;
    if(fs.existsSync(roughFile))roughAlignment=read(roughFile);
    else{roughAlignment=await assess(rough,{text:plan.ttsText,language:'en',strictness:2});save(roughFile,roughAlignment);}
    const extraction=extractAnchoredWordPcm({pcm:source.pcm,alignment:roughAlignment,target:speech.text,
      carrierEndSeconds:carrierEnd,alignmentOffsetSeconds:roughFrom/16000});
    if(!fs.existsSync(clipped))fs.writeFileSync(clipped,pcmWave(extraction.pcm),{flag:'wx'});
    else assert.equal(hash(readWave(fs.readFileSync(clipped)).pcm),hash(extraction.pcm));
    duration=extraction.pcm.length/32000;
    const localFile=stem+'.alignment.json';
    if(fs.existsSync(localFile))alignment=read(localFile);
    else{alignment=await assess(fs.readFileSync(clipped),{text:plan.ttsText,language:'en',strictness:2});save(localFile,alignment);}
    anchor={text:plan.synthesisText,sourceWavSha256:synthesis.wavSha256,sourceWavPath:path.relative(output,sourceFile),localPcmPath:path.relative(output,clipped),sourceAlignment:prefix,
      sourceEnglishRoughAlignment:roughAlignment,roughOffsetSeconds:roughFrom/16000,...extraction.proof};
  }else{
    const sourceAlignmentFile=stem+'.source.alignment.json';let sourceAlignment;
    if(fs.existsSync(sourceAlignmentFile))sourceAlignment=read(sourceAlignmentFile);
    else{sourceAlignment=await assess(fullWave,{text:plan.ttsText,language:speech.lang,strictness:2});save(sourceAlignmentFile,sourceAlignment);}
    const measured=alignmentCues(sourceAlignment,source.duration,speech.lang);assert(measured.usable);
    assert(!fs.existsSync(clipped),'Incomplete clip cache must be inspected before retry');
    const trimmed=trimDigitalSilence(sourceFile,clipped,sourceAlignment,measured);
    alignment=trimmed.report;duration=trimmed.duration;
  }
  if(speech.lang==='en'){
    const qa=prosodyQa(speech.text,alignment,{syllables:speech.syllables});
    assert(qa.passed,'Prosody QA requires a new natural recording: '+speech.text+' '+JSON.stringify(qa.errors));
  }
  const measured=alignmentCues(alignment,duration,speech.lang);assert(measured.usable,'Local phoneme alignment is incomplete');
  const mp3=path.join(output,'media',plan.key+'.mp3');assert(!fs.existsSync(mp3),'Refusing to overwrite an existing MP3');
  const compressed=transcode(clipped,mp3),bytes=fs.readFileSync(mp3);
  const audio={url:'media/'+plan.key+'.mp3',sha256:hash(bytes),bytes:bytes.length,duration};
  const item={schema:'snow-speaks.step-audio-proof/2',key:plan.key,config:plan.config,displayText:speech.text,ttsText:plan.ttsText,
    duration,audio,alignment,visemes:measured.cues,proof:{wavSha256:synthesis.wavSha256,...compressed},...(anchor?{anchor}:{})};
  save(proofFile,item);return {...item,phones:measured.phones,reused:false};
}

export async function productionMain(args,{resolveFocus,transcode,trimDigitalSilence}){
  let output,produce=false,reuseFrom,anchorPrefix;const files=[];
  for(let i=0;i<args.length;i++){
    if(args[i]==='--output')output=path.resolve(args[++i]);
    else if(args[i]==='--reuse-from')reuseFrom=path.resolve(args[++i]);
    else if(args[i]==='--anchor-prefix')anchorPrefix=args[++i];
    else if(args[i]==='--produce')produce=true;
    else if(args[i].startsWith('--'))throw Error('Unknown option '+args[i]);
    else files.push(path.resolve(args[i]));
  }
  assert(output&&output.startsWith(path.join(app,'work')+path.sep)&&files.length&&files.length<=3,
    'Usage: build-step-lesson-media.mjs <scripts...> --output <App/work/output> [--reuse-from accepted-output] [--produce]');
  const lessons=files.map(file=>({file,data:read(file)}));
  for(const {data}of lessons)assert(lintLessonScript(data).passed,'Authored script lint failed: '+data.id);
  const approved=approvedRecordings(reuseFrom),results=new Map(),entries=[];
  for(const folder of ['cache','media','lessons'])fs.mkdirSync(path.join(output,folder),{recursive:true});
  async function compileStep(step){
    const result=structuredClone(step);if(!step.speech)return result;
    const plan=recordingPlan(step.speech,{anchorPrefix});
    let recording=results.get(plan.key);
    if(!recording){recording=await produceStepRecording(step.speech,{output,approved,produce,anchorPrefix,transcode,trimDigitalSilence});results.set(plan.key,recording);}
    result.audio=recording.audio;result.visemes=recording.visemes;result.captionTimeline=[[0,step.speech.text]];
    result.focusTimeline=resolveFocus(recording,step.speech,step.board,step.highlight);return result;
  }
  for(const {file,data}of lessons){
    const steps=[];for(const step of data.steps)steps.push(await compileStep(step));
    const replyClips={};for(const [key,step]of Object.entries(data.replyClips??{}))replyClips[key]=await compileStep(step);
    const replays={},vocabulary=[];
    for(const step of [...steps,...Object.values(replyClips)])if(step.speech?.lang==='en'){
      const replayKey=step.speech.text.trim().toLowerCase();replays[replayKey]??=structuredClone(step);
      const words=normalizedEnglishTokens(step.speech.text);
      if(words.length===1&&step.board.pos&&!vocabulary.some(value=>value.word===words[0]))vocabulary.push({word:words[0],meaning:step.board.zh,ipa:step.board.ipa??'',wordClass:step.board.pos,replayKey});
    }
    const compiled={schema:'snow-speaks.step-lesson/1',id:data.id,title:data.title,objective:data.objective,
      sourceSha256:hash(fs.readFileSync(file)),voice:403008,steps,replyClips,replays,vocabulary};
    const prior=approved.find(item=>item.lesson.id===data.id)?.lesson;
    if(prior?.feedback)compiled.feedback=structuredClone(prior.feedback);
    const name='lessons/'+data.id+'.json';fs.writeFileSync(path.join(output,name),JSON.stringify(compiled,null,2)+'\n');
    const bytes=fs.readFileSync(path.join(output,name));entries.push({id:data.id,title:data.title,url:name,sha256:hash(bytes),bytes:bytes.length,steps:steps.length,audioSteps:steps.filter(step=>step.audio).length});
  }
  const catalog={schema:'snow-speaks.step-catalog/1',revision:'step-natural-20261201',lessons:entries};
  fs.writeFileSync(path.join(output,'index.json'),JSON.stringify(catalog,null,2)+'\n');
  const used=new Set(['index.json',...entries.map(entry=>entry.url)]);
  function collect(value){if(Array.isArray(value))value.forEach(collect);else if(value&&typeof value==='object'){if(value.audio?.url){used.add(value.audio.url);if(!fs.existsSync(path.join(output,value.audio.url))&&reuseFrom)copyImmutable(path.join(reuseFrom,value.audio.url),path.join(output,value.audio.url));}Object.values(value).forEach(collect);}}
  for(const entry of entries)collect(read(path.join(output,entry.url)));
  fs.writeFileSync(path.join(output,'asset-manifest.json'),JSON.stringify({schema:'snow-speaks.step-assets/1',files:[...used].map(file=>{const bytes=fs.readFileSync(path.join(output,file));return {path:file,bytes:bytes.length,sha256:hash(bytes)};})},null,2)+'\n');
  const report={passed:true,voice:403008,speed:0,recordings:results.size,reused:[...results.values()].filter(value=>value.reused).length,
    generated:[...results.values()].filter(value=>!value.reused).length,allMediaExternal:true,allVisemesFromMeasuredAlignment:true,contextAnchoringForNewIsolatedWords:true};
  fs.writeFileSync(path.join(output,'production-report.json'),JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify(report));
}
