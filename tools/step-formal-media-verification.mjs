import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {execFileSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {resolveFocus} from './build-step-lesson-media.mjs';
import {lintLessonScript} from './lint-lesson-script.mjs';
import {shiftMeasuredAlignment} from './step-audio-evidence.mjs';
import {alignedEnglishWords, findTeachingCarrierValley, normalizedEnglishTokens, prosodyQa, validatedTtsText, verifyAnchorPcmBounds} from './step-prosody.mjs';
import {archivedPilotSceneProfile, verifyArchivedPilotScene} from './step-pilot-scenes.mjs';
import {verifyDecodedWaveform} from './verify-step-say-correction.mjs';

const appRoot = fileURLToPath(new URL('../', import.meta.url));
const projectRoot = path.resolve(appRoot, '..');
const baselineRoot = path.join(projectRoot, 'media', 'step-v11');
const {alignmentCues, readWave, versions} = await import(pathToFileURL(path.join(projectRoot, 'server/services/tencent-speech.mjs')));
export const formalCatalogFile = path.join(projectRoot, 'server/data/guided/published-courses.json');
export const formalMediaRoot = path.join(projectRoot, 'media', 'lessons');
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const json = bytes => JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/, ''));
const words = text => normalizedEnglishTokens(text).join(' ');
const digest = /^[a-f0-9]{64}$/;
const pathSegment = /^[a-z0-9_][a-z0-9_.-]*$/i;
const ffmpeg = process.env.SNOW_FFMPEG || 'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';

export function verifyArchiveFiles(root, expectedCourseId) {
  assert(fs.lstatSync(root).isDirectory(), 'Archive root must be a real directory');
  const manifestFile = path.join(root, 'archive-manifest.json');
  assert(fs.lstatSync(manifestFile).isFile(), 'Archive manifest must be a regular file');
  const manifestBytes = fs.readFileSync(manifestFile);
  const manifest = json(manifestBytes);
  assert.equal(manifest.schema, 'snow-speaks.step-archive/1');
  assert(expectedCourseId === undefined || manifest.courseId === expectedCourseId, 'Unexpected formal course ID');
  assert(typeof manifest.courseId === 'string' && pathSegment.test(manifest.courseId), 'Invalid archive course ID');
  const actual = new Map();
  function scan(folder, prefix = '') {
    for (const entry of fs.readdirSync(folder, {withFileTypes: true})) {
      assert(pathSegment.test(entry.name), 'Invalid archive path segment: ' + entry.name);
      const relative = prefix + entry.name;
      const file = path.join(folder, entry.name);
      if (entry.isDirectory()) scan(file, relative + '/');
      else {
        assert(entry.isFile(), 'Archive cannot include links or special files: ' + relative);
        if (relative !== 'archive-manifest.json') actual.set(relative, file);
      }
    }
  }
  scan(root);
  const files = new Map();
  for (const entry of manifest.files) {
    assert(!files.has(entry.path), 'Duplicate archive file: ' + entry.path);
    assert(actual.has(entry.path), 'Archive file is missing or invalid: ' + entry.path);
    const bytes = fs.readFileSync(actual.get(entry.path));
    assert(bytes.length === entry.bytes && hash(bytes) === entry.sha256, 'Archive integrity mismatch: ' + entry.path);
    files.set(entry.path, entry);
  }
  assert.equal(files.size, actual.size, 'Archive contains unlisted files');
  return {courseId: manifest.courseId, files, manifestSha256: hash(manifestBytes)};
}

function checkLint(input, report) {
  const {source, ...archived} = report;
  const current = lintLessonScript(input);
  assert(current.passed, 'Formal lesson lint failed: ' + JSON.stringify(current.issues));
  assert.deepEqual(archived, current, 'Archived lint report differs from current lesson lint');
}

