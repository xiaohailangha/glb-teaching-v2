import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {pcmWave, readWave} from '../../server/services/tencent-speech.mjs';
import {resolveFocus, transcode, trimDigitalSilence} from './build-step-lesson-media.mjs';
import {preflightProduction, produceStepRecording, productionMain} from './step-recording-production.mjs';
import {normalizedEnglishTokens} from './step-prosody.mjs';
import {verifyStepLessonMedia} from './verify-step-lesson-media.mjs';

const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const write = (file, value) => fs.writeFileSync(file, JSON.stringify(value));
const publishedCatalog = fileURLToPath(new URL('../../server/data/guided/published-courses.json', import.meta.url));

function exampleScript({id, title, goal}) {
  const speech = (id, stage, lang, text, en = text) => ({
    id, stage, speech: {lang, text}, board: {en}, highlight: {phrase: en, occurrence: 0},
  });
  return {
    schema: 'snow-speaks.lesson-script/1', id, title, objective: goal,
    steps: [
      speech('s01', 'word', 'zh', '先看这个词。', 'Two'),
      speech('s02', 'chunk', 'en', 'Two again.'),
      speech('s03', 'sentence', 'zh', '听听怎么道谢。', 'Thank you.'),
      speech('s04', 'sentence', 'en', 'Thank you.'),
      {id: 's05', stage: 'sentence', board: {en: 'Thank you.'},
        practice: {mode: 'repeat', target: 'Thank you.', demoClipId: 's04'}},
      {id: 's06', stage: 'dialogue', board: {en: 'You: "… pen …"', zh: '借一支笔'},
        practice: {mode: 'open', taskIntent: '礼貌地借一支笔', requiredMeaning: ['request', 'pen'],
          modelAnswers: ['Could I borrow a pen?'], demoClipId: 'hidden_answer', feedbackKey: 'borrow',
          promptClipId: 'invite', replyKeys: ['accept']}},
    ],
    replays: {hidden_answer: speech('hidden_answer', 'dialogue', 'en', 'Could I borrow a pen?')},
    replyClips: {invite: speech('invite', 'dialogue', 'zh', '向我借支笔。', 'Pen'),
      accept: speech('accept', 'dialogue', 'zh', '给你一支笔。', 'Pen')},
    feedback: {openHints: {borrow: speech('borrow', 'dialogue', 'zh', '试着开口借笔。', 'Pen')}},
    vocabularyProgression: {newFocus: [{term: 'thank', meaning: '表示感谢', ipa: '/θæŋk/', wordClass: '动词'}]},
  };
}

function scratch(t) {
  const parent = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(parent, 'snow-step-media-test-'));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(root)), parent);
    fs.rmSync(root, {recursive: true, force: true});
  });
  return root;
}

test('read-only preflight validates actual catalog entries beyond the trial lessons without a three-lesson limit', async t => {
  const root = scratch(t), settings = {lessonsRoot: path.join(root, 'uncreated')};
  const {courses} = read(publishedCatalog);
  const entries = [courses[17], courses[199], courses[456], courses.at(-1)];
  const files = entries.map(entry => {
    const file = path.join(root, entry.id + '.json');
    write(file, exampleScript(entry));
    return file;
  });
  const report = await productionMain([...files, '--check'], {settings, record() { assert.fail('Preflight attempted recording'); }});
  assert.deepEqual(report.lessons.map(row => row.id), entries.map(row => row.id));
  assert.equal(report.lessons[3].output, path.join(settings.lessonsRoot, entries[3].id));
  assert(!fs.existsSync(settings.lessonsRoot));
  assert.throws(() => preflightProduction([...files, '--produce'], settings), /one explicit matching/);
  assert.throws(() => preflightProduction([files[0], '--course-id', entries[1].id], settings), /must match/);
  assert.throws(() => preflightProduction([files[0], files[0], '--check'], settings), /duplicate lesson/);

  const data = read(files[0]);
  data.title += '!';
  write(files[0], data);
  assert.throws(() => preflightProduction([files[0], '--check'], settings), /title must match/);
  data.title = entries[0].title;
  data.steps[4].practice.demoClipId = 'missing';
  write(files[0], data);
  assert.throws(() => preflightProduction([files[0], '--check'], settings), /COMPLETE_DEMO_REQUIRED/);
  data.steps[4].practice.demoClipId = 's04';
  data.steps[3].practice = {mode: 'repeat', target: 'Thank you.', demoClipId: 's04'};
  write(files[0], data);
  assert.throws(() => preflightProduction([files[0], '--check'], settings), /demos and answer windows must be separate/);
  data.id = 'U99-NOT-IN-PUBLISHED-CATALOG';
  write(files[0], data);
  assert.throws(() => preflightProduction([files[0], '--check'], settings), /Unknown or invalid published course ID/);
});

