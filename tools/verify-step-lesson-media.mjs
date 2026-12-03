import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {execFileSync} from 'node:child_process';
import {stepLessonContract} from './step-lesson-contract.mjs';
import {validatedTtsText,prosodyQa,normalizedEnglishTokens,verifyAnchorPcmBounds} from './step-prosody.mjs';
import {readStepAudioEvidence} from './step-audio-evidence.mjs';
import {formalMediaRoot, openFormalArchive, verifyFormalLessonSource, verifyFormalFeedback, verifyFormalRecording} from './step-formal-media-verification.mjs';

const appRoot = fileURLToPath(new URL('../', import.meta.url));
const {readWave}=await import(pathToFileURL(path.resolve(appRoot,'../server/services/tencent-speech.mjs')));
const trialOutput = path.resolve(appRoot, '../media/step-v11');
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const tokens = text => (text.toLowerCase().replaceAll('’', "'").match(/[a-z]+(?:'[a-z]+)?/g) || []).join(' ');
const trialSources = new Map([
  ['sample-borrow-a-pen', 'sample-lesson.json'],
  ['sample-order-water', 'sample-order-water.json'],
  ['sample-ask-repeat', 'sample-ask-repeat.json'],
]);

export function verifyStepLessonMedia(output = trialOutput, {expectedCourseId, catalogFile, allowUnsealed = false} = {}) {
  output = path.resolve(output);
  const archive = expectedCourseId !== undefined || fs.existsSync(path.join(output, 'archive-manifest.json'))
    ? openFormalArchive(output, {expectedCourseId, catalogFile}) : null;
  if (archive) {
    assert(allowUnsealed || archive.files.has('verification-report.json'), 'Formal archive lacks its sealed verification report');
    const production = JSON.parse(archive.readFile('production-report.json'));
    assert.equal(production.passed, true, 'Archived production report did not pass');
    assert.equal(production.voice, 403008);
    assert.equal(production.speed, 0);
    assert(Number.isSafeInteger(production.reused) && production.reused >= 0 &&
      Number.isSafeInteger(production.generated) && production.generated >= 0 &&
      production.recordings > 0 && production.recordings === production.reused + production.generated,
    'Archived production recording counts do not balance');
  }
  const manifest = read(path.join(output, 'asset-manifest.json'));
  assert.equal(manifest.schema, 'snow-speaks.step-assets/1');
  const listed = new Map();
  for (const entry of manifest.files) {
    assert(!listed.has(entry.path), 'Duplicate public file');
    assert(/^(index\.json|lessons\/[a-zA-Z0-9-]+\.json|media\/[a-f0-9]{64}\.mp3)$/.test(entry.path), 'Unexpected public file');
    if (archive) assert.deepEqual(entry, archive.files.get(entry.path), 'Public file differs from full archive integrity manifest');
    const bytes = fs.readFileSync(path.join(output, entry.path));
    assert.equal(bytes.length, entry.bytes);
    assert.equal(hash(bytes), entry.sha256);
    listed.set(entry.path, entry);
  }
  const catalog = read(path.join(output, 'index.json'));
  assert.equal(catalog.schema, 'snow-speaks.step-catalog/1');
  if (archive) assert.deepEqual(catalog.lessons.map(lesson => lesson.id), [archive.courseId], 'Archive must contain one catalogued course');
  else {
    assert.deepEqual(catalog.lessons.map(lesson => lesson.id), [...trialSources.keys()], 'Formal courses require a per-course archive manifest');
    const wordProofs = read(path.join(output, 'word-correction-report.json'));
    assert(wordProofs.passed && wordProofs.oldAcceptedAudioUntouched);
    const feedbackProof = JSON.parse(execFileSync(process.execPath,
      [path.join(appRoot, 'tools/verify-step-trial-feedback.mjs'), output], {cwd: appRoot, encoding: 'utf8'}));
    assert(feedbackProof.passed);
  }
  const stats = [];
  const usedMedia = new Set();
  const usedPublic = new Set(['index.json']);
  const checkedMp3 = new Map();
  let focusEvents = 0, mouthEvents = 0, captionEvents = 0, clipsChecked = 0;
  const prosodyChecks=[];
  const verifiedScenes=[];
  const monotonic = (values, duration) => {
    let previous = -1;
    for (const time of values) {
      assert(Number.isFinite(time) && time >= 0 && time <= duration + 1e-7 && time >= previous, 'Invalid local audio time');
      previous = time;
    }
  };
  function takeAsset(clip) {
    const asset = listed.get(clip.audio.url);
    assert(asset && asset.path.startsWith('media/') && clip.audio.sha256 === asset.sha256 && clip.audio.bytes === asset.bytes, 'Broken external audio link');
    assert(clip.audio.duration > .2 && clip.audio.duration < 15);
    usedMedia.add(clip.audio.url);
    usedPublic.add(clip.audio.url);
  }
  for (const entry of catalog.lessons) {
    assert.equal(entry.url, 'lessons/' + entry.id + '.json');
    assert.equal(listed.get(entry.url)?.sha256, entry.sha256);
    assert.equal(listed.get(entry.url)?.bytes, entry.bytes);
    usedPublic.add(entry.url);
    const lesson = read(path.join(output, entry.url));
    assert.equal(lesson.id, entry.id);
    assert.equal(lesson.title, entry.title);
    const contract = stepLessonContract(lesson);
    assert(contract.passed, 'Released lesson contract failed: ' + JSON.stringify(contract.errors));
    const sourceBytes = archive?.sourceBytes ?? fs.readFileSync(path.join(appRoot, 'docs/stage1-20261201', trialSources.get(entry.id)));
    const source = archive?.source ?? JSON.parse(sourceBytes);
    assert.equal(lesson.sourceSha256, hash(sourceBytes), 'Compiled lesson does not match current authored source');
    assert.equal(lesson.voice, 403008);
    assert.deepEqual(lesson.steps.map(step => step.id), source.steps.map(step => step.id));
    if (archive) {
      verifyFormalLessonSource(lesson, source, archive.catalogEntry);
      assert.equal(entry.steps, lesson.steps.length);
      assert.equal(entry.audioSteps, lesson.steps.filter(step => step.audio).length);
    }
    for(let n=1;n<lesson.steps.length;n++){
      const previous=lesson.steps[n-1],current=lesson.steps[n];
      if(previous.speech?.lang==='en'&&current.speech?.lang==='en')assert.notEqual(previous.audio?.sha256,current.audio?.sha256,'Adjacent English steps repeat identical MP3: '+lesson.id+' '+previous.id+' '+current.id);
    }
    let duration = 0;
    const formalHints = archive ? Object.values(lesson.feedback.openHints) : [];
    for (const step of new Set([...lesson.steps, ...Object.values(lesson.replyClips), ...Object.values(lesson.replays), ...formalHints])) {
      if (step.practice?.mode === 'open') {
        for (const reply of step.practice.replyKeys) assert(lesson.replyClips[reply], 'Unregistered open-practice reply');
      }
      if (!step.speech) { assert(!step.audio); continue; }
      assert(step.board.en && !/base64|inlineAudio/.test(JSON.stringify(step)));
      takeAsset(step);
      if (archive) archive.readFile('cache/' + path.basename(step.audio.url, '.mp3') + '.proof.json');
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
      if (archive) verifyFormalRecording(output, archive, step, evidence, checkedMp3);
      else assert(!proof.scene, 'Simulated scene audio requires its matching frozen pilot archive');
      if (proof.scene) verifiedScenes.push({stepId:step.id,style:proof.scene.style,
        audioSha256:step.audio.sha256,correlation:proof.proof.correlation,...proof.scene.rendering});
      if(step.speech.lang==='en'){
        assert(!proof.contextualContentSlice,'Context-cut content words are forbidden: '+step.speech.text);
        const speechWords = normalizedEnglishTokens(step.speech.text);
        if(proof.schema==='snow-speaks.step-audio-proof/2'&&speechWords.length===1&&speechWords[0]!=='a')assert(proof.anchor||proof.preservedAcceptedAudio||proof.scene,'New isolated content word needs teaching-context provenance');
        const qa=prosodyQa(step.speech.text,evidence.alignment,{syllables:step.speech.syllables,weakArticle:proof.weakArticle===true});
        assert(qa.passed,'Prosody QA Gate rejected '+lesson.id+' '+(step.id??'replay')+' '+step.speech.text+': '+JSON.stringify(qa.errors));
        if(proof.anchor){
          assert(proof.anchor.losslessPcmSlice===true,'Anchored clip must use unchanged source PCM');
          assert(proof.anchor.leadingMarginMs>=40-.01&&proof.anchor.leadingMarginMs<=60+.01&&proof.anchor.trailingMarginMs>=40-.01&&proof.anchor.trailingMarginMs<=60+.01,'Anchored clip must retain natural 40–60ms margins');
          assert(normalizedEnglishTokens(proof.anchor.text).length>speechWords.length||/\p{Script=Han}/u.test(proof.anchor.text),'Isolated English TTS needs a spoken carrier');
          for(const name of ['sourceWavPath','localPcmPath'])assert(typeof proof.anchor[name]==='string'&&path.resolve(output,proof.anchor[name]).startsWith(output+path.sep),'Anchored PCM proof must remain inside candidate directory');
          const sourceWav=archive ? archive.readFile(proof.anchor.sourceWavPath.replaceAll('\\','/')) : fs.readFileSync(path.resolve(output,proof.anchor.sourceWavPath));
          assert.equal(hash(sourceWav),proof.anchor.sourceWavSha256,'Anchored source WAV hash differs');
          const sourcePcm=readWave(sourceWav).pcm,localPcm=readWave(fs.readFileSync(path.resolve(output,proof.anchor.localPcmPath))).pcm;
          const {fromSample,toSample}=proof.anchor;
          assert(Number.isSafeInteger(fromSample)&&Number.isSafeInteger(toSample)&&fromSample>=0&&toSample>fromSample&&toSample<=sourcePcm.length/2,'Anchored PCM slice bounds are invalid');
          assert.deepEqual(localPcm,sourcePcm.subarray(fromSample*2,toSample*2),'Anchored clip is not the untouched original PCM slice');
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
        if (value.audio?.url) takeAsset(value);
        Object.values(value).forEach(feedbackMedia);
      }
    }
    if (archive) verifyFormalFeedback(lesson, archive, takeAsset);
    else feedbackMedia(lesson.feedback);
    for (const step of lesson.steps) duration += step.audio?.duration || 0;
    stats.push({id:lesson.id,steps:lesson.steps.length,speech:lesson.steps.filter(step=>step.speech).length,
      repeat:lesson.steps.filter(step=>step.practice?.mode==='repeat').length,
      open:lesson.steps.filter(step=>step.practice?.mode==='open').length,
      vocabulary:lesson.vocabulary.map(word=>word.word),ordinaryAudioSeconds:Math.round(duration*1000)/1000});
  }
  assert.deepEqual([...usedPublic].sort(), [...listed.keys()].sort(), 'Manifest differs from the files required at runtime');
  const report = {passed:true,lessons:stats,uniqueMedia:usedMedia.size,publicFiles:listed.size,
    publicBytes:[...listed.values()].reduce((sum, entry)=>sum+entry.bytes,0),clipsChecked,
    captionEvents,mouthEvents,focusEvents,allHashesMatch:true,allSourceHashesCurrent:true,
    allTimesWithinLocalClip:true,allAudioDecodedAndCompared:true};
  report.prosody={passed:true,checks:prosodyChecks.length,policy:'SOE-phone-spans-and-word-gaps/1',measurements:prosodyChecks};
  if(verifiedScenes.length)report.scenes=verifiedScenes;
  if (archive) {
    report.archive = {courseId: archive.courseId, allHashesMatch: true, freshlyDecodedRecordings: checkedMp3.size};
    if (archive.files.has('verification-report.json')) {
      assert.deepEqual(JSON.parse(archive.readFile('verification-report.json')), report, 'Archived media report differs from current verification');
    }
  }
  return report;
}

function main(args) {
  let output, expectedCourseId, catalogFile, writeReport = false;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === '--write-report') writeReport = true;
    else if (arg === '--course-id' || arg === '--catalog') {
      const value = args[++i];
      assert(value && !value.startsWith('--'), arg + ' requires a value');
      if (arg === '--course-id') {
        assert(/^[a-z0-9][a-z0-9-]*$/i.test(value), 'Invalid formal course ID');
        expectedCourseId = value;
      } else catalogFile = path.resolve(value);
    } else {
      assert(!arg.startsWith('--') && !output, 'Unexpected argument: ' + arg);
      output = path.resolve(arg);
    }
  }
  output ??= expectedCourseId ? path.join(formalMediaRoot, expectedCourseId) : trialOutput;
  const report = verifyStepLessonMedia(output, {expectedCourseId, catalogFile});
  if (writeReport) {
    assert(!report.archive, 'Formal verification reports must be written and sealed by the course builder');
    fs.writeFileSync(path.join(output, 'verification-report.json'), JSON.stringify(report, null, 2) + '\n');
  }
  console.log(JSON.stringify(report, null, 2));
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try { main(process.argv.slice(2)); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
