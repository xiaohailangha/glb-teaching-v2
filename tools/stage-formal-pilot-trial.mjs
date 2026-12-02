import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {formalPilotIds, formalPilotReleaseRoot, formalPilotRevision, readTrialAsset, readTrialMedia} from './step-trial-public-assets.mjs';
import {verifyStepLessonMedia} from './verify-step-lesson-media.mjs';

const app = fileURLToPath(new URL('../', import.meta.url));
const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const encode = data => Buffer.from(JSON.stringify(data, null, 2) + '\n');

export function stageFormalPilotTrial(archiveRoot, output) {
  const evidence = [];
  const assets = new Map();
  const lessons = [];
  for (const courseId of formalPilotIds) {
    const directory = path.join(archiveRoot, courseId);
    const verified = verifyStepLessonMedia(directory, {expectedCourseId: courseId});
    assert(verified.passed && verified.archive?.courseId === courseId &&
      verified.archive.allHashesMatch && verified.prosody.passed, 'The sealed pilot archive did not pass: ' + courseId);
    const {manifest, index} = readTrialMedia(directory);
    assert.deepEqual(index.lessons.map(entry => entry.id), [courseId], 'Archive must contain one course');
    lessons.push(index.lessons[0]);
    for (const entry of manifest.files) {
      if (entry.path === 'index.json') continue;
      const bytes = readTrialAsset(directory, entry);
      if (assets.has(entry.path)) {
        assert.deepEqual(bytes, assets.get(entry.path).bytes, 'Different bytes share one publication path');
      } else {
        assets.set(entry.path, {entry, bytes});
      }
    }
    const production = JSON.parse(fs.readFileSync(path.join(directory, 'production-report.json')));
    evidence.push({courseId, uniqueMedia: verified.uniqueMedia, clipsChecked: verified.clipsChecked,
      prosodyChecks: verified.prosody.checks, freshlyDecodedRecordings: verified.archive.freshlyDecodedRecordings,
      recordings: {generated: production.generated, reused: production.reused},
      scenes: verified.scenes ?? [],
      archiveManifestSha256: sha(fs.readFileSync(path.join(directory, 'archive-manifest.json')))});
  }
  const indexBytes = encode({schema: 'snow-speaks.step-catalog/1', revision: formalPilotRevision, lessons});
  const files = [{path: 'index.json', bytes: indexBytes.length, sha256: sha(indexBytes)},
    ...[...assets.values()].map(value => value.entry).sort((a, b) => a.path.localeCompare(b.path))];
  const manifestBytes = encode({schema: 'snow-speaks.step-assets/1', files});
  fs.mkdirSync(output);
  for (const folder of ['lessons', 'media']) fs.mkdirSync(path.join(output, folder));
  fs.writeFileSync(path.join(output, 'index.json'), indexBytes, {flag: 'wx'});
  for (const {entry, bytes} of assets.values()) fs.writeFileSync(path.join(output, entry.path), bytes, {flag: 'wx'});
  fs.writeFileSync(path.join(output, 'asset-manifest.json'), manifestBytes, {flag: 'wx'});
  return {passed: true, revision: formalPilotRevision, courses: evidence, files: files.length,
    uniqueMp3: files.filter(file => file.path.startsWith('media/')).length, mediaManifestSha256: sha(manifestBytes)};
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  assert(process.argv.length === 3, 'Usage: node tools/stage-formal-pilot-trial.mjs <approved external trial-release media directory>');
  const output = path.resolve(process.argv[2]);
  assert.equal(output, path.resolve(formalPilotReleaseRoot, 'media'), 'Keep formal pilot media in the external trial release root');
  const parent = fs.realpathSync(path.dirname(output));
  assert.equal(parent, formalPilotReleaseRoot, 'The external trial release root cannot be redirected');
  const report = stageFormalPilotTrial(path.resolve(app, '../media/lessons'), path.join(parent, path.basename(output)));
  console.log(JSON.stringify(report, null, 2));
}
