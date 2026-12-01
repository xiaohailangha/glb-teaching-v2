import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const fixtureDirectory = path.join(root, 'scene-preview/test/fixtures/content/trial-capture');
const runtimeFile = path.join(root, 'scene-preview/web/trial-vad/trial-input-gain.js');
const frameSamples = 512, sampleRate = 16000;
const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const rounded = value => Number(value.toFixed(8));

// Offline proposal only. This module is never copied into trial-vad/ or selected
// by the app. Amplitude hysteresis conditions gain; it never classifies speech.
export class CandidateInputGain {
  constructor() { this.gain = 1; this.boost = false; this.high = 0; this.low = 0; }
  process(input) {
    let sum = 0, peak = 0;
    for (const sample of input) {
      const value = sample / 32768;
      sum += value * value;
      peak = Math.max(peak, Math.abs(value));
    }
    const rms = Math.sqrt(sum / input.length) || 0;
    this.high = rms >= .0044 ? this.high + 1 : 0;
    this.low = rms <= .0036 ? this.low + 1 : 0;
    if (this.high >= 2) this.boost = true;
    if (this.low >= 3) this.boost = false;
    const target = this.boost && rms > 0 ? Math.min(4, Math.max(1, .035 / rms)) : 1;
    this.gain += (target - this.gain) * (target > this.gain ? .25 : .15);
    const applied = Math.min(this.gain, peak > 0 ? .92 / peak : 4, 4);
    this.gain = applied;
    const pcm = new Int16Array(input.length);
    for (let i = 0; i < input.length; i++) pcm[i] = Math.round(input[i] * applied);
    return {pcm, gain: applied, inputRms: rms, inputPeak: peak, outputPeak: peak * applied};
  }
}

export function runtimeGainClass() {
  const scope = {self: {}};
  vm.runInNewContext(fs.readFileSync(runtimeFile, 'utf8'), scope, {filename: runtimeFile});
  return scope.self.SnowInputGain;
}

export function parsePcmWav(bytes) {
  if (bytes.length < 44 || bytes.toString('ascii', 0, 4) !== 'RIFF' ||
      bytes.toString('ascii', 8, 12) !== 'WAVE') throw Error('Invalid WAV fixture');
  let format, data;
  for (let at = 12; at + 8 <= bytes.length;) {
    const length = bytes.readUInt32LE(at + 4), end = at + 8 + length;
    if (end > bytes.length) throw Error('Truncated WAV fixture');
    const kind = bytes.toString('ascii', at, at + 4);
    if (kind === 'fmt ') format = bytes.subarray(at + 8, end);
    if (kind === 'data') data = bytes.subarray(at + 8, end);
    at = end + (length & 1);
  }
  if (!format || format.length < 16 || !data || format.readUInt16LE(0) !== 1 ||
      format.readUInt16LE(2) !== 1 || format.readUInt32LE(4) !== sampleRate ||
      format.readUInt16LE(14) !== 16 || data.length % 2) throw Error('Expected 16k mono PCM16 fixture');
  return Int16Array.from({length: data.length / 2}, (_, i) => data.readInt16LE(i * 2));
}

function quantile(values, q) {
  const sorted = [...values].sort((a, b) => a - b);
  return sorted.length ? sorted[Math.ceil((sorted.length - 1) * q)] : 0;
}
function stats(values) {
  const average = values.reduce((a, b) => a + b, 0) / (values.length || 1);
  return {minimum: rounded(Math.min(...values)), maximum: rounded(Math.max(...values)),
    mean: rounded(average), standardDeviation: rounded(Math.sqrt(values.reduce((s, x) => s + (x - average) ** 2, 0) / (values.length || 1))),
    p50: rounded(quantile(values, .5)), p95: rounded(quantile(values, .95)), p99: rounded(quantile(values, .99))};
}
function pcmHash(samples) {
  const bytes = Buffer.alloc(samples.length * 2);
  for (let i = 0; i < samples.length; i++) bytes.writeInt16LE(samples[i], i * 2);
  return sha(bytes);
}

