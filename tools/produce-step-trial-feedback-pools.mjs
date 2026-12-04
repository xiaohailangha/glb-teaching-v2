import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {fileURLToPath} from 'node:url';
import {synthesize, assess, alignmentCues, readWave, pcmWave} from '../../server/services/tencent-speech.mjs';

const mediaRoot = fileURLToPath(new URL('../../media/', import.meta.url));
const root = await fs.realpath(path.resolve(process.argv[2] ?? ''));
assert(path.relative(await fs.realpath(mediaRoot), root).startsWith('trial-releases' + path.sep));
const cache = path.join(root, 'feedback-cache');
const output = path.join(root, 'feedback-audio');
await Promise.all([cache, output].map(directory => fs.mkdir(directory, {recursive: true})));
const ffmpeg = process.env.SNOW_FFMPEG || 'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';
const run = promisify(execFile);
const ff = async (args, input) => {
 const inputFile = input && path.join(cache, crypto.randomUUID() + '.wav');
 try {
  if (inputFile) await fs.writeFile(inputFile, input, {flag:'wx'});
  return (await run(ffmpeg, ['-nostdin', '-v', 'error', ...(inputFile ? ['-i', inputFile] : []), ...args],
   {encoding:'buffer',maxBuffer:2e6})).stdout;
 } finally {
  if (inputFile) await fs.unlink(inputFile);
 }
};
const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const read = async file => JSON.parse((await fs.readFile(file, 'utf8')).replace(/^\uFEFF/, ''));
const save = async (file, value) => {
 const temp = file + '.' + crypto.randomUUID() + '.tmp';
 await fs.writeFile(temp, JSON.stringify(value, null, 2) + '\n', {flag:'wx'});
 await fs.rename(temp, file);
};
const source = await read(path.join(root, 'feedback-lines.json'));
const jobs = Object.entries(source).flatMap(([category, lines]) => lines.map((text, index) => ({category, text, index})));
assert.equal(new Set(jobs.map(job => job.text.replace(/\p{P}/gu, ''))).size, jobs.length);
const openingOnly = process.argv.includes('--opening-only');
const idleOnly = process.argv.includes('--idle-only');
const snowOnly = process.argv.includes('--snow-only');
const easterEggs = process.argv.includes('--v30-easter-eggs');
const durationRanges = {leoPoke:[1.3,2.6], comfortEasterEgg:[1.8,3.2]};
if (openingOnly) {
 assert(jobs.length >= 10 && jobs.length <= 15 && jobs.every(job => job.category === 'opening'));
} else if (idleOnly) {
 assert(jobs.length === 50 && jobs.every(job => job.category === 'idleNudge' &&
  /^[\p{Script=Han}，。！？]+$/u.test(job.text) &&
  (job.text.match(/\p{Script=Han}/gu)?.length ?? 0) >= 5 &&
  (job.text.match(/\p{Script=Han}/gu)?.length ?? 0) <= 10));
} else if (easterEggs) {
 assert.equal(jobs.length, 100);
 for (const category of Object.keys(durationRanges)) {
  assert.equal(jobs.filter(job => job.category === category).length, 50);
 }
 assert(jobs.every(job => /^[\p{Script=Han}，。！？、]+$/u.test(job.text)));
} else if (snowOnly) {
 assert(jobs.length === 10 && jobs.every(job => job.category === 'snowEasterEgg' &&
  /^[\p{Script=Han}，。！？]+$/u.test(job.text)));
} else {
 assert.equal(jobs.length, 410);
}

async function loudness(file) {
 const {stderr} = await run(ffmpeg, ['-nostdin','-hide_banner','-i',file,
  '-af','ebur128=peak=true','-f','null','-'], {maxBuffer:2e6});
 const integrated = [...stderr.matchAll(/I:\s+(-?\d+(?:\.\d+)?) LUFS/g)].at(-1);
 const peak = [...stderr.matchAll(/Peak:\s+(-?\d+(?:\.\d+)?) dBFS/g)].at(-1);
 assert(integrated && peak, 'Missing integrated LUFS or true peak');
 return {integrated:Number(integrated[1]), peak:Number(peak[1])};
}

