import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {lintLessonScript} from './lint-lesson-script.mjs';
import {stepLessonContract} from './step-lesson-contract.mjs';
import {validatedTtsText,normalizedEnglishTokens,prosodyQa,extractAnchoredUtterancePcm,findTeachingCarrierValley} from './step-prosody.mjs';
import {readStepAudioEvidence} from './step-audio-evidence.mjs';
import {buildPilotScene, pilotRoomSourceId, pilotSceneProfile} from './step-pilot-scenes.mjs';

const app=fileURLToPath(new URL('../',import.meta.url));
const {synthesize,assess,alignmentCues,readWave,pcmWave,versions}=await import(pathToFileURL(path.resolve(app,'../server/services/tencent-speech.mjs')));
const hash=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const read=file=>JSON.parse(fs.readFileSync(file,'utf8').replace(/^\uFEFF/,''));
const save=(file,value)=>{assert(!fs.existsSync(file),'Refusing to overwrite existing recording proof: '+file);fs.writeFileSync(file,JSON.stringify(value,null,2)+'\n',{flag:'wx'});};
const soundKey=text=>normalizedEnglishTokens(text).join(' ');
const options={provider:'tencent',model:versions.tts,voice:403008,speed:0,rate:16000,pcm:'s16le-mono'};
const defaultCatalog=path.resolve(app,'../server/data/guided/published-courses.json');
const defaultLessons=path.resolve(app,'../media/lessons');
const acceptedTrial=path.resolve(app,'../media/step-v11');
const formalId=/^[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+$/;
const trialId=/^sample-[a-z0-9]+(?:-[a-z0-9]+)*$/;
const audioUrl=/^media\/[a-f0-9]{64}\.mp3$/;
const draftFiles=['lesson-script.json','lint-report.json','review.md'];

function readFormalDraft(destination,expectedBytes,lint){
  if(!fs.existsSync(destination))return null;
  assert(!fs.existsSync(path.join(destination,'archive-manifest.json')),'Refusing to replace a frozen course archive: '+destination);
  assert(fs.lstatSync(destination).isDirectory(),'Course draft must be a real directory: '+destination);
  assert.deepEqual(fs.readdirSync(destination),['source'],'Expected a source-only course draft: '+destination);
  const source=path.join(destination,'source');
  assert(fs.lstatSync(source).isDirectory(),'Course draft source must be a real directory');
  assert.deepEqual(fs.readdirSync(source).sort(),draftFiles,'Course draft requires the reviewed JSON, Markdown and lint report');
  const files=new Map(draftFiles.map(name=>{
    const file=path.join(source,name);
    assert(fs.lstatSync(file).isFile(),'Draft source must be a regular file: '+name);
    return [name,fs.readFileSync(file)];
  }));
  assert(expectedBytes.equals(files.get('lesson-script.json')),'Selected course script differs from its canonical draft');
  const {source:sourcePath,...report}=JSON.parse(files.get('lint-report.json').toString('utf8').replace(/^\uFEFF/,''));
  assert.deepEqual(report,lint,'Reviewed lint report differs from the machine gate');
  assert(files.get('review.md').toString('utf8').trim(),'Course review Markdown is empty');
  return files;
}

export function recordingPlan(speech,{anchorPrefix,neutralExclamationBoundary=false}={}){
  const ttsText=validatedTtsText(speech),words=normalizedEnglishTokens(ttsText);
  const isolatedWord=speech.lang==='en'&&words.length===1;
  const isolatedPhrase=speech.lang==='en'&&words.length>1&&speech.isolated===true;
  const anchored=(isolatedWord&&words[0]!=='a')||isolatedPhrase;
  let synthesisText=ttsText;
  if(anchored){
    const prefix=anchorPrefix??(isolatedPhrase?'先听这个短语：':'先听这个词：');
    assert(/\p{Script=Han}/u.test(prefix)&&!/[A-Za-z]/.test(prefix),'Recording carrier must be a Chinese teaching prompt');
    if(neutralExclamationBoundary)assert(isolatedWord&&ttsText.endsWith('!'),'Neutral boundary is only for an isolated exclamation');
    const target=isolatedPhrase?ttsText:ttsText.trim().replace(neutralExclamationBoundary?/[.!]$/:/\.$/,'');
    synthesisText=prefix+target+(/[.!?]$/.test(target)?'':'。');
  }
  const config={...options,language:speech.lang,text:ttsText};
  const key=hash(JSON.stringify({schema:'natural-step-recording/2',config,synthesisText,anchored,
    ...(ttsText!==speech.text?{displayText:speech.text}:{})}));
  return {key,config,ttsText,synthesisText,anchored};
}

function qualifiedReuse(approved,speech,requireLocalPcm){
  for(const item of approved){
    if(item.clip.speech?.lang!==speech.lang||item.clip.speech.text!==speech.text)continue;
    try{
      const evidence=readStepAudioEvidence(item.directory,item.clip),proof=evidence.proof;
      assert(!proof.contextualContentSlice,'Content words cannot reuse coarticulated context cuts');
      if(speech.isolated===true&&normalizedEnglishTokens(speech.text).length>1)assert(proof.anchor,'An isolated phrase needs carrier provenance');
      assert.equal(proof.config.voice,403008);assert.equal(proof.config.speed,0);
      assert.equal(proof.ttsText??proof.config.text,validatedTtsText(speech));
      if(speech.lang==='en')assert(prosodyQa(speech.text,evidence.alignment,{syllables:speech.syllables,weakArticle:proof.weakArticle===true}).passed);
      assert(proof.proof.correlation>=.98);
      const localPcm=evidence.localWav??(proof.anchor&&evidencePath(item.directory,proof.anchor.localPcmPath));
      if(requireLocalPcm)assert(localPcm&&fs.lstatSync(localPcm).isFile(),'An approved recording requires local PCM evidence');
      if(proof.anchor)assert(fs.lstatSync(evidencePath(item.directory,proof.anchor.sourceWavPath)).isFile());
      return {...item,...evidence,localPcm};
    }catch{}
  }
  return null;
}

export function approvedRecordings(directory){
  if(!directory)return [];
  const index=read(path.join(directory,'index.json')),result=[];
  for(const entry of index.lessons){
    assert(formalId.test(entry.id)||trialId.test(entry.id),'Invalid accepted lesson ID');
    assert.equal(entry.url,'lessons/'+entry.id+'.json','Invalid accepted lesson path');
    const bytes=fs.readFileSync(path.join(directory,entry.url));assert.equal(hash(bytes),entry.sha256);
    const lesson=JSON.parse(bytes);
    for(const clip of [...lesson.steps,...Object.values(lesson.replyClips??{}),...Object.values(lesson.replays??{})]){
      if(clip.speech&&clip.audio){assert(audioUrl.test(clip.audio.url),'Invalid accepted media path');result.push({directory,lesson,clip});}
    }
  }
  return result;
}

function copyImmutable(from,to){
  fs.mkdirSync(path.dirname(to),{recursive:true});
  if(fs.existsSync(to))assert.equal(hash(fs.readFileSync(to)),hash(fs.readFileSync(from)),'Existing immutable audio differs');
  else fs.copyFileSync(from,to,fs.constants.COPYFILE_EXCL);
}

function evidencePath(directory,relative){
  assert(typeof relative==='string'&&!path.isAbsolute(relative),'Evidence paths must be relative');
  const file=path.resolve(directory,relative);
  assert(file.startsWith(directory+path.sep),'Evidence path escapes the approved package');
  return file;
}

export async function produceStepRecording(speech,{output,approved=[],produce=false,anchorPrefix,neutralExclamationBoundary,
  transcode,trimDigitalSilence,requireLocalPcm=false,synthesizeRecording=synthesize,assessRecording=assess}={}){
  const plan=recordingPlan(speech,{anchorPrefix,neutralExclamationBoundary}),stem=path.join(output,'cache',plan.key);
  const proofFile=stem+'.proof.json';
  if(fs.existsSync(proofFile)){
    const item=read(proofFile),bytes=fs.readFileSync(path.join(output,item.audio.url));
    assert.equal(hash(bytes),item.audio.sha256);assert.deepEqual(item.config,plan.config);
    if(speech.lang==='en')assert(prosodyQa(speech.text,item.alignment,{syllables:speech.syllables,weakArticle:item.weakArticle===true}).passed);
    return {...item,phones:alignmentCues(item.alignment,item.audio.duration,speech.lang).phones,reused:true};
  }
  const old=qualifiedReuse(approved,speech,requireLocalPcm);
  if(old){
    const audio={...old.clip.audio};
    copyImmutable(path.join(old.directory,audio.url),path.join(output,audio.url));
    const measured=alignmentCues(old.alignment,audio.duration,speech.lang);assert(measured.usable);
    const sourceProofPath='source/reuse/'+plan.key+'.proof.json';
    copyImmutable(old.proofFile,path.join(output,sourceProofPath));
    const originalKey=old.proof.key??path.basename(audio.url,'.mp3');
    const anchor=old.proof.anchor?{...old.proof.anchor,sourceWavPath:'cache/'+plan.key+'.source.wav',localPcmPath:'cache/'+plan.key+'.clip.wav'}:null;
    if(anchor)copyImmutable(evidencePath(old.directory,old.proof.anchor.sourceWavPath),path.join(output,anchor.sourceWavPath));
    else{
      for(const [names,destination] of [[['.source.wav','.wav'],'.source.wav'],
        [['.source.alignment.json','.alignment.json'],'.source.alignment.json']]){
        const original=names.map(name=>path.join(old.directory,'cache',originalKey+name)).find(file=>fs.existsSync(file));
        if(original)copyImmutable(original,stem+destination);
      }
    }
    if(old.localPcm)copyImmutable(old.localPcm,stem+'.clip.wav');
    const item={schema:'snow-speaks.step-audio-proof/2',key:plan.key,config:plan.config,displayText:speech.text,ttsText:plan.ttsText,
      audio,duration:audio.duration,alignment:old.alignment,visemes:measured.cues,proof:old.proof.proof,
      preservedAcceptedAudio:true,...(old.proof.weakArticle?{weakArticle:true}:{}),...(anchor?{anchor}:{}),
      ...(old.proof.sourceCorrection?{sourceCorrection:old.proof.sourceCorrection}:{}),sourceAudioSha256:old.clip.audio.sha256,
      sourceProofPath,sourceProofSha256:hash(fs.readFileSync(old.proofFile))};
    save(proofFile,item);
    const publicProof=path.join(output,'cache',path.basename(audio.url,'.mp3')+'.proof.json');
    if(!fs.existsSync(publicProof))save(publicProof,item);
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
    const result=await synthesizeRecording(plan.synthesisText,{voice:403008,speed:0});
    fs.writeFileSync(sourceFile,result.wav,{flag:'wx'});
    synthesis={synthesisText:plan.synthesisText,wavSha256:hash(result.wav),duration:readWave(result.wav).duration,voice:403008,speed:0};
    save(sourceMetadata,synthesis);
  }
  const fullWave=fs.readFileSync(sourceFile),source=readWave(fullWave);let alignment,duration,anchor,trimMargins;
  const clipped=stem+'.clip.wav';
  if(plan.anchored){
    const prefixFile=stem+'.carrier.alignment.json';
    let prefix;
    if(fs.existsSync(prefixFile))prefix=read(prefixFile);
    else{prefix=await assessRecording(fullWave,{text:plan.synthesisText,language:'zh',strictness:2});save(prefixFile,prefix);}
    const carrierValley=findTeachingCarrierValley(source.pcm,prefix,speech.text);
    const roughFrom=carrierValley.toSample-1040;
    const rough=pcmWave(source.pcm.subarray(roughFrom*2));
    const roughFile=stem+'.rough.alignment.json';let roughAlignment;
    if(fs.existsSync(roughFile))roughAlignment=read(roughFile);
    else{roughAlignment=await assessRecording(rough,{text:plan.ttsText,language:'en',strictness:2});save(roughFile,roughAlignment);}
    const extraction=extractAnchoredUtterancePcm({pcm:source.pcm,alignment:roughAlignment,target:speech.text,
      carrierEndSeconds:carrierValley.fromSample/16000,alignmentOffsetSeconds:roughFrom/16000,carrierValley});
    if(!fs.existsSync(clipped))fs.writeFileSync(clipped,pcmWave(extraction.pcm),{flag:'wx'});
    else assert.equal(hash(readWave(fs.readFileSync(clipped)).pcm),hash(extraction.pcm));
    duration=extraction.pcm.length/32000;
    const localFile=stem+'.alignment.json';
    if(fs.existsSync(localFile))alignment=read(localFile);
    else{alignment=await assessRecording(fs.readFileSync(clipped),{text:plan.ttsText,language:'en',strictness:2});save(localFile,alignment);}
    anchor={text:plan.synthesisText,sourceWavSha256:synthesis.wavSha256,sourceWavPath:path.relative(output,sourceFile).split(path.sep).join('/'),localPcmPath:path.relative(output,clipped).split(path.sep).join('/'),sourceAlignment:prefix,
      sourceEnglishRoughAlignment:roughAlignment,roughOffsetSeconds:roughFrom/16000,carrierValley,...extraction.proof};
  }else{
    const sourceAlignmentFile=stem+'.source.alignment.json';let sourceAlignment;
    if(fs.existsSync(sourceAlignmentFile))sourceAlignment=read(sourceAlignmentFile);
    else{sourceAlignment=await assessRecording(fullWave,{text:plan.ttsText,language:speech.lang,strictness:2});save(sourceAlignmentFile,sourceAlignment);}
    const measured=alignmentCues(sourceAlignment,source.duration,speech.lang);
    assert(measured.usable,'Source phoneme alignment is incomplete');
    assert(!fs.existsSync(clipped),'Incomplete clip cache must be inspected before retry');
    const trimmed=trimDigitalSilence(sourceFile,clipped,sourceAlignment,measured);
    alignment=trimmed.report;duration=trimmed.duration;
    trimMargins={removedLeadingSeconds:trimmed.removedLeadingSeconds,removedTrailingSeconds:trimmed.removedTrailingSeconds};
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
    duration,audio,alignment,visemes:measured.cues,proof:{wavSha256:synthesis.wavSha256,...compressed,...trimMargins},...(anchor?{anchor}:{})};
  save(proofFile,item);return {...item,phones:measured.phones,reused:false};
}

export function preflightProduction(args,{catalogFile=defaultCatalog,lessonsRoot=defaultLessons,workRoot=path.join(app,'work')}={}){
  const flags={},files=[];
  for(let i=0;i<args.length;i++){
    const arg=args[i];
    if(['--check','--produce'].includes(arg))flags[arg]=true;
    else if(['--output','--reuse-from','--anchor-prefix','--course-id'].includes(arg)){
      assert(args[i+1]&&!args[i+1].startsWith('--'),'Missing value for '+arg);
      assert(!flags[arg],'Duplicate option '+arg);
      flags[arg]=args[++i];
    }else if(arg.startsWith('--'))throw Error('Unknown option '+arg);
    else files.push(path.resolve(arg));
  }
  const courseId=flags['--course-id'];
  if(courseId)assert(formalId.test(courseId),'Invalid formal course ID');
  if(!files.length&&courseId)files.push(path.join(lessonsRoot,courseId,'source','lesson-script.json'));
  assert(files.length,'Usage: build-step-lesson-media.mjs --course-id <ID> [--check|--produce] or provide explicit scripts');
  assert(!(flags['--check']&&flags['--produce']),'--check cannot be combined with --produce');
  const catalog=read(catalogFile);
  assert.equal(catalog.schema,'snow-speaks.formal-library-catalog/1','The published formal course catalog is required');
  const byId=new Map(catalog.courses.map(entry=>[entry.id,entry]));
  assert.equal(byId.size,catalog.courses.length,'Duplicate published course ID');
  const seen=new Set();
  const lessons=files.map(file=>{
    const bytes=fs.readFileSync(file),data=JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/,''));
    assert.equal(data.schema,'snow-speaks.lesson-script/1','Expected an authored V11 lesson script');
    assert(typeof data.id==='string'&&!seen.has(data.id),'Missing or duplicate lesson ID: '+data.id);
    seen.add(data.id);
    const entry=byId.get(data.id);
    assert(entry?formalId.test(data.id):trialId.test(data.id),'Unknown or invalid published course ID: '+data.id);
    if(entry){
      assert.equal(data.title,entry.title,'Authored title must match the published catalog: '+data.id);
      assert.equal(data.objective,entry.goal,'Authored objective must match the published catalog: '+data.id);
    }
    const lint=lintLessonScript(data);
    assert(lint.passed,'Authored script lint failed: '+data.id+' '+JSON.stringify(lint.issues));
    if(entry){
      const contract=stepLessonContract(data);
      assert(contract.passed,'Authored V11 contract failed: '+data.id+' '+JSON.stringify(contract.errors));
      assert(!data.steps.some(step=>step.speech&&step.practice),'Formal spoken demos and answer windows must be separate: '+data.id);
    }
    return {data,bytes,entry,lint};
  });
  const formal=Boolean(lessons[0].entry);
  assert(lessons.every(lesson=>Boolean(lesson.entry)===formal),'Build formal and trial scripts in separate commands');
  if(flags['--course-id'])assert(formal&&lessons.length===1&&lessons[0].data.id===flags['--course-id'],'--course-id must match the single formal script');
  if(formal&&flags['--produce'])assert(flags['--course-id'],'Formal recording requires one explicit matching --course-id');
  const output=flags['--output']&&path.resolve(flags['--output']);
  if(formal)assert(!output,'Formal course output is fixed to media/lessons/<courseId>');
  else if(!flags['--check'])assert(output?.startsWith(workRoot+path.sep),'Trial output must be below App/work');
  return {lessons,formal,catalogFile,lessonsRoot,output,produce:Boolean(flags['--produce']),check:Boolean(flags['--check']),
    reuseFrom:flags['--reuse-from']&&path.resolve(flags['--reuse-from']),anchorPrefix:flags['--anchor-prefix']};
}

