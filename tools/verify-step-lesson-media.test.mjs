import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {openFormalArchive, verifyArchiveFiles, verifyFormalLessonSource} from './step-formal-media-verification.mjs';
import {verifyStepLessonMedia} from './verify-step-lesson-media.mjs';
import {lintLessonScript} from './lint-lesson-script.mjs';

function tempDirectory(testContext) {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'step-archive-test-'));
  testContext.after(() => fs.rmSync(directory, {recursive: true, force: true}));
  return directory;
}

function makeArchive(root, courseId, contents) {
  const files = [];
  for (const [relativePath, data] of Object.entries(contents)) {
    const file = path.join(root, relativePath);
    const bytes = Buffer.from(JSON.stringify(data));
    fs.mkdirSync(path.dirname(file), {recursive: true});
    fs.writeFileSync(file, bytes);
    files.push({path: relativePath, bytes: bytes.length, sha256: crypto.createHash('sha256').update(bytes).digest('hex')});
  }
  const manifest = {schema: 'snow-speaks.step-archive/1', courseId, files};
  fs.writeFileSync(path.join(root, 'archive-manifest.json'), JSON.stringify(manifest));
  return manifest;
}

test('formal archive integrity requires an exact list of files with verified hashes', t => {
  const root = tempDirectory(t);
  makeArchive(root, 'U78-R09', {'source/lesson-script.json': {id: 'U78-R09'}});
  assert.equal(verifyArchiveFiles(root, 'U78-R09').files.size, 1);
  assert.throws(() => verifyArchiveFiles(root, 'u78-r09'), /Unexpected formal course ID/);

  fs.writeFileSync(path.join(root, 'unexpected.json'), '{}');
  assert.throws(() => verifyArchiveFiles(root, 'U78-R09'), /unlisted files/);
  fs.unlinkSync(path.join(root, 'unexpected.json'));
  fs.writeFileSync(path.join(root, 'source/lesson-script.json'), '{"id":"U78-R08"}');
  assert.throws(() => verifyArchiveFiles(root, 'U78-R09'), /integrity mismatch/);
});

test('a course archive rejects traversal and a link to evidence outside the archive', t => {
  const root = tempDirectory(t);
  const manifest = makeArchive(root, 'U78-R09', {'source/lesson-script.json': {id: 'U78-R09'}});
  const manifestPath = path.join(root, 'archive-manifest.json');
  manifest.files[0].path = '../lesson-script.json';
  fs.writeFileSync(manifestPath, JSON.stringify(manifest));
  assert.throws(() => verifyArchiveFiles(root, 'U78-R09'), /missing or invalid/);

  const outside = tempDirectory(t);
  const link = path.join(root, 'external');
  fs.symlinkSync(outside, link, 'junction');
  t.after(() => {
    if (fs.existsSync(link)) fs.unlinkSync(link);
  });
  assert.throws(() => verifyArchiveFiles(root, 'U78-R09'), /links or special files/);
});