async function produce({category, text, index}) {
 const speed = category === 'openReference' ? .55 : 0;
 const stem = path.join(cache, sha(JSON.stringify([403008, speed, text])));
 const wavFile = stem + '.wav';
 const alignmentFile = stem + '.alignment.json';
 let wav, report;
 try { wav = await fs.readFile(wavFile); } catch (error) {
  if (error.code !== 'ENOENT') throw error;
  ({wav} = await synthesize(text, {voice:403008, speed}));
  await fs.writeFile(wavFile, wav, {flag:'wx'});
 }
 try { report = await read(alignmentFile); } catch (error) {
  if (error.code !== 'ENOENT') throw error;
  report = await assess(wav, {text, language:'zh', strictness:2});
  await save(alignmentFile, report);
 }
 const {pcm, duration: originalDuration} = readWave(wav);
 const aligned = alignmentCues(report, originalDuration, 'zh');
 assert(aligned.usable, 'Feedback alignment missing for ' + text);
 let first = 0, last = pcm.length / 2 - 1;
 while (first < last && pcm.readInt16LE(first * 2) === 0) first++;
 while (last > first && pcm.readInt16LE(last * 2) === 0) last--;
 const start = Math.max(0, first - 400), end = Math.min(pcm.length / 2, last + 1 + 1280);
 let reference = pcm.subarray(start * 2, end * 2);
 const unscaled = reference.length / 32000;
 if (category === 'openReference' && (unscaled < 1.22 || unscaled > 1.97)) {
  const target = unscaled < 1.22 ? 1.25 : 1.93;
  reference = await ff(['-af', 'atempo=' + (unscaled / target), '-f', 's16le', 'pipe:1'], pcmWave(reference));
 }
 if (category === 'idleNudge' && (unscaled < 1.22 || unscaled > 1.77)) {
  const target = unscaled < 1.22 ? 1.25 : 1.73;
  reference = await ff(['-af', 'atempo=' + (unscaled / target), '-f', 's16le', 'pipe:1'], pcmWave(reference));
 }
 const durationRange = durationRanges[category];
 if (durationRange) {
  const [min, max] = durationRange;
  const target = unscaled < min + .04 ? min + .09 : unscaled > max - .04 ? max - .08 : unscaled;
  if (target !== unscaled) {
   reference = await ff(['-af', 'atempo=' + (unscaled / target), '-f', 's16le', 'pipe:1'], pcmWave(reference));
  }
 }
 const scale = reference.length / 32000 / unscaled;
 let normalized;
 const file = stem + '.mp3';
 const encode = raw => ff(['-map_metadata','-1','-ac','1','-ar','16000','-codec:a','libmp3lame','-b:a','64k',
  '-write_xing','1','-id3v2_version','3','-y',file], pcmWave(raw));
 if (category === 'snowEasterEgg' || durationRange) {
  const trimmed = stem + '.trimmed.wav';
  const original = reference;
  await fs.writeFile(trimmed, pcmWave(original));
  const measurement = await loudness(trimmed);
  let gain = -17.8 - measurement.integrated;
  let limit = .82;
  for (let pass = 0; pass < 8; pass++) {
   reference = await ff(['-af','volume=' + gain + 'dB,alimiter=limit=' + limit + ':level=false:latency=true',
    '-f','s16le','pipe:1'],pcmWave(original));
   assert(Math.abs(reference.length - original.length) <= 32);
   await encode(reference);
   normalized = await loudness(file);
   if (Math.abs(normalized.integrated + 17.8) <= .15 && normalized.peak < -.8) break;
   gain += -17.8 - normalized.integrated;
   if (normalized.peak >= -.8) limit = Math.max(.65, limit - .04);
  }
  assert(Math.abs(normalized.integrated + 17.8) <= .25 && normalized.peak < -.8,
   text + ' measured ' + JSON.stringify(normalized));
 } else {
  await encode(reference);
 }
 const bytes = await fs.readFile(file), digest = sha(bytes);
 const decoded = await ff(['-i',file,'-f','s16le','-ac','1','-ar','16000','pipe:1']);
 // Gapless metadata can leave a few milliseconds of encoder padding.
 assert(Math.abs(decoded.length - reference.length) <= 576);
 const duration = decoded.length / 32000;
 if (durationRange) assert(duration >= durationRange[0] && duration <= durationRange[1], text + ' duration=' + duration);
 if (category === 'openReference') assert(duration >= 1.2 && duration <= 2, text + ' duration=' + duration);
 if (category === 'idleNudge') assert(duration >= 1.2 && duration <= 1.8, text + ' duration=' + duration);
 let xx = 0, yy = 0, xy = 0;
 for (let i = 0; i < Math.min(reference.length, decoded.length); i += 2) {
  const x = reference.readInt16LE(i), y = decoded.readInt16LE(i);
  xx += x * x; yy += y * y; xy += x * y;
 }
 const correlation = xy / Math.sqrt(xx * yy);
 assert(correlation > .98);
 const offset = start / 16000;
 const cues = aligned.cues.filter(cue => cue.time <= unscaled + offset)
  .map(cue => ({...cue, time:Math.min(duration, Math.max(0, (cue.time - offset) * scale))}));
 cues.push({time:duration,id:0});
 await fs.writeFile(path.join(output, digest + '.mp3'), bytes);
 const clip = {id:'feedback-' + category + '-' + (index + 1), speech:{lang:'zh',text}, board:{},
  audio:{url:'media/' + digest + '.mp3',sha256:digest,bytes:bytes.length,duration},
  visemes:cues,captionTimeline:[[0,text]],focusTimeline:[]};
 return {category, clip, proof:{text, category, voice:403008, speed, duration, originalDuration,
  sourceSha256:sha(wav), audioSha256:digest, correlation, visemes:cues.length,
  ...(normalized && {integratedLufs:normalized.integrated,truePeakDbtp:normalized.peak})}};
}