export function measurePolicy(Gain, input, reference = null) {
  const gain = new Gain(), gains = [], steps = [], output = new Int16Array(input.length);
  let outputEnergy = 0, inputEnergy = 0, peak = 0, clippedSamples = 0;
  let firstInput = null, firstOutput = null, inverseError = 0, frameOffset = 0;
  let annotatedInputEnergy = 0, annotatedOutputEnergy = 0, annotatedSamples = 0;
  const from = reference ? Math.floor(reference.fromMs * sampleRate / 1000) : 0;
  const to = reference ? Math.ceil(reference.toMs * sampleRate / 1000) : input.length;
  for (let at = 0; at < input.length; at += frameSamples) {
    const frame = input.subarray(at, Math.min(at + frameSamples, input.length));
    const result = gain.process(frame);
    if (result.pcm.length !== frame.length || !Number.isFinite(result.gain)) throw Error('Gain changed frame shape');
    if (gains.length) steps.push(Math.abs(result.gain - gains.at(-1)));
    gains.push(result.gain);
    output.set(result.pcm, at);
    for (let i = 0; i < frame.length; i++) {
      const a = frame[i] / 32768, b = result.pcm[i] / 32768;
      inputEnergy += a * a; outputEnergy += b * b; peak = Math.max(peak, Math.abs(b));
      if (Math.abs(result.pcm[i]) >= 32767) clippedSamples++;
      if (frame[i] !== 0 && firstInput === null) firstInput = at + i;
      if (result.pcm[i] !== 0 && firstOutput === null) firstOutput = at + i;
      inverseError += (result.pcm[i] / result.gain - frame[i]) ** 2;
      if (at + i >= from && at + i < to) {
        annotatedInputEnergy += a * a; annotatedOutputEnergy += b * b; annotatedSamples++;
      }
    }
    frameOffset++;
  }
  const ratioDb = (a, b) => a > 0 && b > 0 ? rounded(10 * Math.log10(b / a)) : null;
  return {samples: output.length, frames: frameOffset,
    inputRms: rounded(Math.sqrt(inputEnergy / input.length)),
    outputRms: rounded(Math.sqrt(outputEnergy / input.length)),
    rmsChangeDb: ratioDb(inputEnergy, outputEnergy), outputPeak: rounded(peak), clippedSamples,
    firstInputNonzeroSample: firstInput, firstOutputNonzeroSample: firstOutput,
    firstNonzeroSamplePreserved: firstInput === firstOutput,
    inverseGainQuantizationRmseLsb: rounded(Math.sqrt(inverseError / input.length)),
    gain: stats(gains), gainSteps: stats(steps.length ? steps : [0]),
    finalGain: rounded(gains.at(-1)), outputPcmSha256: pcmHash(output),
    annotatedRegion: reference ? {fromMs: reference.fromMs, toMs: reference.toMs,
      inputRms: rounded(Math.sqrt(annotatedInputEnergy / (annotatedSamples || 1))),
      outputRms: rounded(Math.sqrt(annotatedOutputEnergy / (annotatedSamples || 1))),
      rmsChangeDb: ratioDb(annotatedInputEnergy, annotatedOutputEnergy)} : null};
}

function syntheticNoise(frames, peak, seed = 20261201) {
  let state = seed;
  return Int16Array.from({length: frames * frameSamples}, () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return Math.round((state / 0x100000000 * 2 - 1) * peak * 32767);
  });
}
function syntheticCases() {
  const threshold = Int16Array.from({length: 96 * frameSamples}, (_, i) => {
    const rms = Math.floor(i / frameSamples) % 2 ? .0041 : .0039;
    return Math.round(Math.sin((i % frameSamples) * Math.PI * 2 / 64) * rms * Math.SQRT2 * 32768);
  });
  const clap = syntheticNoise(160, .003);
  const onset = 80 * frameSamples;
  for (let i = 0; i < frameSamples; i++) {
    clap[onset + i] = Math.round(.99 * Math.exp(-i / 52) * Math.cos(i * .71) * 32767);
  }
  return [
    {id: 'synthetic-digital-silence', input: new Int16Array(160 * frameSamples), provenance: 'Exact digital zero, generated in memory'},
    {id: 'synthetic-low-noise', input: syntheticNoise(160, .003), provenance: 'Seeded uniform noise; not measured room ambience'},
    {id: 'synthetic-threshold-oscillation', input: threshold, provenance: 'Alternating .0039/.0041 RMS sine; not speech'},
    {id: 'synthetic-clap-after-noise', input: clap, provenance: 'Seeded noise plus decaying .99-peak impulse; not a microphone clap'},
  ];
}