test('a formal archive selects an arbitrary exact course ID from the provided catalog', t => {
  const root = tempDirectory(t);
  const catalogEntry = {id: 'U78-R09', title: '问店附近有没有车站', goal: '开口问附近有没有车站。', status: 'pending'};
  const source = {
    schema: 'snow-speaks.lesson-script/1', id: catalogEntry.id, title: catalogEntry.title, objective: catalogEntry.goal,
    steps: [
      {id: 's1', stage: 'word', speech: {lang: 'en', text: 'Station.'}, board: {en: 'Station.'}, highlight: {phrase: 'Station'}},
      {id: 's2', stage: 'chunk', speech: {lang: 'zh', text: '一个车站。'}, board: {en: 'A station.'}, highlight: {phrase: 'station'}},
      {id: 's3', stage: 'sentence', speech: {lang: 'en', text: 'Is there a station nearby?'}, board: {en: 'Is there a station nearby?'}, highlight: {phrase: 'station'}},
      {id: 's4', stage: 'sentence', speech: {lang: 'zh', text: '问附近有没有。'}, board: {en: 'Is there a station nearby?'}, highlight: {phrase: 'station'}},
      {id: 's5', stage: 'dialogue', board: {en: 'You: "… station …"', zh: '问附近有没有车站。'},
        practice: {mode: 'open', taskIntent: '问附近有没有车站。', requiredMeaning: ['问车站'], modelAnswers: ['Is there a station nearby?'],
          promptClipId: 'ask', replyKeys: ['ask'], feedbackKey: 'ask'}},
    ],
    replyClips: {ask: {id: 'ask', speech: {lang: 'zh', text: '问附近有没有车站。'}, board: {en: 'Your turn'}}},
  };
  const archive = path.join(root, 'candidate');
  makeArchive(archive, catalogEntry.id, {
    'source/lesson-script.json': source,
    'source/review.md': '# Approved review\n',
    'source/catalog-entry.json': catalogEntry,
    'source/lint-report.json': lintLessonScript(source),
  });
  const catalogFile = path.join(root, 'catalog.json');
  const writeCatalog = courses => fs.writeFileSync(catalogFile, JSON.stringify({schema: 'snow-speaks.formal-library-catalog/1', courses}));
  writeCatalog([{id: 'U01-01'}, catalogEntry]);
  assert.deepEqual(openFormalArchive(archive, {catalogFile}).source, source);
  writeCatalog([{...catalogEntry, status: 'published', revision: 'step-engine-v11'}]);
  assert.deepEqual(openFormalArchive(archive, {catalogFile}).catalogEntry, catalogEntry);
  writeCatalog([{...catalogEntry, title: '已变更标题'}]);
  assert.throws(() => openFormalArchive(archive, {catalogFile}), /catalog entry has drifted/);
  writeCatalog([{...catalogEntry, id: catalogEntry.id.toLowerCase()}]);
  assert.throws(() => openFormalArchive(archive, {catalogFile}), /catalog course/);
});

test('compiled formal media keeps the approved board, practice and cached prompt', () => {
  const catalogEntry = {id: 'U78-R09', title: '问路', goal: '开口问路。'};
  const prompt = {id: 'invite', speech: {lang: 'zh', text: '现在问路。'}, board: {en: 'Your turn'}};
  const source = {
    schema: 'snow-speaks.lesson-script/1', id: catalogEntry.id, title: catalogEntry.title, objective: catalogEntry.goal,
    steps: [
      {id: 'chunk', stage: 'chunk', speech: {lang: 'en', text: 'This way.'}},
      {id: 'open', stage: 'dialogue', board: {en: 'You: "… way …"', zh: '现在问路。'},
        practice: {mode: 'open', promptClipId: 'invite', feedbackKey: 'directions'}},
    ],
    replyClips: {invite: prompt},
    replays: {reference: {id: 'reference', speech: {lang: 'en', text: 'Which way?'}}},
  };
  const lesson = {...structuredClone(source), schema: 'snow-speaks.step-lesson/1'};
  lesson.steps[0].speech.isolated = true;
  lesson.replyClips.invite.audio = {url: 'media/frozen-sample.mp3'};
  lesson.feedback = {openHints: {directions: structuredClone(lesson.replyClips.invite)}};
  verifyFormalLessonSource(lesson, source, catalogEntry);
  lesson.replays.reference.speech.text = 'Any way?';
  assert.throws(() => verifyFormalLessonSource(lesson, source, catalogEntry), /changed authored clip reference/);
  lesson.replays.reference.speech.text = 'Which way?';
  lesson.feedback.openHints.directions.speech.text = '先照着我说。';
  assert.throws(() => verifyFormalLessonSource(lesson, source, catalogEntry), /cached Chinese invitation/);
  lesson.steps[1].board.en = 'You: "Which way?"';
  assert.throws(() => verifyFormalLessonSource(lesson, source, catalogEntry), /changed authored clip open/);
});

test('formal verifier refuses to treat a formal course as a legacy trial package', t => {
  const root = tempDirectory(t);
  fs.writeFileSync(path.join(root, 'asset-manifest.json'), JSON.stringify({schema: 'snow-speaks.step-assets/1', files: []}));
  fs.writeFileSync(path.join(root, 'index.json'), JSON.stringify({schema: 'snow-speaks.step-catalog/1', lessons: [{id: 'U78-R09'}]}));
  assert.throws(() => verifyStepLessonMedia(root), /Formal courses require a per-course archive manifest/);
});
