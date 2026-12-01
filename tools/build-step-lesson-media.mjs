import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {lintLessonScript} from './lint-lesson-script.mjs';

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

function transcode(wavFile, mp3File) {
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

function trimDigitalSilence(wavFile, clippedFile, report, measured) {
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

async function main(args) {
  let output, produce = false;
  const scripts = [];
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--output') output = args[++i];
    else if (args[i] === '--produce') produce = true;
    else if (args[i].startsWith('--')) throw Error('Unknown option ' + args[i]);
    else scripts.push(path.resolve(args[i]));
  }
  assert(output && scripts.length > 0 && scripts.length <= 3,
    'Usage: node tools/build-step-lesson-media.mjs <script.json> ... --output <directory> [--produce]');
  output = path.resolve(output);
  assert(output.startsWith(path.join(appRoot, 'work') + path.sep), 'Output must be inside App work');
  assert(fs.existsSync(ffmpeg), 'FFmpeg is required');
  const lessons = scripts.map(file => ({file, data: read(file)}));
  const ids = new Set();
  for (const lesson of lessons) {
    assert(safeId(lesson.data.id) && !ids.has(lesson.data.id), 'Invalid or repeated lesson id');
    ids.add(lesson.data.id);
    const report = lintLessonScript(lesson.data);
    assert(report.passed, 'Script lint failed for ' + lesson.data.id + ': ' + JSON.stringify(report.issues));
  }
  const voice = 403008;
  const options = {provider: 'tencent', model: versions.tts, voice, speed: 0, rate: 16000, pcm: 's16le-mono'};
  const cache = path.join(output, 'cache');
  const media = path.join(output, 'media');
  const lessonDirectory = path.join(output, 'lessons');
  fs.mkdirSync(cache, {recursive: true});
  fs.mkdirSync(media, {recursive: true});
  fs.mkdirSync(lessonDirectory, {recursive: true});
  const jobs = new Map();
  for (const {data} of lessons) {
    for (const step of [...data.steps, ...Object.values(data.replyClips ?? {})]) {
      if (!step.speech) continue;
      const {lang, text} = step.speech;
      assert(['zh', 'en'].includes(lang) && typeof text === 'string', 'Bad speech');
      const config = {...options, language: lang, text};
      const key = sha(JSON.stringify(config));
      jobs.set(key, {key, config, speech: step.speech});
    }
  }
  console.log(JSON.stringify({stage: 'media-preflight',lessons: lessons.length, uniqueRecordings: jobs.size,
    output, voice, produce}));
  if (!produce) return;

  let generated = 0, reused = 0, aligned = 0;
  const results = new Map();
  const oldRaw = [];
  if (fs.existsSync(cacheDir)) {
    for (const name of fs.readdirSync(cacheDir)) {
      if (!name.endsWith('.raw.json')) continue;
      try {
        const item = read(path.join(cacheDir, name));
        if (item.voice === voice && typeof item.text === 'string') oldRaw.push({name, item});
      } catch {}
    }
  }
  for (const job of jobs.values()) {
    const stem = path.join(cache, job.key);
    const wavFile = stem + '.wav', rawFile = stem + '.raw.json', alignmentFile = stem + '.alignment.json';
    let raw;
    if (fs.existsSync(wavFile) && fs.existsSync(rawFile)) {
      raw = read(rawFile);
      assert.deepEqual(raw.config, job.config, 'Cache configuration mismatch');
      assert.equal(sha(fs.readFileSync(wavFile)), raw.wavSha256, 'Source cache integrity failure');
      reused++;
    } else {
      assert(!fs.existsSync(wavFile) && !fs.existsSync(rawFile), 'Incomplete source cache; inspect before retry');
      // Old teachingAudio keys contain voice, speed, language and text.
      const previousKey = sha(JSON.stringify({version:1,text:job.config.text,voice,speed:0,language:job.config.language}));
      const prior = oldRaw.find(candidate => candidate.name === previousKey + '.raw.json' &&
        candidate.item.text === job.config.text && candidate.item.voice === voice &&
        fs.existsSync(path.join(cacheDir, previousKey + '.wav')));
      let audio;
      if (prior) {
        audio = {...prior.item, wav: fs.readFileSync(path.join(cacheDir, previousKey + '.wav'))};
        reused++;
      } else {
        audio = await synthesize(job.config.text, {voice, speed: 0});
        generated++;
      }
      const {duration} = readWave(audio.wav);
      assert(duration >= .25 && duration <= 15, 'Short lesson clip duration outside supported range');
      fs.writeFileSync(wavFile, audio.wav, {flag:'wx'});
      raw = {config: job.config, duration, wavSha256:sha(audio.wav),
        synthesisSubtitles:audio.subtitles, ...(prior?{source:'existing-voice-checked-cache',sourceKey:previousKey}:{source:'tencent-tts'})};
      save(rawFile, raw);
    }
    let report;
    if (fs.existsSync(alignmentFile)) report = read(alignmentFile);
    else {
      const previousKey = sha(JSON.stringify({version:1,text:job.config.text,voice,speed:0,language:job.config.language}));
      const prior = path.join(cacheDir, previousKey + '.alignment.json');
      const priorWav = path.join(cacheDir, previousKey + '.wav');
      if (fs.existsSync(prior) && fs.existsSync(priorWav) && sha(fs.readFileSync(priorWav)) === raw.wavSha256) {
        report = read(prior);
      } else {
        report = await assess(fs.readFileSync(wavFile), {text:job.config.text, language:job.config.language, strictness:2});
        aligned++;
      }
      save(alignmentFile, report);
    }
    const measured = alignmentCues(report, raw.duration, job.config.language);
    assert(measured.usable, 'Incomplete phoneme alignment for ' + job.speech.lang + ' ' + job.speech.text);
    const trimmed = trimDigitalSilence(wavFile, stem + '.clip.wav', report, measured);
    const alignment = alignmentCues(trimmed.report, trimmed.duration, job.config.language);
    assert(alignment.usable, 'Trimmed phoneme alignment is incomplete');
    const mp3File = path.join(media, job.key + '.mp3');
    const compressed = transcode(stem + '.clip.wav', mp3File);
    const bytes = fs.readFileSync(mp3File);
    const item = {key:job.key,config:job.config,duration:trimmed.duration,alignment:trimmed.report,phones:alignment.phones,
      visemes:alignment.cues,audio:{url:'media/'+job.key+'.mp3',sha256:sha(bytes),bytes:bytes.length,duration:trimmed.duration},
      proof:{wavSha256:raw.wavSha256,removedLeadingSeconds:trimmed.removedLeadingSeconds,
        removedTrailingSeconds:trimmed.removedTrailingSeconds,...compressed}};
    results.set(job.key, item);
    save(stem+'.proof.json', {...item,alignment:undefined,phones:undefined});
    console.log(JSON.stringify({stage:'recorded',done:results.size,total:jobs.size,language:job.speech.lang,
      text:job.speech.text,duration:raw.duration,mp3Bytes:bytes.length,generated,reused,aligned}));
    await delays(100);
  }

  const entries = [];
  function compileStep(step) {
    const compiled = structuredClone(step);
    if (!step.speech) return compiled;
    const key = sha(JSON.stringify({...options,language:step.speech.lang,text:step.speech.text}));
    const recording = results.get(key);
    assert(recording);
    compiled.audio = recording.audio;
    compiled.visemes = recording.visemes;
    compiled.captionTimeline = [[0,step.speech.text]];
    compiled.focusTimeline = resolveFocus(recording,step.speech,step.board,step.highlight);
    return compiled;
  }
  for (const {data,file} of lessons) {
    const steps = data.steps.map(compileStep);
    const replyClips = Object.fromEntries(Object.entries(data.replyClips ?? {}).map(([key,step]) => [key,compileStep(step)]));
    const replays = {}, vocabulary = [];
    for (const step of [...steps,...Object.values(replyClips)]) {
      if (step.speech?.lang !== 'en') continue;
      const replayKey = sentenceKey(step.speech.text);
      if (!replays[replayKey]) replays[replayKey] = {speech:step.speech, board:step.board, audio:step.audio,
        visemes:step.visemes,captionTimeline:step.captionTimeline,focusTimeline:step.focusTimeline};
      const tokens=wordMatches(step.speech.text);
      if (tokens.length===1 && step.board.pos) {
        const word=wordKey(tokens[0][0]);
        if (!vocabulary.some(item=>item.word===word)) vocabulary.push({word,meaning:step.board.zh,
          ipa:step.board.ipa??'',wordClass:step.board.pos,replayKey});
      }
    }
    const compiled = {schema:'snow-speaks.step-lesson/1',id:data.id,title:data.title,objective:data.objective,
      sourceSha256:sha(fs.readFileSync(file)),voice,steps,replyClips,replays,vocabulary};
    const name=data.id+'.json';
    save(path.join(lessonDirectory,name),compiled);
    const bytes=fs.readFileSync(path.join(lessonDirectory,name));
    assert(!bytes.toString().includes('base64') && !bytes.toString().includes('inlineAudio'), 'Embedded audio is forbidden');
    entries.push({id:data.id,title:data.title,url:'lessons/'+name,sha256:sha(bytes),bytes:bytes.length,
      steps:steps.length,audioSteps:steps.filter(step=>step.audio).length});
  }
  const index={schema:'snow-speaks.step-catalog/1',revision:'step-trial-20261201-v1',lessons:entries};
  save(path.join(output,'index.json'),index);
  const publicFiles = [
    {path:'index.json',sha256:sha(fs.readFileSync(path.join(output,'index.json'))),
      bytes:fs.statSync(path.join(output,'index.json')).size},
    ...entries.map(lesson=>({path:lesson.url,sha256:lesson.sha256,bytes:lesson.bytes})),
    ...[...results.values()].map(item=>({path:item.audio.url,sha256:item.audio.sha256,bytes:item.audio.bytes})),
  ];
  save(path.join(output,'asset-manifest.json'),{schema:'snow-speaks.step-assets/1',files:publicFiles});
  save(path.join(output,'production-report.json'),{generated,reused,aligned,uniqueRecordings:results.size,
    lessons:entries,allMediaExternal:true,allVisemesFromMeasuredAlignment:true});
  console.log(JSON.stringify({stage:'complete',generated,reused,aligned,lessons:entries.length,uniqueRecordings:results.size}));
}
if(process.argv[1] && import.meta.url===pathToFileURL(path.resolve(process.argv[1])).href){
  main(process.argv.slice(2)).catch(error=>{console.error(error.message);process.exitCode=1;});
}
