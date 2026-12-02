import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {alignedEnglishWords} from './step-prosody.mjs';

const rate = 16000;
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const samples = seconds => Math.round(seconds * rate);
const bounded = value => Math.max(0, Math.min(1, value));
const fade = x => (1 - Math.cos(Math.PI * bounded(x))) / 2;
const sourceId = {'U02-01': 's29', 'U02-02': 's35'};
const profiles = {
  'U02-01/s30': ['clear-introduction', 'Hi, my name\'s Kim.'],
  'U02-01/context_s33': ['interrupted-introduction', 'Hi.'],
  'U02-02/context_s36': ['masked-name-ending', 'I\'m Ben…'],
  'U02-02/s40': ['guest-audio-dropout', '下一位刚要说名字，声音全断了。'],
};

export const pilotRoomSourceId = lessonId => sourceId[lessonId];
export function pilotSceneProfile(lessonId, clip) {
  const entry = profiles[lessonId + '/' + clip?.id];
  if (!entry) return null;
  assert.equal(clip?.speech?.text, entry[1], 'Pilot scene plan differs from the approved dialogue');
  return entry[0];
}

function pcmValues(pcm) {
  assert(Buffer.isBuffer(pcm) && pcm.length >= 2 && pcm.length % 2 === 0, 'PCM16LE is required');
  return Float64Array.from({length: pcm.length / 2}, (_, i) => pcm.readInt16LE(2 * i));
}

// A pair of overlapping speech-texture beds from the recorded room cue.
// Grains play backwards and in nonsequential order. Formant filtering and
// short grains keep the ambient voices indistinct and avoid a second lesson line.
function roomMurmur(pcm, length) {
  const input = pcmValues(pcm);
  const grain = samples(.087);
  const hop = samples(.036);
  assert(input.length > grain, 'Room source cue is too short');
  const filtered = new Float64Array(input.length);
  let lower = 0, upper = 0;
  for (let i = 0; i < input.length; i++) {
    lower += .085 * (input[i] - lower);
    upper += .38 * (input[i] - upper);
    filtered[i] = upper - lower;
  }
  const bed = new Float64Array(length);
  let seed = 0x3921b71d;
  for (let start = -grain + hop; start < length; start += hop) {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    const begin = seed % (filtered.length - grain);
    for (let sample = Math.max(0, start); sample < Math.min(length, start + grain); sample++) {
      const phase = sample - start;
      const window = Math.sin(Math.PI * phase / grain);
      bed[sample] += window * window * filtered[begin + grain - 1 - phase];
    }
  }
  let sumSquares = 0;
  for (const sample of bed) sumSquares += sample * sample;
  const rms = Math.sqrt(sumSquares / bed.length);
  assert(rms > 1, 'Room source cue has no useful speech texture');
  for (let i = 0; i < bed.length; i++) bed[i] /= rms;
  return bed;
}

function renderedTiming(style, dryCount, alignment) {
  if (style === 'clear-introduction') {
    assert.deepEqual(alignedEnglishWords(alignment).map(word => word.word), ['hi', 'my', "name's", 'kim']);
    return {end: dryCount, audibleAlignment: alignment};
  }
  if (style === 'interrupted-introduction') {
    assert.deepEqual(alignedEnglishWords(alignment).map(word => word.word), ['hi']);
    return {lead: dryCount - samples(.035), end: dryCount + samples(.50), audibleAlignment: alignment};
  }
  if (style === 'guest-audio-dropout') {
    return {lead: dryCount - samples(.026), dropout: dryCount + samples(.21), end: dryCount + samples(.46),
      audibleAlignment: alignment};
  }

  assert.equal(style, 'masked-name-ending');
  const dryWords = alignedEnglishWords(alignment);
  assert.deepEqual(dryWords.map(word => word.word), ["i'm", 'ben']);
  const name = dryWords.at(-1);
  const coda = name.phones.at(-1);
  assert.equal(coda.phone.toLowerCase().replace(/[012]$/, ''), 'n', 'Dry SOE must confirm the final consonant of Ben');
  assert(name.phones.length >= 3, 'Dry SOE must confirm the audible name stem');
  const previous = name.phones.at(-2);
  assert(previous.to <= coda.from + .006, 'Dry SOE does not separate the audible name stem and coda');
  const from = samples(coda.from);
  assert(from >= samples(.20) && from < dryCount && samples(coda.to) <= dryCount + 1,
    'Measured final consonant falls outside the recorded scene');
  const audibleAlignment = structuredClone(alignment);
  const audibleName = audibleAlignment.Words.at(-1);
  audibleName.PhoneInfos.pop();
  audibleName.MemEndTime = Math.min(Number(audibleName.MemEndTime), from / 16);
  return {lead: from - samples(.024), maskedFrom: from, end: dryCount + samples(.19), audibleAlignment};
}

