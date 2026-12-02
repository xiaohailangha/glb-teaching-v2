import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

export const formalPilotIds = Object.freeze(['U01-01', 'U02-01', 'U02-02']);
export const formalPilotRevision = 'step-trial-20261201-v12';
export const formalPilotReleaseRoot = fileURLToPath(new URL('../../media/trial-releases/' + formalPilotRevision, import.meta.url));
const lessonPath = /^lessons\/([A-Za-z][a-zA-Z0-9-]{0,99})\.json$/;
const mp3Path = /^media\/[a-f0-9]{64}\.mp3$/;
const digest = /^[a-f0-9]{64}$/;
const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');

export function checkTrialAsset(file) {
  assert(file?.path === 'index.json' || lessonPath.test(file?.path) || mp3Path.test(file?.path),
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
  return {manifest, manifestBytes, index};
}

export function checkTrialReleaseScope(revision, index) {
  const ids = index.lessons.map(entry => entry.id);
  if (revision === formalPilotRevision || ids.some(id => !/^[a-z-]+$/.test(id))) {
    assert.equal(revision, formalPilotRevision, 'Formal pilot is scoped to its isolated release');
    assert.deepEqual(ids, formalPilotIds, 'Only the three authorized pilot lessons may enter this release');
  }
}