export function verifyFormalLessonSource(lesson, source, catalogEntry) {
  assert.equal(source.schema, 'snow-speaks.lesson-script/1');
  assert.equal(lesson.schema, 'snow-speaks.step-lesson/1');
  assert.equal(source.id, catalogEntry.id);
  assert.equal(source.title, catalogEntry.title);
  assert.equal(source.objective, catalogEntry.goal);
  for (const field of ['id', 'title', 'objective']) assert.equal(lesson[field], source[field]);

  function compareClip(clip, authored) {
    const {audio, visemes, captionTimeline, focusTimeline, ...compiled} = clip ?? {};
    if(compiled.speech?.ttsText!==authored.speech?.ttsText){
      validatedTtsText(compiled.speech);
      const {ttsText,...speech}=compiled.speech;
      compiled.speech=authored.speech?.ttsText===undefined?speech:{...speech,ttsText:authored.speech.ttsText};
    }
    // Compilation may explicitly mark an authored chunk for isolated production.
    if (authored.stage === 'chunk' && authored.speech?.lang === 'en' &&
        !Object.hasOwn(authored.speech, 'isolated') && compiled.speech?.isolated === true) {
      const {isolated, ...speech} = compiled.speech;
      compiled.speech = speech;
    }
    assert.deepEqual(compiled, authored, 'Compilation changed authored clip ' + authored.id);
  }
  assert.equal(lesson.steps.length, source.steps.length, 'Compilation changed the number of authored steps');
  lesson.steps.forEach((clip, index) => compareClip(clip, source.steps[index]));
  assert.deepEqual(Object.keys(lesson.replyClips ?? {}).sort(), Object.keys(source.replyClips ?? {}).sort());
  for (const [key, clip] of Object.entries(source.replyClips ?? {})) compareClip(lesson.replyClips[key], clip);
  for (const [key, replay] of Object.entries(source.replays ?? {})) compareClip(lesson.replays[key], replay);

  const hints = new Set();
  for (const step of source.steps.filter(step => step.practice?.mode === 'open')) {
    const task = step.practice;
    hints.add(task.feedbackKey);
    const clip = lesson.feedback?.openHints?.[task.feedbackKey];
    const authored = source.feedback?.openHints?.[task.feedbackKey];
    if (authored) compareClip(clip, authored);
    else assert.deepEqual(clip, lesson.replyClips[task.promptClipId],
      'Fallback open feedback must be the cached Chinese invitation');
  }
  assert.deepEqual(Object.keys(lesson.feedback?.openHints ?? {}).sort(), [...hints].sort(), 'Unexpected cached open feedback');
}

export function openFormalArchive(root, {expectedCourseId, catalogFile = formalCatalogFile} = {}) {
  const {courseId, files, manifestSha256} = verifyArchiveFiles(root, expectedCourseId);
  const courseCatalog = json(fs.readFileSync(catalogFile));
  assert.equal(courseCatalog.schema, 'snow-speaks.formal-library-catalog/1');
  const catalogMatches = courseCatalog.courses.filter(course => course.id === courseId);
  assert.equal(catalogMatches.length, 1, 'Archive ID must select one formal catalog course: ' + courseId);

  function readFile(relative) {
    assert(files.has(relative), 'Required archived file missing: ' + relative);
    return fs.readFileSync(path.join(root, relative));
  }
  const sourceBytes = readFile('source/lesson-script.json');
  const source = json(sourceBytes);
  assert(readFile('source/review.md').toString('utf8').trim(),'Missing reviewed course Markdown');
  const catalogEntry = json(readFile('source/catalog-entry.json'));
  // Status and runtime pointers change when a frozen course is released.
  for (const field of ['id', 'title', 'goal', 'number', 'category', 'unit', 'unitTitle']) {
    assert.equal(catalogEntry[field], catalogMatches[0][field], 'Archived course catalog entry has drifted: ' + field);
  }
  checkLint(source, json(readFile('source/lint-report.json')));
  return {courseId, files, manifestSha256, source, readFile, catalogEntry, sourceBytes};
}

