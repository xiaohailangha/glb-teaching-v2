import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

export const formalPilotIds = Object.freeze(['U01-01', 'U02-01', 'U02-02']);
export const formalPilotRevision = 'step-trial-20261201-v40';
const stagePolishRevision = 'step-trial-20261201-v39';
const compactRevision = 'step-trial-20261201-v38';
const magicRevision = 'step-trial-20261201-v37';
const companionshipRevision = 'step-trial-20261201-v36';
const memoryRevision = 'step-trial-20261201-v35';
const unifiedStudioRevision = 'step-trial-20261201-v34';
const gravityRevision = 'step-trial-20261201-v33';
const aliveRevision = 'step-trial-20261201-v32';
const zonedRevision = 'step-trial-20261201-v31';
const socialRevision = 'step-trial-20261201-v30';
const spatialRevision = 'step-trial-20261201-v29';
const snowReplyRevision = 'step-trial-20261201-v28';
const weatherRevision = 'step-trial-20261201-v27';
export const formalPilotReleaseRoot = fileURLToPath(new URL('../../media/trial-releases/' + formalPilotRevision, import.meta.url));
export const trialEffectNames = Object.freeze(['pass', 'celebrate', 'softRetry', 'complete', 'micReady']);
const openingRevisions = new Set(['step-trial-20261201-v23', 'step-trial-20261201-v24', 'step-trial-20261201-v25', 'step-trial-20261201-v26', weatherRevision, snowReplyRevision, spatialRevision, socialRevision, zonedRevision, aliveRevision, gravityRevision, unifiedStudioRevision, memoryRevision, companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision]);
const effectsRevisions = new Set(['step-trial-20261201-v25', 'step-trial-20261201-v26', weatherRevision, snowReplyRevision, spatialRevision, socialRevision, zonedRevision, aliveRevision, gravityRevision, unifiedStudioRevision, memoryRevision, companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision]);
const nudgeRevisions = new Set(['step-trial-20261201-v26', weatherRevision, snowReplyRevision, spatialRevision, socialRevision, zonedRevision, aliveRevision, gravityRevision, unifiedStudioRevision, memoryRevision, companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision]);
const lessonPath = /^lessons\/([A-Za-z][a-zA-Z0-9-]{0,99})\.json$/;
const mp3Path = /^media\/[a-f0-9]{64}\.mp3$/;
const digest = /^[a-f0-9]{64}$/;
const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const feedbackPath = 'feedback-pools.json';
const poolPath = /^pools\/[a-z][a-zA-Z0-9]*\.json$/;
export const compactFeedbackCore = Object.freeze([
  'opening', 'correct', 'wordCorrection', 'unclear', 'uncertain', 'openFirstRetry',
]);
export const compactFeedbackSchema = 'snow-speaks.step-feedback-pools/2';
export const compactCategorySchema = 'snow-speaks.step-feedback-category/1';
const poolLimits = {
  correct:[50,60,3,6], wordCorrection:[50,60,5,10], unclear:[50,60,6,12],
  uncertain:[20,30,6,12], openFirstRetry:[50,60,7,12], openReference:[50,60,7,12],
  openDemo:[50,60,6,12], deferred:[50,60,6,12], closing:[30,50,3,12],
};

export function checkTrialAsset(file) {
  assert(file?.path === 'index.json' || file?.path === feedbackPath || lessonPath.test(file?.path) || poolPath.test(file?.path) || mp3Path.test(file?.path),
    'Unexpected isolated trial asset: ' + file?.path);
  assert(Number.isSafeInteger(file.bytes) && file.bytes > 0 && digest.test(file.sha256),
    'Invalid isolated trial hash or size: ' + file.path);
}

export function readTrialAsset(directory, entry) {
  const file = path.join(directory, entry.path);
  assert(fs.lstatSync(file).isFile(), 'Trial asset must be a regular file: ' + entry.path);
  assert(fs.realpathSync(file).startsWith(fs.realpathSync(directory) + path.sep),
    'Trial asset must remain in its root: ' + entry.path);
  const bytes = fs.readFileSync(file);
  assert(bytes.length === entry.bytes && sha(bytes) === entry.sha256, 'Trial asset differs: ' + entry.path);
  return bytes;
}