const jobsToRun = process.argv.includes('--sample')
 ? (openingOnly || idleOnly || snowOnly || easterEggs ? jobs.slice(0, 1) : [jobs[0],jobs.find(job=>job.category==='openReference')])
 : jobs;
const results = new Array(jobsToRun.length);
let next = 0, finished = 0;
const errors = [];
await Promise.all(Array.from({length:4},async () => {
 while (next < jobsToRun.length) {
  const index = next++;
  for (let attempt = 1; attempt <= 3; attempt++) {
   try {
    results[index] = await produce(jobsToRun[index]);
    if (++finished % 10 === 0 || finished === jobsToRun.length) console.log('Feedback audio ' + finished + '/' + jobsToRun.length);
    break;
   } catch (error) {
    if (attempt === 3) errors.push(new Error(jobsToRun[index].category + ' ' + jobsToRun[index].text + ': ' + error.message));
    else await new Promise(resolve => setTimeout(resolve, 500 * attempt));
   }
  }
 }
}));
if (errors.length) throw new AggregateError(errors, 'Feedback audio generation incomplete');
if (process.argv.includes('--sample')) process.exit(0);
const pools = {};
for (const {category, clip} of results) (pools[category] ??= []).push(clip);
assert.equal(new Set(results.map(row => row.clip.audio.sha256)).size, jobs.length);
await save(path.join(root,'feedback-pools.json'), {schema:'snow-speaks.step-feedback-pools/1',pools});
await save(path.join(root,'evidence/feedback-audio.json'),{passed:true,clips:results.length,
 counts:Object.fromEntries(Object.entries(pools).map(([key,value]) => [key,value.length])),proofs:results.map(row => row.proof)});