export function verifyFormalFeedback(lesson, archive, takeAsset) {
  const baselineIndex = json(fs.readFileSync(path.join(baselineRoot, 'index.json')));
  const baselineEntry = baselineIndex.lessons[0];
  const baselineBytes = fs.readFileSync(path.join(baselineRoot, baselineEntry.url));
  assert.equal(hash(baselineBytes), baselineEntry.sha256, 'Frozen feedback lesson hash differs');
  const {early, openHints, ...pools} = json(baselineBytes).feedback;
  const {openHints: ignoredFormalHints, ...formalPools} = lesson.feedback;
  assert.deepEqual(formalPools, pools, 'Formal generic feedback must match the approved V11 clips');

  const report = archive.readFile('source/approved-feedback-report.json');
  assert.deepEqual(report, fs.readFileSync(path.join(baselineRoot, 'feedback-production-report.json')), 'Frozen feedback evidence changed');
  const proof = json(report);
  assert.equal(proof.passed, true);
  for (const clip of Object.values(formalPools).flat()) {
    assert(proof.proofs.some(row => row.audioSha256 === clip.audio.sha256 && row.text === clip.speech.text &&
      row.duration === clip.audio.duration && row.visemes === clip.visemes.length && row.correlation >= .98),
    'Approved cached feedback lacks matching proof: ' + clip.id);
    takeAsset(clip);
  }

  for (const step of lesson.steps) {
    if (step.practice?.mode !== 'repeat') continue;
    const target = words(step.practice.target);
    for (const word of new Set([...target.split(' '), target])) {
      assert(Object.values(lesson.replays).some(clip => clip.speech?.lang === 'en' && words(clip.speech.text) === word),
        'No isolated correction or complete replay for ' + word);
    }
  }
  checkLint(lesson, json(archive.readFile('source/compiled-lint-report.json')));
}

function compareDecodedSamples(local, mp3File) {
  const decoded = execFileSync(ffmpeg, ['-nostdin', '-v', 'error', '-i', mp3File,
    '-f', 's16le', '-ac', '1', '-ar', '16000', 'pipe:1'], {maxBuffer: 8 * 1024 * 1024});
  assert(decoded.length % 2 === 0, 'Incomplete PCM16 sample in decoded MP3');
  return {originalSamples: local.length / 2, decodedSamples: decoded.length / 2, correlation: verifyDecodedWaveform(local, decoded)};
}