export function readTrialMedia(directory) {
  const manifestBytes = fs.readFileSync(path.join(directory, 'asset-manifest.json'));
  const manifest = JSON.parse(manifestBytes);
  assert.equal(manifest.schema, 'snow-speaks.step-assets/1');
  const byPath = new Map();
  for (const entry of manifest.files) {
    checkTrialAsset(entry);
    assert(!byPath.has(entry.path), 'Duplicate isolated trial asset: ' + entry.path);
    byPath.set(entry.path, entry);
  }
  const indexEntry = byPath.get('index.json');
  assert(indexEntry, 'Trial index missing from public manifest');
  const index = JSON.parse(readTrialAsset(directory, indexEntry));
  assert.equal(index.schema, 'snow-speaks.step-catalog/1');
  const expectedLessons = new Set();
  for (const entry of index.lessons) {
    const match = lessonPath.exec(entry.url);
    assert(match?.[1] === entry.id && !expectedLessons.has(entry.url), 'Invalid trial catalog lesson: ' + entry.id);
    expectedLessons.add(entry.url);
    const manifestEntry = byPath.get(entry.url);
    assert(manifestEntry && manifestEntry.sha256 === entry.sha256 && manifestEntry.bytes === entry.bytes,
      'Trial catalog lesson differs from public manifest: ' + entry.id);
  }
  assert.deepEqual([...byPath.keys()].filter(file => lessonPath.test(file)).sort(), [...expectedLessons].sort(),
    'Public manifest contains different lessons from the isolated catalog');
  const pools = index.openRetryFeedback;
  let feedback;
  if (index.feedbackPools || openingRevisions.has(index.revision) || byPath.has(feedbackPath)) {
    const listed = byPath.get(feedbackPath), descriptor = index.feedbackPools;
    assert(listed && descriptor?.path === feedbackPath && descriptor.sha256 === listed.sha256 &&
      descriptor.bytes === listed.bytes && pools === undefined, 'Invalid shared feedback manifest binding');
    feedback = JSON.parse(readTrialAsset(directory, listed));
    assert.equal(feedback.schema, [compactRevision, stagePolishRevision, formalPilotRevision].includes(index.revision)
      ? compactFeedbackSchema : 'snow-speaks.step-feedback-pools/1');
    if (feedback.schema === compactFeedbackSchema) {
      assert(listed.bytes < 700_000, 'The startup feedback index exceeds its budget');
      assert.deepEqual(Object.keys(feedback.pools).sort(), [...compactFeedbackCore].sort());
      const lazy = feedback.lazyPools;
      const expectedShards = new Set();
      for (const [category, descriptor] of Object.entries(lazy)) {
        const shardPath = 'pools/' + category + '.json';
        const entry = byPath.get(shardPath);
        assert(poolPath.test(shardPath) && !compactFeedbackCore.includes(category) &&
          descriptor.path === shardPath && entry?.bytes === descriptor.bytes &&
          entry.sha256 === descriptor.sha256 && entry.bytes <= 100_000,
          'Invalid optional feedback shard: ' + category);
        expectedShards.add(shardPath);
        const shard = JSON.parse(readTrialAsset(directory, entry));
        assert(shard.schema === compactCategorySchema && shard.category === category &&
          Array.isArray(shard.clips), 'Mislabeled feedback shard: ' + category);
        feedback.pools[category] = shard.clips;
      }
      assert.deepEqual([...byPath.keys()].filter(file => poolPath.test(file)).sort(),
        [...expectedShards].sort(), 'Unlisted feedback shard');
      for (const clips of Object.values(feedback.pools)) {
        for (const clip of clips) {
          const cues = clip.visemes;
          assert(Array.isArray(cues) && cues.length >= 4 && cues.length % 2 === 0,
            'Invalid compact visemes: ' + clip.id);
          clip.visemes = [];
          for (let i = 0; i < cues.length; i += 2) {
            assert(Number.isSafeInteger(cues[i + 1]) && cues[i + 1] >= 0,
              'Invalid compact viseme ID: ' + clip.id);
            clip.visemes.push({time:cues[i], id:cues[i + 1]});
          }
        }
      }
    } else {
      assert(![...byPath.keys()].some(file => poolPath.test(file)), 'Unexpected feedback shard');
    }
    const limits = openingRevisions.has(index.revision)
      ? {...poolLimits,opening:[10,15,4,14]}
      : poolLimits;
    if (nudgeRevisions.has(index.revision)) limits.idleNudge = [50,50,5,10];
    if ([snowReplyRevision, spatialRevision, socialRevision, zonedRevision, aliveRevision, gravityRevision, unifiedStudioRevision, memoryRevision, companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision].includes(index.revision)) limits.snowEasterEgg = [10,10,12,24];
    if ([socialRevision, zonedRevision, aliveRevision, gravityRevision, unifiedStudioRevision, memoryRevision, companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision].includes(index.revision)) {
      limits.leoPoke = [50,50,4,18];
      limits.comfortEasterEgg = [50,50,6,22];
    }
    const hasMemory = [memoryRevision, companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision].includes(index.revision);
    const hasCompanionship = [companionshipRevision, magicRevision, compactRevision, stagePolishRevision, formalPilotRevision].includes(index.revision);
    const hasMagic = [magicRevision, compactRevision, stagePolishRevision, formalPilotRevision].includes(index.revision);
    const magicCategories = ['wishEasterEgg','cheersEasterEgg','streakFivePraise','morningGreeting',
      'lateNightGreeting','closingPerfect','closingPersevere','closingWarmNight'];
    if (hasMemory) {
      limits.reunionGreeting = [50,50,5,24];
      limits.comebackVictory = [50,50,5,24];
    }
    if (hasCompanionship) {
      for (const category of ['softVoiceEncourage','confidentPraise','snowAmbientChat']) limits[category] = [50,50,5,24];
    }
    if (hasMagic) {
      for (const category of magicCategories) limits[category] = [50,50,5,28];
    }
    assert.deepEqual(Object.keys(feedback.pools).sort(), Object.keys(limits).sort(), 'Invalid public feedback categories');
    const hashes = new Set(), texts = new Set(), ids = new Set();
    for (const [category,[minimum,maximum,shortest,longest]] of Object.entries(limits)) {
      const clips = feedback.pools[category];
      assert(Array.isArray(clips) && clips.length >= minimum && clips.length <= maximum, 'Invalid feedback count: '+category);
      for (const clip of clips) {
        const audio = clip.audio, text = clip.speech?.text;
        const han = text?.match(/\p{Script=Han}/gu)?.length;
        const entry = byPath.get(audio?.url);
        assert(clip.id?.startsWith('feedback-'+category+'-') && !ids.has(clip.id) &&
          clip.speech.lang === 'zh' && /^[\p{Script=Han}，。！？]+$/u.test(text) &&
          han >= shortest && han <= longest && !texts.has(text) &&
          Number.isFinite(audio?.duration) && audio.duration > 0 &&
          (category !== 'openReference' || audio.duration >= 1.2 && audio.duration <= 2) &&
          (category !== 'idleNudge' || audio.duration >= 1.2 && audio.duration <= 1.8) &&
          (category !== 'leoPoke' || audio.duration >= 1.3 && audio.duration <= 2.6) &&
          (category !== 'comfortEasterEgg' || audio.duration >= 1.8 && audio.duration <= 3.2) &&
          (category !== 'reunionGreeting' || audio.duration >= 1.8 && audio.duration <= 3) &&
          (category !== 'comebackVictory' || audio.duration >= 1.6 && audio.duration <= 2.8) &&
          (!magicCategories.includes(category) || audio.duration >= 1.5 && audio.duration <= 3) &&
          (!['softVoiceEncourage','confidentPraise','snowAmbientChat'].includes(category) ||
            audio.duration >= 1.5 && audio.duration <= 2.8) &&
          audio.url === 'media/'+audio.sha256+'.mp3' && entry?.sha256 === audio.sha256 &&
          entry.bytes === audio.bytes && !hashes.has(audio.sha256), 'Invalid feedback recording: '+clip.id);
        assert.deepEqual(clip.captionTimeline, [[0,text]]);
        assert(Array.isArray(clip.visemes) && clip.visemes.length > 1 &&
          clip.visemes.every((cue,index) => Number.isFinite(cue.time) &&
            cue.time >= (clip.visemes[index - 1]?.time ?? 0) && cue.time <= audio.duration) &&
          clip.visemes.at(-1).id === 0 && clip.visemes.at(-1).time === audio.duration,
        'Invalid feedback alignment: '+clip.id);
        ids.add(clip.id);
        hashes.add(audio.sha256);
        texts.add(text);
      }
    }
    for (const name of expectedLessons) {
      const lesson = JSON.parse(readTrialAsset(directory, byPath.get(name)));
      assert(!Object.hasOwn(lesson,'feedback') && !lesson.steps.some(step => step.practice?.feedbackKey),
        'Lesson repeats shared trial guidance: '+name);
    }
    if (feedback.effects !== undefined || effectsRevisions.has(index.revision)) {
      checkTrialEffects(feedback.effects, byPath, hashes, {highFive: hasMemory});
      for (const audio of Object.values(feedback.effects)) {
        readTrialAsset(directory, byPath.get(audio.url));
      }
    }
  }
  if (pools !== undefined) {
    const hashes = new Set();
    assert.deepEqual(Object.keys(pools).sort(), ['openDemo', 'openReference']);
    for (const [category, count] of [['openReference', 8], ['openDemo', 3]]) {
      assert(Array.isArray(pools[category]) && pools[category].length === count,
        'Unexpected open retry guidance count: ' + category);
      for (const clip of pools[category]) {
        const audio = clip.audio;
        const entry = byPath.get(audio?.url);
        assert(clip.speech?.lang === 'zh' && clip.speech.text.trim() &&
          Array.isArray(clip.visemes) && clip.visemes.length > 1 &&
          clip.captionTimeline?.[0]?.[1] === clip.speech.text &&
          audio?.duration > 0 && audio.url === 'media/' + audio.sha256 + '.mp3' &&
          entry?.sha256 === audio.sha256 && entry.bytes === audio.bytes &&
          !hashes.has(audio.sha256),
        'Invalid cached open retry guidance: ' + clip.id);
        hashes.add(audio.sha256);
      }
    }
  }
  return {manifest, manifestBytes, index, feedback};
}

