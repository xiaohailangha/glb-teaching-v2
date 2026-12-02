import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {execFileSync} from 'node:child_process';
import {stepLessonContract} from './step-lesson-contract.mjs';
import {validatedTtsText,prosodyQa,normalizedEnglishTokens,verifyAnchorPcmBounds} from './step-prosody.mjs';
import {readStepAudioEvidence} from './step-audio-evidence.mjs';

const appRoot = fileURLToPath(new URL('../', import.meta.url));
const {readWave}=await import(pathToFileURL(path.resolve(appRoot,'../server/services/tencent-speech.mjs')));
const output = path.resolve(process.argv[2] || path.join(appRoot, '../media/step-v11'));
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const tokens = text => (text.toLowerCase().replaceAll('’', "'").match(/[a-z]+(?:'[a-z]+)?/g) || []).join(' ');
const manifest = read(path.join(output, 'asset-manifest.json'));
const listed = new Map();
for (const entry of manifest.files) {
  assert(!listed.has(entry.path), 'Duplicate public file');
  assert(/^(index\.json|lessons\/[a-z-]+\.json|media\/[a-f0-9]{64}\.mp3)$/.test(entry.path), 'Unexpected public file');
  const bytes = fs.readFileSync(path.join(output, entry.path));
  assert.equal(bytes.length, entry.bytes);
  assert.equal(hash(bytes), entry.sha256);
  listed.set(entry.path, entry);
}
const catalog = read(path.join(output, 'index.json'));
const wordProofs = read(path.join(output, 'word-correction-report.json'));
assert(wordProofs.passed && wordProofs.oldAcceptedAudioUntouched);
const feedbackProof = JSON.parse(execFileSync(process.execPath,
  [path.join(appRoot, 'tools/verify-step-trial-feedback.mjs'), output], {cwd: appRoot, encoding: 'utf8'}));
assert(feedbackProof.passed);
assert.equal(catalog.lessons.length, 3);
const sources = ['sample-lesson.json', 'sample-order-water.json', 'sample-ask-repeat.json'];
const stats = [];
const usedMedia = new Set();
let focusEvents = 0, mouthEvents = 0, captionEvents = 0, clipsChecked = 0;
const prosodyChecks=[];
const monotonic = (values, duration) => {
  let previous = -1;
  for (const time of values) {
    assert(Number.isFinite(time) && time >= 0 && time <= duration + 1e-7 && time >= previous, 'Invalid local audio time');
    previous = time;
  }
};
for (let i = 0; i < catalog.lessons.length; i++) {
  const entry = catalog.lessons[i];
  assert.equal(listed.get(entry.url)?.sha256, entry.sha256);
  const lesson = read(path.join(output, entry.url));
  const contract = stepLessonContract(lesson);
  assert(contract.passed, 'Released lesson contract failed: ' + JSON.stringify(contract.errors));
  const sourceBytes = fs.readFileSync(path.join(appRoot, 'docs/stage1-20261201', sources[i]));
  const source = JSON.parse(sourceBytes);
  assert.equal(lesson.sourceSha256, hash(sourceBytes), 'Compiled lesson does not match current authored source');
  assert.equal(lesson.voice, 403008);
  assert.deepEqual(lesson.steps.map(step => step.id), source.steps.map(step => step.id));
  for(let n=1;n<lesson.steps.length;n++){
    const previous=lesson.steps[n-1],current=lesson.steps[n];
    if(previous.speech?.lang==='en'&&current.speech?.lang==='en')assert.notEqual(previous.audio?.sha256,current.audio?.sha256,'Adjacent English steps repeat identical MP3: '+lesson.id+' '+previous.id+' '+current.id);
  }
  let duration = 0;
  for (const step of [...lesson.steps, ...Object.values(lesson.replyClips), ...Object.values(lesson.replays)]) {
    if (step.practice?.mode === 'open') {
      for (const reply of step.practice.replyKeys) assert(lesson.replyClips[reply], 'Unregistered open-practice reply');
    }
    if (!step.speech) { assert(!step.audio); continue; }
    assert(step.board.en && !/base64|inlineAudio/.test(JSON.stringify(step)));
    const asset = listed.get(step.audio.url);
    assert(asset && step.audio.sha256 === asset.sha256 && step.audio.bytes === asset.bytes, 'Broken external audio link');
    assert(step.audio.duration > .2 && step.audio.duration < 15);
    const key = path.basename(step.audio.url, '.mp3');
    const evidence=readStepAudioEvidence(output,step),proof=evidence.proof;
    assert.equal(proof.config.voice,403008);assert.equal(proof.config.speed,0,'Global English speed changes are forbidden');
    assert.equal(proof.config.language,step.speech.lang);
    assert.equal(proof.audio.sha256,step.audio.sha256,'Audio proof belongs to different MP3 bytes');
    assert.equal(proof.audio.bytes,step.audio.bytes,'Audio proof byte count differs');
    const ttsText=validatedTtsText(step.speech);
    assert.deepEqual(normalizedEnglishTokens(proof.ttsText??proof.config.text),normalizedEnglishTokens(ttsText),'TTS proof changed word sequence');
    if(proof.schema==='snow-speaks.step-audio-proof/2')assert.equal(proof.ttsText,ttsText,'TTS proof does not match whitelisted production text');
    else assert.equal(proof.config.text,step.speech.text,'Legacy accepted audio must retain original text');
    assert(proof.proof.correlation>=.98);
    assert(Math.abs(proof.proof.originalSamples-proof.proof.decodedSamples)<=32);
    assert.equal(proof.audio.duration,step.audio.duration);
    if(step.speech.lang==='en'){
      assert(!proof.contextualContentSlice,'Context-cut content words are forbidden: '+step.speech.text);
      if(proof.schema==='snow-speaks.step-audio-proof/2'&&normalizedEnglishTokens(step.speech.text).length===1&&normalizedEnglishTokens(step.speech.text)[0]!=='a')assert(proof.anchor||proof.preservedAcceptedAudio,'New isolated content word needs teaching-context provenance');
      const qa=prosodyQa(step.speech.text,evidence.alignment,{syllables:step.speech.syllables,weakArticle:proof.weakArticle===true});
      assert(qa.passed,'Prosody QA Gate rejected '+lesson.id+' '+(step.id??'replay')+' '+step.speech.text+': '+JSON.stringify(qa.errors));
      if(proof.anchor){
        assert(proof.anchor.losslessPcmSlice===true,'Anchored word must use unchanged source PCM');
        assert(proof.anchor.leadingMarginMs>=40-.01&&proof.anchor.leadingMarginMs<=60+.01&&proof.anchor.trailingMarginMs>=40-.01&&proof.anchor.trailingMarginMs<=60+.01,'Anchored word must retain natural 40–60ms margins');
        assert(normalizedEnglishTokens(proof.anchor.text).length>1||/\p{Script=Han}/u.test(proof.anchor.text),'Naked isolated-word TTS is forbidden');
        for(const name of ['sourceWavPath','localPcmPath'])assert(typeof proof.anchor[name]==='string'&&path.resolve(output,proof.anchor[name]).startsWith(output+path.sep),'Anchored PCM proof must remain inside candidate directory');
        const sourceWav=fs.readFileSync(path.resolve(output,proof.anchor.sourceWavPath));
        assert.equal(hash(sourceWav),proof.anchor.sourceWavSha256,'Anchored source WAV hash differs');
        const sourcePcm=readWave(sourceWav).pcm,localPcm=readWave(fs.readFileSync(path.resolve(output,proof.anchor.localPcmPath))).pcm;
        const {fromSample,toSample}=proof.anchor;
        assert(Number.isSafeInteger(fromSample)&&Number.isSafeInteger(toSample)&&fromSample>=0&&toSample>fromSample&&toSample<=sourcePcm.length/2,'Anchored PCM slice bounds are invalid');
        assert.deepEqual(localPcm,sourcePcm.subarray(fromSample*2,toSample*2),'Anchored word is not the untouched original PCM slice');
        verifyAnchorPcmBounds(sourcePcm,proof.anchor);
      }
      prosodyChecks.push({lessonId:lesson.id,stepId:step.id??null,text:step.speech.text,audioSha256:step.audio.sha256,...qa});
    }
    monotonic(step.visemes.map(cue => cue.time), step.audio.duration);
    assert(step.visemes.length >= 2 && step.visemes.at(-1).id === 0);
    assert(step.visemes.every(cue => Number.isInteger(cue.id) && cue.id >= 0 && cue.id <= 21));
    monotonic(step.captionTimeline.map(cue => cue[0]), step.audio.duration);
    assert.equal(step.captionTimeline.length, 1);
    assert.equal(step.captionTimeline[0][1], step.speech.text);
    assert(!/[\r\n]/.test(step.captionTimeline[0][1]), 'Caption must remain one line');
    monotonic(step.focusTimeline.map(cue => cue[0]), step.audio.duration);
    for (const cue of step.focusTimeline) {
      if (cue[1]) assert(tokens(step.board.en).includes(tokens(cue[1])), 'Highlight is absent from board');
    }
    if (step.highlight) assert(step.focusTimeline.length >= 2 && step.focusTimeline.at(-1)[1] === '');
    usedMedia.add(step.audio.url);
    clipsChecked++;
    mouthEvents += step.visemes.length;
    captionEvents += step.captionTimeline.length;
    focusEvents += step.focusTimeline.length;
  }
  // Cached feedback is validated by its own source/word/alignment verifier,
  // not misclassified as a newly authored lesson sentence.
  function feedbackMedia(value) {
    if (Array.isArray(value)) value.forEach(feedbackMedia);
    else if (value && typeof value === 'object') {
      if (value.audio?.url) usedMedia.add(value.audio.url);
      Object.values(value).forEach(feedbackMedia);
    }
  }
  feedbackMedia(lesson.feedback);
  for (const step of lesson.steps) duration += step.audio?.duration || 0;
  stats.push({id:lesson.id,steps:lesson.steps.length,speech:lesson.steps.filter(step=>step.speech).length,
    repeat:lesson.steps.filter(step=>step.practice?.mode==='repeat').length,
    open:lesson.steps.filter(step=>step.practice?.mode==='open').length,
    vocabulary:lesson.vocabulary.map(word=>word.word),ordinaryAudioSeconds:Math.round(duration*1000)/1000});
}
const publishedMedia = [...listed.keys()].filter(name=>name.startsWith('media/'));
assert.deepEqual([...usedMedia].sort(), publishedMedia.sort(), 'Manifest contains unused audio');
const report = {passed:true,lessons:stats,uniqueMedia:usedMedia.size,publicFiles:listed.size,
  publicBytes:[...listed.values()].reduce((sum, entry)=>sum+entry.bytes,0),clipsChecked,
  captionEvents,mouthEvents,focusEvents,allHashesMatch:true,allSourceHashesCurrent:true,
  allTimesWithinLocalClip:true,allAudioDecodedAndCompared:true};
report.prosody={passed:true,checks:prosodyChecks.length,policy:'SOE-phone-spans-and-word-gaps/1',measurements:prosodyChecks};
if(process.argv.includes('--write-report'))fs.writeFileSync(path.join(output,'verification-report.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify(report,null,2));