export function renderPilotScene(style, dryPcm, roomPcm, alignment) {
  const dry = pcmValues(dryPcm);
  const {end, lead, dropout, maskedFrom, audibleAlignment} = renderedTiming(style, dry.length, alignment);
  assert(Number.isInteger(end) && end > 0 && end < rate * 15, 'Scene render duration is invalid');
  const bed = roomMurmur(roomPcm, end);
  // MPEG2 gapless metadata cannot discard the encoder tail when a new
  // frame starts with fewer than 47 real samples. Pad the silent scene
  // tail, leaving the dry take and the bounded overlays unchanged.
  const remainder = end % 576;
  const silentPaddingSamples = remainder > 0 && remainder < 47 ? 47 - remainder : 0;
  const pcm = Buffer.alloc((end + silentPaddingSamples) * 2);
  let peak = 0, maximumJoinDelta = 0, previousRoom = 0, maskedVoicePeak = 0;
  let bedPower = 0;
  for (let i = 0; i < end; i++) {
    const ending = fade((end - 1 - i) / samples(.066));
    const baseRoom = 93 * fade(i / samples(.082)) * ending;
    let volume = baseRoom;
    let voice = dry[i] ?? 0;
    if (style === 'interrupted-introduction') {
      volume += 950 * fade((i - lead) / samples(.105)) * ending;
    } else if (style === 'masked-name-ending') {
      volume += 880 * fade((i - lead) / samples(.055)) * ending;
      voice *= 1 - fade((i - lead) / (maskedFrom - lead));
      if (i >= maskedFrom) maskedVoicePeak = Math.max(maskedVoicePeak, Math.abs(voice));
    } else if (style === 'guest-audio-dropout') {
      volume = (volume + 525 * fade((i - lead) / samples(.093))) *
        (1 - fade((i - dropout) / samples(.053)));
    }
    const room = bed[i] * volume;
    const mixed = Math.round(voice + room);
    assert(Math.abs(mixed) < 32767, 'Scene effect would clip the PCM');
    pcm.writeInt16LE(mixed, i * 2);
    maximumJoinDelta = Math.max(maximumJoinDelta, Math.abs(room - previousRoom));
    previousRoom = room;
    peak = Math.max(peak, Math.abs(mixed));
    bedPower += room * room;
  }
  const roomRms = Math.sqrt(bedPower / end);
  assert(maskedVoicePeak === 0, 'Identifying consonant remains in the mixed scene');
  assert(roomRms >= 20 && maximumJoinDelta < 6000, 'Scene room-texture onset or level is unsuitable');
  assert(Math.abs(pcm.readInt16LE((end - 1) * 2)) <= Math.abs(dry.at(-1) ?? 0),
    'Scene tail does not end on its dry or silent boundary');
  if (dropout !== undefined) {
    const silent = pcm.subarray((dropout + samples(.115)) * 2);
    assert(silent.every(value => value === 0), 'Dropout must end in silence without residual guest voice');
  }

  return {pcm, alignment: audibleAlignment, proof: {
    rate, drySamples: dry.length, mixedSamples: pcm.length / 2,
    ...(silentPaddingSamples ? {silentPaddingSamples} : {}), peak, maskFromSample: maskedFrom ?? null,
    fadeStartSample: lead ?? null, dropoutSample: dropout ?? null,
    roomRms: Number(roomRms.toFixed(3)), maximumRoomSampleDelta: Number(maximumJoinDelta.toFixed(3)),
    maskedVoicePeak
  }};
}

