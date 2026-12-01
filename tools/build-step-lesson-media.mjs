import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {productionMain} from './step-recording-production.mjs';

const appRoot = fileURLToPath(new URL('../', import.meta.url));
const serverRoot = path.resolve(appRoot, '../server');
const ffmpeg = process.env.SNOW_FFMPEG || 'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';
const {synthesize, assess, alignmentCues, readWave, versions, cacheDir} =
  await import(pathToFileURL(path.join(serverRoot, 'services/tencent-speech.mjs')));
const sha = data => crypto.createHash('sha256').update(data).digest('hex');
const wordMatches = value => [...value.matchAll(/[A-Za-z]+(?:['’][A-Za-z]+)?/g)];
const wordKey = value => value.toLowerCase().replaceAll('’', "'");
const sentenceKey = value => value.trim().toLowerCase().replaceAll('’', "'").replace(/\s+/g, ' ');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
const save = (file, object) => fs.writeFileSync(file, JSON.stringify(object, null, 2) + '\n');
const safeId = id => typeof id === 'string' && /^[a-z][a-z0-9-]*$/.test(id);
const delays = milliseconds => new Promise(resolve => setTimeout(resolve, milliseconds));

export function resolveFocus(recording, speech, board, target) {
  if (!target?.phrase) return [];
  const boardWords = wordMatches(board.en);
  const phrase = wordMatches(target.phrase).map(word => wordKey(word[0]));
  const keys = boardWords.map(word => wordKey(word[0]));
  const spans = [];
  for (let i = 0; i <= keys.length - phrase.length; i++) {
    if (phrase.every((key, offset) => keys[i + offset] === key)) spans.push(i);
  }
  const from = spans[target.occurrence ?? 0];
  assert(Number.isInteger(from), 'Authored focus is absent from board');
  const spoken = wordMatches(speech.text).map(word => wordKey(word[0]));
  const rows = (recording.alignment.Words || []).filter(row => Number(row.MatchTag) === 0 &&
    Number.isFinite(Number(row.MemBeginTime)) && Number.isFinite(Number(row.MemEndTime)));
  if (speech.lang === 'zh') {
    // Chinese explanation deliberately points at an English board phrase.
    const first = recording.phones[0];
    assert(first, 'Chinese explanation has no aligned phone');
    return [[first.start, target.phrase, target.occurrence ?? 0],
      [Math.min(recording.duration, recording.phones.at(-1).end), '', null]];
  }
  const aligned = rows.map(row => wordKey(String(row.ReferenceWord ?? row.Word).replace(/_\d+$/, '')));
  assert.deepEqual(aligned, spoken, 'English alignment words must exactly match spoken text');
  const entries = [];
  for (let i = 0; i < spoken.length; i++) {
    const phraseIndex = phrase.indexOf(spoken[i]);
    if (phraseIndex < 0) continue;
    // Locate the same complete phrase in the spoken audio before transferring its word onsets.
    const spokenStart = i - phraseIndex;
    if (spokenStart < 0 || !phrase.every((key, offset) => spoken[spokenStart + offset] === key)) continue;
    const boardPosition = from + phraseIndex;
    const occurrence = keys.slice(0, boardPosition).filter(key => key === keys[boardPosition]).length;
    const start = Number(rows[i].MemBeginTime) / 1000;
    const end = Number(rows[i].MemEndTime) / 1000;
    assert(start >= 0 && end > start && end <= recording.duration + 0.15, 'Focus time outside recorded audio');
    entries.push([start, boardWords[boardPosition][0], occurrence]);
  }
  assert(entries.length, 'English focus has no measured word onset');
  const latestEnd = Math.max(...rows.map(row => Number(row.MemEndTime) / 1000));
  entries.push([Math.min(recording.duration, latestEnd), '', null]);
  return entries.filter((entry, i) => i === 0 || entry[0] > entries[i - 1][0]);
}

export function transcode(wavFile, mp3File) {
  execFileSync(ffmpeg, ['-nostdin', '-v', 'error', '-i', wavFile, '-map_metadata', '-1',
    '-ac', '1', '-ar', '16000', '-codec:a', 'libmp3lame', '-b:a', '64k', '-write_xing', '1',
    '-id3v2_version', '3', '-y', mp3File], {stdio: ['ignore', 'ignore', 'pipe']});
  const original = readWave(fs.readFileSync(wavFile)).pcm;
  const decoded = execFileSync(ffmpeg, ['-nostdin', '-v', 'error', '-i', mp3File,
    '-f', 's16le', '-ac', '1', '-ar', '16000', 'pipe:1'], {maxBuffer: 8 * 1024 * 1024});
  assert(Math.abs(original.length - decoded.length) <= 64, 'Encoded audio changed the sample duration');
  const length = Math.min(original.length, decoded.length);
  let xy = 0, xx = 0, yy = 0;
  for (let i = 0; i < length; i += 2) {
    const x = original.readInt16LE(i), y = decoded.readInt16LE(i);
    xy += x * y;
    xx += x * x;
    yy += y * y;
  }
  const correlation = xy / Math.sqrt(xx * yy);
  assert(correlation >= .98, 'Compressed waveform no longer matches aligned source');
  return {originalSamples: original.length / 2, decodedSamples: decoded.length / 2, correlation};
}

export function trimDigitalSilence(wavFile, clippedFile, report, measured) {
  const original = fs.readFileSync(wavFile);
  const {pcm, duration} = readWave(original);
  let first = 0, last = pcm.length / 2 - 1;
  while (first < last && pcm.readInt16LE(first * 2) === 0) first++;
  while (last > first && pcm.readInt16LE(last * 2) === 0) last--;
  const firstPhone = Math.min(...measured.phones.map(phone => phone.start));
  const lastPhone = Math.max(...measured.phones.map(phone => phone.end));
  const from = Math.max(0, Math.floor(Math.min(first / 16000, firstPhone) * 16000) - 400);
  const to = Math.min(pcm.length / 2, Math.ceil(Math.max((last + 1) / 16000 + .08, lastPhone + .025) * 16000));
  const clip = pcm.subarray(from * 2, to * 2);
  const header = Buffer.alloc(44);
  header.write('RIFF'); header.writeUInt32LE(clip.length + 36, 4); header.write('WAVEfmt ', 8);
  header.writeUInt32LE(16, 16); header.writeUInt16LE(1, 20); header.writeUInt16LE(1, 22);
  header.writeUInt32LE(16000, 24); header.writeUInt32LE(32000, 28);
  header.writeUInt16LE(2, 32); header.writeUInt16LE(16, 34); header.write('data', 36); header.writeUInt32LE(clip.length, 40);
  fs.writeFileSync(clippedFile, Buffer.concat([header, clip]));
  const offset = from / 16000, clipDuration = clip.length / 32000;
  const shifted = structuredClone(report);
  for (const word of shifted.Words || []) {
    for (const row of [word, ...(word.PhoneInfos || [])]) {
      row.MemBeginTime = Math.max(0, Number(row.MemBeginTime) - offset * 1000);
      row.MemEndTime = Math.min(clipDuration * 1000, Number(row.MemEndTime) - offset * 1000);
    }
  }
  return {report:shifted, duration:clipDuration, removedLeadingSeconds:offset,
    removedTrailingSeconds:duration - to / 16000};
}

if(process.argv[1] && import.meta.url===pathToFileURL(path.resolve(process.argv[1])).href){
  productionMain(process.argv.slice(2),{resolveFocus,transcode,trimDigitalSilence}).catch(error=>{console.error(error.message);process.exitCode=1;});
}
