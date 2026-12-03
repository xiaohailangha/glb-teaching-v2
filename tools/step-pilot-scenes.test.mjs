import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {verifyFormalRecording} from './step-formal-media-verification.mjs';
import {archivedPilotSceneProfile} from './step-pilot-scenes.mjs';
import {produceStepRecording, recordingPlan} from './step-recording-production.mjs';

test('scene proof is accepted only for designated cues in the frozen archived manifest', () => {
  const archive = {
    courseId: 'U02-01',
    manifestSha256: 'bf40db6dff59134be9a3f09fc7574a7326e473525854b38773cad7831d8bced9',
  };
  const clip = {id: 's30', speech: {text: "Hi, my name's Kim."}};
  assert.equal(archivedPilotSceneProfile(archive, clip), 'clear-introduction');
  assert.equal(archivedPilotSceneProfile(archive, {...clip, id: 'unrelated'}), null);
  const changedArchive = {...archive, manifestSha256: '0'.repeat(64)};
  assert.equal(archivedPilotSceneProfile(changedArchive, clip), null);
  assert.throws(() => verifyFormalRecording(null, changedArchive, clip, {proof: {scene: {}}}, new Map()),
    /only in its matching frozen pilot archive/);
});

test('new production rejects simulated audio from reuse and resumed cache', async t => {
  const output = fs.mkdtempSync(path.join(os.tmpdir(), 'snow-dry-cache-'));
  const cache = path.join(output, 'cache');
  const media = path.join(output, 'media');
  fs.mkdirSync(cache);
  fs.mkdirSync(media);
  const speech = {lang: 'zh', text: '这是一段示范。'};
  const plan = recordingPlan(speech);
  const bytes = Buffer.from('Synthetic fixture for the provenance gate');
  const url = 'media/' + plan.key + '.mp3';
  const audioFile = path.join(output, url);
  const proofFile = path.join(cache, plan.key + '.proof.json');
  const clip = {speech, audio: {url, sha256: createHash('sha256').update(bytes).digest('hex'), bytes: bytes.length}};
  fs.writeFileSync(audioFile, bytes, {flag: 'wx'});
  fs.writeFileSync(proofFile, JSON.stringify({
    scene: {}, config: plan.config, alignment: {Words: []}, proof: {correlation: 1},
  }), {flag: 'wx'});
  t.after(() => {
    fs.unlinkSync(audioFile);
    fs.unlinkSync(proofFile);
    fs.rmdirSync(cache);
    fs.rmdirSync(media);
    fs.rmdirSync(output);
  });
  await assert.rejects(produceStepRecording(speech, {
    output: path.join(output, 'new'),
    approved: [{directory: output, clip}],
  }), /New or unqualified audio requires --produce/);
  await assert.rejects(produceStepRecording(speech, {output}), /cannot resume simulated scene audio/);
});
