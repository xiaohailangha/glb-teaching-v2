import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {
  compactCategorySchema, compactFeedbackCore, compactFeedbackSchema,
  formalPilotRevision, formalPilotReleaseRoot, readTrialAsset, readTrialMedia,
} from './step-trial-public-assets.mjs';

const previous = path.resolve(formalPilotReleaseRoot, '../step-trial-20261201-v37/media');
const destination = path.join(formalPilotReleaseRoot, 'media');
assert(!fs.existsSync(destination), 'Expected a fresh external media destination');

const source = readTrialMedia(previous);
assert.equal(source.index.revision, 'step-trial-20261201-v37');
const {feedback} = source;
const eager = {}, lazyPools = {}, files = [];
const encoded = value => Buffer.from(JSON.stringify(value) + '\n');
const sha = bytes => createHash('sha256').update(bytes).digest('hex');

function write(relative, bytes) {
  const target = path.join(destination, relative);
  fs.mkdirSync(path.dirname(target), {recursive:true});
  fs.writeFileSync(target, bytes, {flag:'wx'});
  const entry = {path:relative, bytes:bytes.length, sha256:sha(bytes)};
  files.push(entry);
  return entry;
}

for (const [category, clips] of Object.entries(feedback.pools)) {
  // Keep cue timestamps and IDs lossless. Only their JSON representation changes.
  const packed = clips.map(clip => ({
    ...clip, visemes:clip.visemes.flatMap(cue => [cue.time, cue.id]),
  }));
  if (compactFeedbackCore.includes(category)) {
    eager[category] = packed;
  } else {
    lazyPools[category] = write('pools/' + category + '.json', encoded({
      schema:compactCategorySchema, category, clips:packed,
    }));
  }
}

const core = write('feedback-pools.json', encoded({
  schema:compactFeedbackSchema, pools:eager, effects:feedback.effects, lazyPools,
}));
write('index.json', encoded({...source.index, revision:formalPilotRevision, feedbackPools:core}));

const frozen = source.manifest.files.filter(({path:n}) => !['index.json', core.path].includes(n));
for (const entry of frozen) {
  assert.deepEqual(write(entry.path, readTrialAsset(previous, entry)), entry);
}
const manifestBytes = encoded({...source.manifest, files});
fs.writeFileSync(path.join(destination, 'asset-manifest.json'), manifestBytes, {flag:'wx'});
const assembled = readTrialMedia(destination);
assert.deepEqual(assembled.feedback.pools, feedback.pools);
assert.deepEqual(assembled.feedback.effects, feedback.effects);
const previousBytes = source.index.feedbackPools.bytes;
const report = {
  passed:true,
  revision:formalPilotRevision,
  baseline:source.index.revision,
  previousBytes,
  coreBytes:core.bytes,
  core,
  coreCategories:compactFeedbackCore,
  shrink:1 - core.bytes / previousBytes,
  shards:Object.values(lazyPools),
  unchangedMp3:frozen.filter(({path:n}) => n.endsWith('.mp3')).length,
  unchangedLessons:frozen.filter(({path:n}) => n.startsWith('lessons/')).length,
  publicFiles:files.length,
  mediaManifestSha256:sha(manifestBytes),
  poolCounts:Object.fromEntries(Object.entries(feedback.pools).map(([k,v]) => [k,v.length])),
};
assert(report.shrink > .7);
fs.writeFileSync(path.join(formalPilotReleaseRoot, 'media-assembly.json'),
  JSON.stringify(report, null, 2) + '\n', {flag:'wx'});
console.log(JSON.stringify(report));