export function buildPilotScene({output, style, dry, room, readWave, pcmWave, alignmentCues, transcode}) {
  assert(dry?.key && room?.key, 'Scene needs an archived dry recording and room source recording');
  const key = hash(JSON.stringify(['snow-speaks.step-pilot-scene/1', style, dry.key, room.key]));
  const stem = path.join(output, 'cache', key);
  const audPath = 'media/' + key + '.mp3';
  const mp3 = path.join(output, audPath);
  const dryWav = fs.readFileSync(path.join(output, 'cache', dry.key + '.clip.wav'));
  const roomWav = fs.readFileSync(path.join(output, 'cache', room.key + '.clip.wav'));
  const rendered = renderPilotScene(style, readWave(dryWav).pcm, readWave(roomWav).pcm, dry.alignment);
  const wav = pcmWave(rendered.pcm);
  const localFile = stem + '.clip.wav';
  if (fs.existsSync(localFile)) assert.deepEqual(fs.readFileSync(localFile), wav, 'Resumed scene PCM differs');
  else fs.writeFileSync(localFile, wav, {flag:'wx'});

  const compressed = transcode(localFile, mp3);
  const bytes = fs.readFileSync(mp3);
  const duration = rendered.pcm.length / (2 * rate);
  const measured = alignmentCues(rendered.alignment, duration, dry.config.language);
  assert(measured.usable, 'Scene requires audible, time-aligned speech');
  const recording = {
    schema: dry.schema, key, config: dry.config, displayText: dry.displayText, ttsText: dry.ttsText,
    audio: {url: audPath, sha256: hash(bytes), bytes: bytes.length, duration},
    duration, alignment: rendered.alignment, visemes: measured.cues, proof: compressed,
    scene: {
      schema:'snow-speaks.step-pilot-scene/1', style, dryKey:dry.key, roomKey:room.key,
      dryWavSha256:hash(dryWav), roomWavSha256:hash(roomWav), rendering:rendered.proof
    }
  };
  const proofFile = stem + '.proof.json';
  const encoded = JSON.stringify(recording, null, 2) + '\n';
  if (fs.existsSync(proofFile)) assert.equal(fs.readFileSync(proofFile, 'utf8'), encoded, 'Resumed scene evidence differs');
  else fs.writeFileSync(proofFile, encoded, {flag:'wx'});
  return {...recording, phones: measured.phones};
}

export function verifyPilotScene({style, proof, archive, readWave, pcm}) {
  const scene = proof.scene;
  assert.equal(scene?.schema, 'snow-speaks.step-pilot-scene/1', 'Expected a measured pilot-scene render');
  assert.equal(scene.style, style, 'Scene rendering profile differs from the approved cue');
  for (const key of [scene.dryKey, scene.roomKey])
    assert(/^[a-f0-9]{64}$/.test(key) && key !== proof.key, 'A scene source key must identify a separately archived recording');
  const key = hash(JSON.stringify([scene.schema, style, scene.dryKey, scene.roomKey]));
  assert.equal(proof.key, key, 'Scene asset key differs from its recipe');
  const dryProof = JSON.parse(archive.readFile('cache/' + scene.dryKey + '.proof.json'));
  assert.equal(dryProof.key, scene.dryKey);
  assert(!dryProof.scene, 'Scene effects must use an unmodified speech recording');
  assert.deepEqual(dryProof.config, proof.config, 'Scene changed the approved dry voice or text');
  const roomProof = JSON.parse(archive.readFile('cache/' + scene.roomKey + '.proof.json'));
  const roomSource = archive.source.steps.find(clip => clip.id === pilotRoomSourceId(archive.courseId));
  assert.equal(roomProof.key, scene.roomKey);
  assert(!roomProof.scene && roomProof.displayText === roomSource.speech.text,
    'Scene room texture must come from the archived authored room cue');
  const dryWav = archive.readFile('cache/' + scene.dryKey + '.clip.wav');
  const roomWav = archive.readFile('cache/' + scene.roomKey + '.clip.wav');
  assert.equal(hash(dryWav), scene.dryWavSha256);
  assert.equal(hash(roomWav), scene.roomWavSha256);
  const rendered = renderPilotScene(style, readWave(dryWav).pcm, readWave(roomWav).pcm, dryProof.alignment);
  assert.deepEqual(rendered.proof, scene.rendering, 'Scene render measurements differ');
  assert.deepEqual(rendered.alignment, proof.alignment, 'Scene alignment must include only audible speech');
  assert.deepEqual(rendered.pcm, pcm, 'Scene PCM differs from its archived source and render recipe');
  return dryProof;
}