export function checkTrialEffects(effects, byPath, voiceHashes = new Set(), {highFive = false} = {}) {
  const names = highFive ? [...trialEffectNames, 'highFive'] : trialEffectNames;
  assert(effects && !Array.isArray(effects) &&
    Object.keys(effects).sort().join(',') === [...names].sort().join(','),
  highFive ? 'Trial effects must include all six recordings' : 'Trial effects must list all five recordings');
  const hashes = new Set(voiceHashes);
  for (const name of names) {
    const audio = effects[name], entry = byPath.get(audio?.url);
    assert(audio && digest.test(audio.sha256) && audio.url === 'media/' + audio.sha256 + '.mp3' &&
      entry?.sha256 === audio.sha256 && entry.bytes === audio.bytes &&
      Number.isSafeInteger(audio.bytes) && audio.bytes > 0 && audio.bytes <= 32768 &&
      Number.isFinite(audio.duration) && audio.duration > 0 && audio.duration <= (name === 'highFive' ? .55 : 1.5) &&
      !hashes.has(audio.sha256), 'Invalid trial effect recording: ' + name);
    hashes.add(audio.sha256);
  }
}

export function checkTrialReleaseScope(revision, index) {
  const ids = index.lessons.map(entry => entry.id);
  if (revision === formalPilotRevision || ids.some(id => !/^[a-z-]+$/.test(id))) {
    assert(openingRevisions.has(revision) || ['step-trial-20261201-v21', 'step-trial-20261201-v22'].includes(revision), 'Formal pilot is scoped to its isolated release');
    assert.deepEqual(ids, formalPilotIds, 'Only the authorized pilot lessons may enter this release');
  }
}