function listFiles(root,relative=''){
  return fs.readdirSync(path.join(root,relative),{withFileTypes:true}).flatMap(entry=>{
    const file=relative?relative+'/'+entry.name:entry.name;
    if(entry.isDirectory())return listFiles(root,file);
    assert(entry.isFile(),'Archive contains a non-regular entry: '+file);
    return [file];
  });
}

function manifestFiles(root,files){
  return [...files].sort().map(file=>{
    const fullPath=path.join(root,file);
    assert(fs.lstatSync(fullPath).isFile(),'Manifest requires a regular file: '+file);
    const bytes=fs.readFileSync(fullPath);
    return {path:file,bytes:bytes.length,sha256:hash(bytes)};
  });
}

function writeArchiveManifest(output,courseId){
  const name='archive-manifest.json';
  const files=manifestFiles(output,listFiles(output).filter(file=>file!==name));
  fs.writeFileSync(path.join(output,name),JSON.stringify({schema:'snow-speaks.step-archive/1',courseId,files},null,2)+'\n');
}

async function compileCandidate(lessons,{output,approved,baseline,reuseFrom,produce,anchorPrefix,resolveFocus,transcode,
  trimDigitalSilence,record=produceStepRecording}){
  const entries=[],results=new Map(),compiledLessons=[];
  const roomRecordings=new Map();
  for(const folder of ['cache','media','lessons'])fs.mkdirSync(path.join(output,folder),{recursive:true});
  async function compileStep(step,lessonId){
    const result=structuredClone(step);
    if(!result.speech)return result;
    if(baseline&&result.stage==='chunk'&&result.speech.lang==='en')result.speech.isolated=true;
    const plan=recordingPlan(result.speech,{anchorPrefix});
    let recording=results.get(plan.key);
    if(!recording){
      recording=await record(result.speech,{output,approved,produce,anchorPrefix,transcode,trimDigitalSilence,requireLocalPcm:Boolean(baseline)});
      results.set(plan.key,recording);
    }
    if(baseline&&recording.ttsText!==undefined&&recording.ttsText!==validatedTtsText(result.speech)){
      const selected={...result.speech,ttsText:recording.ttsText};
      validatedTtsText(selected);
      result.speech=selected;
    }
    if(lessonId&&step.id===pilotRoomSourceId(lessonId))roomRecordings.set(lessonId,recording);
    const scene=pilotSceneProfile(lessonId,result);
    if(scene)recording=buildPilotScene({output,style:scene,dry:recording,room:roomRecordings.get(lessonId),
      readWave,pcmWave,alignmentCues,transcode});
    result.audio=recording.audio;
    result.visemes=recording.visemes;
    result.captionTimeline=[[0,result.speech.text]];
    result.focusTimeline=resolveFocus(recording,result.speech,result.board,result.highlight);
    return result;
  }
  async function compileClips(clips,lessonId){
    const entries=[];
    for(const [key,step]of Object.entries(clips??{}))entries.push([key,await compileStep(step,lessonId)]);
    return Object.fromEntries(entries);
  }
  function cachedMedia(value,used,source){
    if(!value||typeof value!=='object')return;
    if(value.audio?.url){
      const file=value.audio.url;
      assert(audioUrl.test(file),'Invalid compiled media path: '+file);
      const target=path.join(output,file);
      if(source)copyImmutable(path.join(source,file),target);
      assert(fs.existsSync(target),'Compiled media is absent: '+file);
      used.add(file);
    }
    for(const item of Object.values(value))cachedMedia(item,used,source);
  }
  for(const {data,bytes,entry,lint} of lessons){
    const steps=[];
    for(const step of data.steps)steps.push(await compileStep(step,entry?.id));
    const replyClips=await compileClips(data.replyClips,entry?.id);
    const replays=Object.assign(Object.create(null),await compileClips(data.replays)),vocabulary=[];
    for(const step of [...steps,...Object.values(replyClips),...Object.values(replays)])
      if(step.speech?.lang==='en'&&!pilotSceneProfile(entry?.id,step)){
      const replayKey=step.speech.text.trim().toLowerCase();
      replays[replayKey]??=structuredClone(step);
      const words=normalizedEnglishTokens(step.speech.text);
      if(words.length===1&&step.board?.pos&&!vocabulary.some(value=>value.word===words[0]))
        vocabulary.push({word:words[0],meaning:step.board.zh,ipa:step.board.ipa??'',wordClass:step.board.pos,replayKey});
    }
    const compiled={schema:'snow-speaks.step-lesson/1',id:data.id,title:data.title,objective:data.objective,
      sourceSha256:hash(bytes),voice:403008,steps,replyClips,replays,vocabulary};
    const prior=approved.find(item=>item.lesson.id===data.id)?.lesson;
    if(entry){
      const targets=new Set(steps.filter(step=>step.practice?.mode==='repeat').flatMap(step=>normalizedEnglishTokens(step.practice.target)));
      for(const word of targets){
        const existing=Object.values(replays).find(clip=>clip.speech?.lang==='en'&&soundKey(clip.speech.text)===word);
        assert(existing||!Object.hasOwn(replays,word),'Authored replay key collides with a correction word: '+word);
        const accepted=approved.find(item=>item.clip.speech.lang==='en'&&soundKey(item.clip.speech.text)===word);
        const syllables=data.correctionSyllables?.[word];
        const text=accepted?.clip.speech.text??word+'.';
        const clip=existing??await compileStep({id:'correction-word-'+word.replaceAll("'",''),
          speech:{lang:'en',text,...(syllables?{syllables}:{})},board:{en:text},highlight:{phrase:text,occurrence:0}});
        if(!Object.hasOwn(replays,word))replays[word]=clip;
      }
      for(const item of data.vocabularyProgression?.newFocus??[]){
        if(!item.term||!item.meaning||!item.wordClass)continue;
        const term=soundKey(item.term);
        if(normalizedEnglishTokens(term).length!==1)continue;
        const replay=Object.entries(replays).find(([,clip])=>clip.speech?.lang==='en'&&clip.speech.text.toLowerCase()===item.term.toLowerCase())
          ??Object.entries(replays).find(([,clip])=>clip.speech?.lang==='en'&&soundKey(clip.speech.text)===term);
        if(!replay)continue;
        const preferred={word:term,meaning:item.meaning,ipa:item.ipa??'',wordClass:item.wordClass,replayKey:replay[0]};
        const index=vocabulary.findIndex(entry=>entry.word===term);
        if(index<0)vocabulary.push(preferred);
        else vocabulary[index]=preferred;
      }
      const {early,openHints,...pools}=baseline.feedback;
      compiled.feedback={...structuredClone(pools),openHints:{}};
      cachedMedia(pools,new Set(),baseline.directory);
      const hints=await compileClips(data.feedback?.openHints);
      for(const step of steps.filter(step=>step.practice?.mode==='open')){
        const {feedbackKey,promptClipId}=step.practice;
        const hint=Object.hasOwn(hints,feedbackKey)?hints[feedbackKey]:replyClips[promptClipId];
        assert(hint?.speech?.lang==='zh'&&hint.audio,'An open feedback hint must be a cached Chinese clip: '+feedbackKey);
        Object.defineProperty(compiled.feedback.openHints,feedbackKey,{value:hint,enumerable:true,configurable:true,writable:true});
      }
      const compiledLint=lintLessonScript(compiled);
      assert(compiledLint.passed,'Compiled lesson lint failed: '+data.id+' '+JSON.stringify(compiledLint.issues));
      fs.mkdirSync(path.join(output,'source'),{recursive:true});
      fs.writeFileSync(path.join(output,'source/lesson-script.json'),bytes,{flag:'wx'});
      save(path.join(output,'source/catalog-entry.json'),entry);
      save(path.join(output,'source/lint-report.json'),lint);
      save(path.join(output,'source/compiled-lint-report.json'),compiledLint);
      copyImmutable(path.join(baseline.directory,'feedback-production-report.json'),path.join(output,'source/approved-feedback-report.json'));
    }else if(prior?.feedback){
      compiled.feedback=structuredClone(prior.feedback);
      cachedMedia(compiled.feedback,new Set(),reuseFrom);
    }
    const url='lessons/'+data.id+'.json';
    const encoded=Buffer.from(JSON.stringify(compiled,null,2)+'\n');
    fs.writeFileSync(path.join(output,url),encoded);
    entries.push({id:data.id,title:data.title,url,sha256:hash(encoded),bytes:encoded.length,steps:steps.length,audioSteps:steps.filter(step=>step.audio).length});
    compiledLessons.push(compiled);
  }
  const catalog={schema:'snow-speaks.step-catalog/1',revision:baseline?'step-engine-v11':'step-natural-20261201',lessons:entries};
  fs.writeFileSync(path.join(output,'index.json'),JSON.stringify(catalog,null,2)+'\n');
  const used=new Set(['index.json',...entries.map(entry=>entry.url)]);
  for(const compiled of compiledLessons)cachedMedia(compiled,used);
  fs.writeFileSync(path.join(output,'asset-manifest.json'),JSON.stringify({schema:'snow-speaks.step-assets/1',files:manifestFiles(output,used)},null,2)+'\n');
  const report={passed:true,voice:403008,speed:0,recordings:results.size,reused:[...results.values()].filter(value=>value.reused).length,
    generated:[...results.values()].filter(value=>!value.reused).length,allMediaExternal:true,allVisemesFromMeasuredAlignment:true,
    contextAnchoringForNewIsolatedWords:true,contextAnchoringForNewIsolatedPhrases:true};
  fs.writeFileSync(path.join(output,'production-report.json'),JSON.stringify(report,null,2)+'\n');
  return report;
}