test('English focus selects the requested repeat occurrence and keeps both words of a repeated-token phrase', () => {
  function row(Word, MemBeginTime, MemEndTime) { return {Word, MatchTag: 0, MemBeginTime, MemEndTime}; }
  const speech = {lang: 'en', text: 'Go, go now.'}, board = {en: speech.text};
  const recording = {duration: 1.4, alignment: {Words: [row('go', 80, 360), row('go_2', 400, 670), row('now', 710, 1020)]}};
  assert.deepEqual(resolveFocus(recording, speech, board, {phrase: 'go', occurrence: 1}), [[.4, 'go', 1], [.67, '', null]]);
  assert.deepEqual(resolveFocus(recording, speech, board, {phrase: 'go, go', occurrence: 0}),
    [[.08, 'Go', 0], [.4, 'go', 1], [.67, '', null]]);
});

// The speech service below only returns deterministic test waveforms and timed
// phone fixtures. The actual encoder, evidence files and verifier run locally.
function fixtureProviders() {
  const calls = [];
  function synthesizeRecording(text) {
    calls.push(text);
    const carrier = /[：]/.test(text) && /\p{Script=Han}/u.test(text);
    const words = normalizedEnglishTokens(text);
    const ranges = carrier ? [[.13, .45]] : [];
    const start = carrier ? 1 : .13;
    for (let i = 0; i < Math.max(1, words.length); i++) ranges.push([start + i * .39, start + i * .39 + .34]);
    const pcm = Buffer.alloc(Math.ceil((ranges.at(-1)[1] + .16) * 16000) * 2);
    for (const [start, end] of ranges) {
      for (let at = Math.round(start * 16000); at < Math.round(end * 16000); at++) {
        pcm.writeInt16LE(Math.round(4800 * Math.sin(at / 7)), at * 2);
      }
    }
    return {wav: pcmWave(pcm)};
  }
  function assessRecording(wav, {text, language}) {
    const {pcm} = readWave(wav);
    const tokens = normalizedEnglishTokens(text);
    if (language === 'zh') tokens.unshift('听');
    const ranges = [];
    for (let sample = 0; sample < pcm.length / 2; sample++) {
      if (Math.abs(pcm.readInt16LE(sample * 2)) <= 16) continue;
      if (ranges.length === 0 || sample - ranges.at(-1)[1] > 160) ranges.push([sample, sample]);
      else ranges.at(-1)[1] = sample;
    }
    assert.equal(ranges.length, tokens.length);
    const Words = ranges.map(([from, to], i) => {
      const MemBeginTime = from / 16, MemEndTime = (to + 1) / 16;
      return {Word: tokens[i], MatchTag: 0, MemBeginTime, MemEndTime,
        PhoneInfos: [{Phone: language === 'zh' && i === 0 ? 'i' : 'eh', MemBeginTime, MemEndTime}]};
    });
    return {Words, PronAccuracy: 95, PronCompletion: 1};
  }
  return {calls, synthesizeRecording, assessRecording};
}