export function compareInputGain() {
  const runtimeBefore = sha(fs.readFileSync(runtimeFile));
  const manifestBytes = fs.readFileSync(path.join(fixtureDirectory, 'neural-probabilities.json'));
  const manifest = JSON.parse(manifestBytes);
  const fixtures = manifest.cases.map(row => {
    const bytes = fs.readFileSync(path.join(fixtureDirectory, row.file));
    if (sha(bytes) !== row.fixtureSha256) throw Error('Pinned fixture hash differs: ' + row.id);
    return {id: row.id, input: parsePcmWav(bytes), fixtureSha256: row.fixtureSha256,
      provenance: row.provenance, reference: row.firstReferenceSoundMs === undefined ? null : {
        fromMs: row.firstReferenceSoundMs, toMs: row.targetEndMs}};
  });
  const Runtime = runtimeGainClass();
  const cases = [...fixtures, ...syntheticCases()].map(row => ({
    id: row.id, provenance: row.provenance, fixtureSha256: row.fixtureSha256 ?? null,
    inputPcmSha256: pcmHash(row.input), durationMs: row.input.length / 16,
    currentMax8: measurePolicy(Runtime, row.input, row.reference),
    candidateMax4: measurePolicy(CandidateInputGain, row.input, row.reference),
  }));
  const currentNoise = cases.find(row => row.id === 'synthetic-low-noise');
  const quiet = cases.filter(row => /(?:pen|thank)-(?:very-)?quiet$/.test(row.id));
  const runtimeAfter = sha(fs.readFileSync(runtimeFile));
  return {schema: 'snow-speaks.offline-gain-comparison/1', sampleRate, frameSamples,
    productionRuntimeSha256: runtimeBefore, productionRuntimeUnchanged: runtimeBefore === runtimeAfter,
    pinnedFixtureManifestSha256: sha(manifestBytes), pinnedFixtureCount: fixtures.length,
    syntheticCaseCount: syntheticCases().length, rawAudioWritten: false, rawTranscriptsLogged: false,
    policy: {current: 'Actual unmodified runtime max8, .035 target, .6 attack/.1 release, .92 peak headroom',
      candidate: 'Offline max4; amplitude hysteresis enter .0044x2 frames / exit .0036x3; .25 attack/.15 release; low energy tends to 1; .92 peak headroom',
      note: '.004 RMS is only an offline amplitude comparison point, not evidence of speech or correctness.'},
    aggregate: {candidateClippedSamples: cases.reduce((n, row) => n + row.candidateMax4.clippedSamples, 0),
      currentClippedSamples: cases.reduce((n, row) => n + row.currentMax8.clippedSamples, 0),
      syntheticNoiseRmsChangeDb: {current: currentNoise.currentMax8.rmsChangeDb, candidate: currentNoise.candidateMax4.rmsChangeDb},
      quietFixtureOutputChangeDb: quiet.map(row => ({id: row.id,
        candidateVersusCurrent: rounded(20 * Math.log10(row.candidateMax4.outputRms / row.currentMax8.outputRms))}))},
    decision: 'Do not promote: lower noise amplification trades against lower quiet-speech level; real human short words, fricatives, echo and iPhone route/latency comparison remain unverified.',
    realHumanRecordings: 0, realPhoneAcceptance: false, sileroAccuracyCompared: false,
    limits: ['No audio route, microphone or acoustic environment was measured.',
      'Cached Leo attenuation is not a human whisper or a first-consonant accuracy test.',
      'Sample retention, gain/peak/clipping and quantization statistics do not establish VAD or grading accuracy.',
      'The candidate remains a Node-only experiment; production parameters and packaged VAD files are unchanged.'], cases};
}

if (path.resolve(process.argv[1] ?? '') === fileURLToPath(import.meta.url)) {
  const report = compareInputGain();
  const output = path.join(root, 'work/step-remediation-20261201/gain-comparison.json');
  fs.mkdirSync(path.dirname(output), {recursive: true});
  fs.writeFileSync(output, JSON.stringify(report, null, 2) + '\n');
  console.log(JSON.stringify({output, runtimeUnchanged: report.productionRuntimeUnchanged,
    cases: report.cases.length, ...report.aggregate, decision: 'Keep production gain unchanged; human/phone validation pending.'}));
}
