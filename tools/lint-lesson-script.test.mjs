import assert from 'node:assert/strict';
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
import {test} from 'node:test';
import {lintLessonScript, positions} from './lint-lesson-script.mjs';

const sample = JSON.parse(fs.readFileSync(new URL('../docs/stage1-20261201/sample-lesson.json', import.meta.url)));
const check = (change) => {
  const draft = structuredClone(sample);
  change(draft);
  return lintLessonScript(draft);
};
const has = (report, code, severity = 'error') => report.issues.some(issue => issue.code === code && issue.severity === severity);
const firstZh = draft => draft.steps.find(step => step.speech?.lang === 'zh');
const firstEn = draft => draft.steps.find(step => step.speech?.lang === 'en');

test('review sample passes and retains human review requirements', () => {
  const report = lintLessonScript(sample);
  assert.equal(report.passed, true);
  assert.equal(report.errors, 0);
  assert.equal(report.warnings, 0);
  assert.equal(report.manualReviewRequired, true);
  assert.equal(report.lessons[0].openTurns, 2);
});
test('open dialogue rejects a large English target and requires performed context plus spoken hand-off',()=>{
 assert(has(check(draft=>{draft.steps.find(s=>s.practice?.mode==='open').board={en:'pen',zh:'笔'};}),'OPEN_BOARD_PROMPT'));
 assert(has(check(draft=>{delete draft.steps.find(s=>s.id==='s45').practice.contextClipId;}),'OPEN_SPOKEN_CONTEXT_REQUIRED'));
 assert(has(check(draft=>{delete draft.steps.find(s=>s.id==='s45').practice.promptClipId;}),'OPEN_SPOKEN_PROMPT_REQUIRED'));
 assert(has(check(draft=>{draft.steps.find(s=>s.id==='s45').board.context.en="I'm Ben.";}),'OPEN_CONTEXT_BOARD'));
});
test('open boards require a cue-only initiating slot and an empty response slot',()=>{
 assert(has(check(draft=>{draft.steps.find(s=>s.id==='s43').board.en='You: "…"';}),'OPEN_INITIATION_SLOT'));
 assert(has(check(draft=>{draft.steps.find(s=>s.id==='s43').board.en='You: "… water …"';}),'OPEN_INITIATION_SLOT'));
 assert(has(check(draft=>{draft.steps.find(s=>s.id==='s45').board.en='You: "… pen …"';}),'OPEN_RESPONSE_SLOT'));
});
test('adjacent identical English demonstration is rejected before production', () => {
  const report=check(draft=>{
    const first=draft.steps.findIndex(step=>step.speech?.lang==='en');
    draft.steps.splice(first+1,0,{...structuredClone(draft.steps[first]),id:'duplicate-demo'});
  });
  assert(has(report,'ADJACENT_ENGLISH_REPLAY'));
});
test('TTS punctuation may remove a short-phrase comma but cannot change words or meaning', () => {
  const valid=check(draft=>{const step=draft.steps.find(step=>step.speech?.text==='A pen, please.');step.speech.ttsText='A pen please.';});
  assert.equal(has(valid,'TTS_TEXT_POLICY'),false);
  for(const ttsText of ['A pencil please.','Please a pen.','A pen please!']){
    assert(has(check(draft=>{const step=draft.steps.find(step=>step.speech?.text==='A pen, please.');step.speech.ttsText=ttsText;}),'TTS_TEXT_POLICY'));
  }
});
test('20 Chinese characters pass, 21 and 26 warn, 27 block', () => {
  assert.equal(has(check(draft => firstZh(draft).speech.text = '字'.repeat(20)), 'CHINESE_LENGTH', 'warning'), false);
  for (const length of [21, 26]) {
    const report = check(draft => firstZh(draft).speech.text = '字'.repeat(length));
    assert.equal(has(report, 'CHINESE_LENGTH', 'warning'), true);
    assert.equal(report.passed, true);
  }
  assert.equal(has(check(draft => firstZh(draft).speech.text = '字'.repeat(27)), 'CHINESE_LENGTH'), true);
});
test('Chinese average at 13.5 passes and at 14 blocks without long-segment errors', () => {
  const change = length => draft => {
    for (const step of draft.steps.filter(step => step.speech?.lang === 'zh')) step.speech.text = '字'.repeat(length);
  };
  assert.equal(has(check(draft => {
    const steps = draft.steps.filter(step => step.speech?.lang === 'zh');
    for (const [index, step] of steps.entries()) step.speech.text = '字'.repeat(index < steps.length / 2 ? 13 : 14);
  }), 'CHINESE_AVERAGE'), false);
  const report = check(change(14));
  assert.equal(has(report, 'CHINESE_AVERAGE'), true);
  assert.equal(has(report, 'CHINESE_LENGTH'), false);
});
test('mixed Chinese and English speech is blocked in each language', () => {
  assert.equal(has(check(draft => firstZh(draft).speech.text = '听 pen'), 'MIXED_SPEECH'), true);
  assert.equal(has(check(draft => firstEn(draft).speech.text = '笔 pen'), 'MIXED_SPEECH'), true);
});
test('language imbalance and missing word focus are blocked', () => {
  assert.equal(has(check(draft => draft.steps = draft.steps.filter(step => step.speech?.lang !== 'zh')), 'LANGUAGE_BALANCE'), true);
  assert.equal(has(check(draft => draft.steps.forEach(step => delete step.highlight)), 'FOCUS_COVERAGE'), true);
  assert.equal(has(check(draft => delete firstEn(draft).highlight), 'MODEL_WITHOUT_FOCUS'), true);
});
test('focus recognizes punctuation and requires an existing complete-word occurrence', () => {
  const valid = check(draft => {
    const step = firstEn(draft);
    step.board.en = 'No, thanks. Just water, please.';
    step.speech.text = 'No, thanks.';
    step.highlight = {phrase: 'no thanks', occurrence: 0};
  });
  assert.equal(has(valid, 'FOCUS_TARGET'), false);
  assert.equal(has(check(draft => firstEn(draft).highlight.occurrence = 1), 'FOCUS_TARGET'), true);
});
test('images, filler and unknown board copy fields are blocked', () => {
  assert.equal(has(check(draft => firstZh(draft).board = {...firstZh(draft).board, image: 'image.png'}), 'BOARD_IMAGE'), true);
  assert.equal(has(check(draft => firstZh(draft).speech.text = '太棒了'), 'EXTRA_COPY'), true);
  assert.equal(has(check(draft => firstZh(draft).board = {...firstZh(draft).board, banner: 'message'}), 'BOARD_FIELDS'), true);
});
test('answer leakage, too many open turns and absent scaffolding are blocked', () => {
  assert.equal(has(check(draft => {
    const step = draft.steps.find(step => step.practice?.mode === 'open');
    step.board = {en: step.practice.modelAnswers[0], zh: ''};
  }), 'ANSWER_VISIBLE'), true);
  assert.equal(has(check(draft => {
    const step = structuredClone(draft.steps.find(step => step.practice?.mode === 'open'));
    step.id = 'another-dialogue';
    draft.steps.push(step);
  }), 'OPEN_TURN_COUNT'), true);
  assert.equal(has(check(draft => draft.steps.forEach(step => {
    if (step.stage === 'chunk') step.stage = 'word';
  })), 'SCAFFOLD_SEQUENCE'), true);
});
test('CLI succeeds for the draft and rejects the untouched baseline', () => {
  const run = file => spawnSync(process.execPath, ['tools/lint-lesson-script.mjs', file, '--json'], {
    cwd: new URL('../', import.meta.url), encoding: 'utf8',
  });
  const draft = run('docs/stage1-20261201/sample-lesson.json');
  assert.equal(draft.status, 0);
  const baseline = run('scene-preview/assets/guided/first-three.json');
  assert.equal(baseline.status, 1);
  const report = JSON.parse(baseline.stdout);
  assert.equal(report.lessons.length, 3);
  assert.equal(has(report, 'CHINESE_LENGTH'), true);
  assert.equal(has(report, 'CHINESE_AVERAGE'), false);
});
test('word-class labels match the current App Chinese label set exactly', () => {
  const source = fs.readFileSync(new URL('../scene-preview/lib/features/lesson/presentation/teaching_engine_panel.dart', import.meta.url), 'utf8');
  const block = source.match(/const _teachingLabels = \{([\s\S]*?)\};/);
  assert(block);
  const labels = Array.from(block[1].matchAll(/'([^']+)'/g), match => match[1]);
  assert.deepEqual([...positions].sort(), labels.sort());
  assert.equal(has(check(draft => firstEn(draft).board = {...firstEn(draft).board, pos: '名词'}), 'WORD_CLASS'), false);
  assert.equal(has(check(draft => firstEn(draft).board = {...firstEn(draft).board, pos: 'n.'}), 'WORD_CLASS'), true);
});

test('all three stage-two scripts are lint-clean with two open turns', () => {
  for (const file of ['sample-lesson.json', 'sample-order-water.json', 'sample-ask-repeat.json']) {
    const lesson = JSON.parse(fs.readFileSync(new URL('../docs/stage1-20261201/' + file, import.meta.url)));
    const report = lintLessonScript(lesson);
    assert.equal(report.errors, 0, file);
    assert.equal(report.warnings, 0, file);
    assert.equal(report.lessons[0].openTurns, 2, file);
    const spoken = lesson.steps.filter(step => step.speech).map(step => step.speech.lang);
    assert(spoken.some((lang, index) => index && lang === spoken[index - 1]), file + ' should allow natural consecutive speech');
    for (const step of lesson.steps.filter(step => step.practice?.mode === 'open')) {
      for (const key of step.practice.replyKeys) assert(lesson.replyClips[key]?.speech?.text);
    }
  }
});