export async function productionMain(args,{resolveFocus,transcode,trimDigitalSilence,record,verifyCandidate,settings}={}){
  const plan=preflightProduction(args,settings);
  const {lessons,formal,lessonsRoot,catalogFile,reuseFrom}=plan;
  if(plan.check)return {passed:true,mode:'preflight',formal,lessons:lessons.map(({data,lint})=>
    ({id:data.id,output:formal?path.join(lessonsRoot,data.id):plan.output??null,lint}))};
  const approved=approvedRecordings(reuseFrom);
  const dependencies={...plan,approved,resolveFocus,transcode,trimDigitalSilence,record};
  if(!formal)return compileCandidate(lessons,dependencies);

  const baselineDirectory=settings?.acceptedTrial??acceptedTrial;
  const approvedBaseline=approvedRecordings(baselineDirectory);
  if(path.resolve(reuseFrom??baselineDirectory)!==path.resolve(baselineDirectory)||!reuseFrom)approved.push(...approvedBaseline);
  const baseline={directory:baselineDirectory,feedback:approvedBaseline[0].lesson.feedback};
  assert(baseline.feedback,'Frozen V11 common feedback is missing');
  const verify=verifyCandidate??(await import('./verify-step-lesson-media.mjs')).verifyStepLessonMedia;
  assert(fs.lstatSync(lessonsRoot).isDirectory(),'Media lessons root must be a real directory');
  const results=[];
  for(const lesson of lessons){
    const courseId=lesson.data.id,destination=path.join(lessonsRoot,courseId);
    const lock=path.join(lessonsRoot,'.'+courseId+'.build-lock');
    fs.mkdirSync(lock);
    let output;
    try{
      const draft=readFormalDraft(destination,lesson.bytes,lesson.lint);
      assert(draft,'Place the reviewed course draft in its canonical source directory: '+destination);
      output=fs.mkdtempSync(path.join(lessonsRoot,'.'+courseId+'-candidate-'));
      const report=await compileCandidate([lesson],{...dependencies,output,baseline});
      fs.writeFileSync(path.join(output,'source','review.md'),draft.get('review.md'),{flag:'wx'});
      fs.writeFileSync(path.join(output,'source','lint-report.json'),draft.get('lint-report.json'));
      writeArchiveManifest(output,courseId);
      const verification=await verify(output,{catalogFile,expectedCourseId:courseId,allowUnsealed:true});
      assert(verification.passed===true,'Formal candidate did not pass verification: '+courseId);
      save(path.join(output,'verification-report.json'),verification);
      writeArchiveManifest(output,courseId);
      const finalVerification=await verify(output,{catalogFile,expectedCourseId:courseId});
      assert(finalVerification.passed===true,'Final archive did not pass verification: '+courseId);
      assert.deepEqual(readFormalDraft(destination,lesson.bytes,lesson.lint),draft,'Course draft changed during the build');
      const backup=fs.mkdtempSync(path.join(lessonsRoot,'.'+courseId+'-draft-backup-'));
      const snapshot=path.join(backup,'draft');
      fs.renameSync(destination,snapshot);
      try{fs.renameSync(output,destination);}
      catch(error){fs.renameSync(snapshot,destination);throw error;}
      results.push({id:courseId,output:destination,...report});
    }catch(error){
      throw new Error(error.message+(output?' (unpublished candidate: '+output+')':''),{cause:error});
    }finally{
      fs.rmdirSync(lock);
    }
  }
  return {passed:true,mode:'formal-archive',lessons:results};
}
