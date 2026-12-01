import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import {stepLessonContract} from './step-lesson-contract.mjs';

const appRoot = fileURLToPath(new URL('../', import.meta.url));
const output = path.resolve(process.argv[2] || path.join(appRoot, 'work/step-trial-media-20261201'));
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
    const originalProof = path.join(output, 'cache', key + '.proof.json');
    if (fs.existsSync(originalProof)) {
      const proof = read(originalProof);
      assert.equal(proof.config.voice, 403008);
      assert.equal(proof.config.text, step.speech.text);
      assert.equal(proof.config.language, step.speech.lang);
      assert(proof.proof.correlation >= .98);
      assert(Math.abs(proof.proof.originalSamples - proof.proof.decodedSamples) <= 32);
      assert.equal(proof.audio.duration, step.audio.duration);
    } else {
      const proof = wordProofs.evidence.find(item => item.audioSha256 === step.audio.sha256);
      assert(proof && proof.correlation >= .98 && proof.mouthCues >= 2,
        'A correction clip must retain its verified source/correlation proof');
      assert.equal(tokens(proof.word), tokens(step.speech.text));
      assert(proof.measuredWordPhones.length > 0 && /^[a-f0-9]{64}$/.test(proof.sourceWavSha256));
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
fs.writeFileSync(path.join(output,'verification-report.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify(report,null,2));