test('formal candidate is fully verified before promotion with sourced and lean per-course manifests', async t => {
  const root = scratch(t), catalogFile = path.join(root, 'catalog.json'), lessonsRoot = path.join(root, 'lessons');
  const entry = {id: 'TEST-001', title: '测试课', goal: '完成示例对话。'};
  write(catalogFile, {schema: 'snow-speaks.formal-library-catalog/1', courses: [entry]});
  fs.mkdirSync(lessonsRoot);
  const draft = path.join(lessonsRoot, entry.id, 'source');
  fs.mkdirSync(draft,{recursive:true});
  const source = path.join(draft, 'lesson-script.json');
  const script=exampleScript(entry);
  write(source,script);
  fs.writeFileSync(path.join(draft,'review.md'),'# Approved review\n');
  const {lintLessonScript}=await import('./lint-lesson-script.mjs');
  write(path.join(draft,'lint-report.json'),{...lintLessonScript(script),source:'source/lesson-script.json'});
  const providers = fixtureProviders();
  const options = {resolveFocus, transcode, trimDigitalSilence, settings: {catalogFile, lessonsRoot},
    record: (speech, options) => produceStepRecording(speech, {...options, ...providers})};
  const args = ['--produce','--course-id',entry.id];
  const result = await productionMain(args, options);
  const output = result.lessons[0].output;
  const backup=fs.readdirSync(lessonsRoot).find(name=>name.startsWith('.'+entry.id+'-draft-backup-'));
  assert(backup);
  assert.equal(output, path.join(lessonsRoot, entry.id));
  assert(providers.calls.includes('先听这个短语：Two again.'));
  assert(!providers.calls.includes('Thank you.'), 'Previously accepted bytes should be reused');
  assert.equal(verifyStepLessonMedia(output, {catalogFile, expectedCourseId: entry.id}).passed, true);

  const runFiles = read(path.join(output, 'asset-manifest.json')).files.map(entry => entry.path);
  const archiveFiles = read(path.join(output, 'archive-manifest.json')).files.map(entry => entry.path);
  assert(runFiles.every(file => archiveFiles.includes(file)));
  assert(runFiles.every(file => /^(index\.json|lessons\/|media\/)/.test(file)));
  assert(archiveFiles.includes('source/lesson-script.json'));
  assert(archiveFiles.includes('source/review.md'));
  assert.equal(fs.readFileSync(path.join(output,'source/review.md'),'utf8'),'# Approved review\n');
  assert(archiveFiles.includes('source/lint-report.json'));
  assert(archiveFiles.includes('source/compiled-lint-report.json'));
  assert(archiveFiles.includes('verification-report.json'));
  assert(archiveFiles.some(file => file.endsWith('.source.wav')));
  assert(archiveFiles.some(file => file.endsWith('.rough.alignment.json')));
  const lesson = read(path.join(output, 'lessons', entry.id + '.json'));
  assert.deepEqual(lesson.vocabulary.map(value => value.word), ['thank']);
  assert(lesson.replays.hidden_answer?.audio);
  assert(lesson.replays.thank?.audio);
  assert(lesson.feedback.openHints.borrow?.audio);
  assert(!Object.hasOwn(lesson.feedback, 'early'));
  await assert.rejects(productionMain(args, options), /Refusing to replace a frozen course archive/);

  const archivePath = path.join(output, 'archive-manifest.json');
  const archive = read(archivePath);
  for (const [file, message] of [['production-report.json', /Required archived file missing: production-report\.json/],
    ['verification-report.json', /lacks its sealed verification report/]]) {
    const reportPath = path.join(output, file);
    const originalReport = fs.readFileSync(reportPath);
    fs.unlinkSync(reportPath);
    write(archivePath, {...archive, files: archive.files.filter(entry => entry.path !== file)});
    assert.throws(() => verifyStepLessonMedia(output, {catalogFile, expectedCourseId: entry.id}), message);
    fs.writeFileSync(reportPath, originalReport);
  }
  write(archivePath, archive);
});