export function verifyFormalRecording(output, archive, clip, evidence, checkedMp3, {drySceneSource = false} = {}) {
  const {proof, alignment} = evidence;
  const sceneStyle = drySceneSource ? null : archivedPilotSceneProfile(archive, clip);
  assert.equal(Boolean(proof.scene), Boolean(sceneStyle), 'Simulated scene audio is allowed only in its matching frozen pilot archive');
  assert.equal(proof.schema, 'snow-speaks.step-audio-proof/2');
  assert(digest.test(proof.key), 'Formal recording requires a cache key');
  assert.equal(proof.config.model, versions.tts);
  assert.equal(proof.config.provider, 'tencent');
  assert.equal(proof.config.rate, 16000);
  assert.equal(proof.config.pcm, 's16le-mono');
  assert.equal(proof.config.voice, 403008);
  assert.equal(proof.config.speed, 0);
  assert.equal(proof.config.language, clip.speech.lang);
  assert.equal(proof.displayText, clip.speech.text);
  assert.equal(proof.config.text, validatedTtsText(clip.speech));

  const measured = alignmentCues(alignment, clip.audio.duration, clip.speech.lang);
  assert(measured.usable, 'No usable measured local alignment: ' + clip.speech.text);
  assert.deepEqual(clip.visemes, measured.cues, 'Mouth cues differ from measured local alignment');
  assert.deepEqual(clip.focusTimeline, resolveFocus({alignment, duration: clip.audio.duration, phones: measured.phones},
    clip.speech, clip.board, clip.highlight), 'Word focus differs from the measured local alignment or authored position');
  const localWav = archive.readFile('cache/' + proof.key + '.clip.wav');
  const {pcm, duration} = readWave(localWav);
  assert.equal(duration, clip.audio.duration, 'PCM duration differs from clip');
  const key = proof.key + ':' + clip.audio.sha256;
  if (!checkedMp3.has(key)) checkedMp3.set(key, compareDecodedSamples(pcm, path.join(output, clip.audio.url)));
  const actual = checkedMp3.get(key);
  assert.equal(actual.originalSamples, proof.proof.originalSamples, 'PCM sample count differs from proof');
  assert.equal(actual.decodedSamples, proof.proof.decodedSamples, 'MP3 sample count differs from proof');
  assert(Math.abs(actual.correlation - proof.proof.correlation) < 1e-6, 'Waveform comparison differs from proof');

  if (sceneStyle) {
    const dry = verifyArchivedPilotScene({style: sceneStyle, proof, archive, readWave, pcm});
    assert(/^media\/[a-f0-9]{64}\.mp3$/.test(dry.audio.url), 'Invalid private dry media path');
    const dryBytes = archive.readFile(dry.audio.url);
    assert.equal(dryBytes.length, dry.audio.bytes);
    assert.equal(hash(dryBytes), dry.audio.sha256);
    const publicFiles = json(archive.readFile('asset-manifest.json')).files;
    assert(!publicFiles.some(file => file.path === dry.audio.url), 'A scene’s dry performance must remain private');
    const dryCues = alignmentCues(dry.alignment, dry.audio.duration, clip.speech.lang);
    const dryClip = {...clip, audio: dry.audio, visemes: dryCues.cues,
      focusTimeline: resolveFocus({alignment: dry.alignment, duration: dry.audio.duration, phones: dryCues.phones},
        clip.speech, clip.board, clip.highlight)};
    verifyFormalRecording(output, archive, dryClip, {proof:dry, alignment:dry.alignment}, checkedMp3, {drySceneSource:true});
    return;
  }
  if (drySceneSource && clip.speech.lang === 'en') {
    const target = normalizedEnglishTokens(clip.speech.text);
    assert(!proof.contextualContentSlice);
    if (target.length === 1 && target[0] !== 'a') assert(proof.anchor || proof.preservedAcceptedAudio,
      'A scene’s isolated dry speech still needs carrier provenance');
    assert(prosodyQa(clip.speech.text, alignment, {syllables:clip.speech.syllables, weakArticle:proof.weakArticle===true}).passed,
      'Scene dry speech did not pass its prosody gate');
  }
  if (proof.preservedAcceptedAudio) {
    assert.equal(proof.sourceAudioSha256, clip.audio.sha256, 'Reused audio changed');
    const sourceProof = archive.readFile('source/reuse/' + proof.key + '.proof.json');
    assert.equal(hash(sourceProof), proof.sourceProofSha256, 'Reused source proof changed');
    assert(!json(sourceProof).scene, 'Reused audio must come from an unmodified speech recording');
  }
  if (proof.anchor) {
    const anchor = proof.anchor;
    assert.equal(anchor.method, 'teaching-carrier-silence-zero-crossing');
    assert.equal(anchor.rate, 16000);
    const target = normalizedEnglishTokens(clip.speech.text);
    const carrier = normalizedEnglishTokens(anchor.text);
    assert.deepEqual(carrier.slice(-target.length), target, 'Carrier does not end with the complete isolated target');
    assert(Array.isArray(anchor.sourceAlignment?.Words) && anchor.sourceAlignment.Words.length, 'Missing source carrier SOE alignment');
    const carrierPhones = anchor.sourceAlignment.Words
      .filter(row => Number(row.MatchTag) === 0 && /\p{Script=Han}/u.test(row.ReferenceWord || row.Word || ''))
      .flatMap(row => row.PhoneInfos ?? [])
      .filter(phone => Number(phone.MemEndTime) / 1000 <= anchor.firstTargetStart);
    if(anchor.carrierValley){
      const original=readWave(archive.readFile(anchor.sourceWavPath.replaceAll('\\','/'))).pcm;
      assert.deepEqual(findTeachingCarrierValley(original,anchor.sourceAlignment,clip.speech.text),anchor.carrierValley,'Acoustic carrier valley differs from source PCM');
      assert.equal(anchor.previousCarrierEnd,anchor.carrierValley.fromSample/16000);
      assert.equal(anchor.acousticTargetStart,anchor.carrierValley.toSample/16000);
      assert.equal(anchor.roughOffsetSeconds,(anchor.carrierValley.toSample-1040)/16000);
    }else{
      assert(carrierPhones.length, 'Source SOE did not measure the spoken carrier');
      assert(Math.abs(Math.max(...carrierPhones.map(phone => Number(phone.MemEndTime))) / 1000 - anchor.previousCarrierEnd) < 1e-8,
        'Declared carrier boundary differs from source SOE');
    }
    const sourceEnglish = alignedEnglishWords(anchor.sourceEnglishRoughAlignment);
    assert.deepEqual(sourceEnglish.map(row => row.word), target, 'Source SOE does not contain exactly the complete isolated target');
    const offset = anchor.roughOffsetSeconds;
    const first = sourceEnglish[0];
    const last = sourceEnglish.at(-1);
    assert(Number.isFinite(offset) && offset >= 0 && offset === anchor.measuredAlignmentOffsetSeconds,
      'Missing rough alignment sample offset');
    assert(Math.abs(Math.min(first.begin, ...first.phones.map(phone => phone.from)) + offset - anchor.firstTargetStart) < 1e-8 &&
      Math.abs(Math.max(last.end, ...last.phones.map(phone => phone.to)) + offset - anchor.lastTargetEnd) < 1e-8,
    'Declared target boundaries differ from source SOE');
    assert.deepEqual(archive.readFile(anchor.localPcmPath.replaceAll('\\', '/')), localWav, 'Anchor identifies a different local PCM file');
    if (drySceneSource) {
      const carrierWave = archive.readFile(anchor.sourceWavPath.replaceAll('\\', '/'));
      assert.equal(hash(carrierWave), anchor.sourceWavSha256, 'Scene dry carrier changed');
      const sourcePcm = readWave(carrierWave).pcm;
      assert.deepEqual(pcm, sourcePcm.subarray(anchor.fromSample * 2,anchor.toSample * 2),
        'Scene dry PCM is not the original carrier slice');
      verifyAnchorPcmBounds(sourcePcm, anchor);
    }
    if (!proof.preservedAcceptedAudio) {
      assert.deepEqual(json(archive.readFile('cache/' + proof.key + '.carrier.alignment.json')), anchor.sourceAlignment);
      assert.deepEqual(json(archive.readFile('cache/' + proof.key + '.rough.alignment.json')), anchor.sourceEnglishRoughAlignment);
      assert.deepEqual(json(archive.readFile('cache/' + proof.key + '.alignment.json')), alignment);
    }
  } else if (!proof.preservedAcceptedAudio) {
    const source = archive.readFile('cache/' + proof.key + '.source.wav');
    assert.equal(hash(source), proof.proof.wavSha256, 'Original PCM hash differs');
    const sourcePcm = readWave(source).pcm;
    const from = Math.round(proof.proof.removedLeadingSeconds * 16000);
    const to = sourcePcm.length / 2 - Math.round(proof.proof.removedTrailingSeconds * 16000);
    assert(Number.isSafeInteger(from) && Number.isSafeInteger(to) && from >= 0 && to <= sourcePcm.length / 2 && from < to,
      'Original PCM trim boundaries are missing');
    assert.deepEqual(pcm, sourcePcm.subarray(from * 2, to * 2), 'Local PCM changed the source samples');
    const sourceAlignment = json(archive.readFile('cache/' + proof.key + '.source.alignment.json'));
    assert(alignmentCues(sourceAlignment, sourcePcm.length / 32000, clip.speech.lang).usable, 'Missing source SOE alignment');
    assert.deepEqual(alignment, shiftMeasuredAlignment(sourceAlignment, from / 16000, clip.audio.duration),
      'Local SOE evidence does not match the original sample trim');
  }
  if (clip.speech.lang === 'en' && clip.speech.isolated === true && normalizedEnglishTokens(clip.speech.text).length > 1) {
    assert(proof.anchor, 'An isolated phrase requires complete carrier slice provenance');
  }
  if (clip.speech.lang === 'en' && words(clip.speech.text) === 'a') {
    assert(proof.preservedAcceptedAudio && proof.weakArticle === true, 'Weak article a requires approved contextual audio');
  }
}
