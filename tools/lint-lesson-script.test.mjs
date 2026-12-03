import assert from 'node:assert/strict';
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
import {test} from 'node:test';
import {lintLessonScript, positions} from './lint-lesson-script.mjs';

const frozenSample = JSON.parse(fs.readFileSync(new URL('../docs/stage1-20261201/sample-lesson.json', import.meta.url)));
const sample = structuredClone(frozenSample);
const repeatCues = new Map([
  ['s05', '这是笔。你也说一遍。'],
  ['s18', '前面轻一点。你来跟读一下。'],
  ['s26', '中间稍停。跟我读一遍。'],
]);
for (const step of sample.steps) if (repeatCues.has(step.id)) step.speech.text = repeatCues.get(step.id);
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

test('repeat cues recognize varied learner invitations before or after the English demo', () => {
  for (const text of ['跟我读一遍。', '你也来试试。', '轮到你读一遍。', '试试看。', '你来跟读一下。',
    '先听一遍，听完再跟我读一遍。', '听一遍，再自己说一遍。', '这次先跟我读一遍。',
    '对方重说了。现在你来说一句，向他道谢。']) {
    const report = check(draft => { draft.steps.find(step => step.id === 's05').speech.text = text; });
    assert.equal(has(report, 'REPEAT_INVITE_REQUIRED'), false, text);
  }
  const report = check(draft => {
    const guide = draft.steps.findIndex(step => step.id === 's05');
    [draft.steps[guide], draft.steps[guide + 1]] = [draft.steps[guide + 1], draft.steps[guide]];
  });
  assert.equal(has(report, 'REPEAT_INVITE_REQUIRED'), false);
});

test('repeat blocks missing speech, just-listen wording and misleading invitations', () => {
  for (const text of ['先听一遍。', '听听看。', '结尾轻轻带出来。', '不用跟我读一遍，先听。',
    '跟我读一遍。先别开口。', '你读过这一句吗？']) {
    const report = check(draft => { draft.steps.find(step => step.id === 's05').speech.text = text; });
    assert(report.issues.some(issue => issue.code === 'REPEAT_INVITE_REQUIRED' && issue.step === 's06' && issue.guideStep === 's05'), text);
  }
  for (const change of [
    draft => { draft.steps = draft.steps.filter(step => step.id !== 's05'); },
    draft => { draft.steps.find(step => step.id === 's05').stage = 'sentence'; },
    draft => { draft.steps.find(step => step.id === 's04').speech.text = 'Pencil.'; },
  ]) {
    assert(check(change).issues.some(issue => issue.code === 'REPEAT_INVITE_REQUIRED' && issue.step === 's06' && issue.guideStep === null));
  }
});

test('repeat invitations have a hard 20-Han limit and a course must vary phrasing', () => {
  const cue = count => draft => {
    draft.steps.find(step => step.id === 's05').speech.text = '字'.repeat(count) + '。跟我读一遍。';
  };
  assert.equal(has(check(cue(15)), 'REPEAT_INVITE_LENGTH'), false);
  assert(check(cue(16)).issues.some(issue => issue.code === 'REPEAT_INVITE_LENGTH' && issue.step === 's05' && issue.repeatStep === 's06'));
  const report = check(draft => {
    for (const step of draft.steps.filter(step => ['s05', 's14', 's18', 's26', 's36'].includes(step.id))) {
      step.speech.text = '先听一遍，然后你也来试试。';
    }
  });
  assert(has(report, 'REPEAT_INVITE_VARIETY'));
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
test('CLI applies the new repeat gate to old Step scripts and preserves legacy lint behavior', () => {
  const run = file => spawnSync(process.execPath, ['tools/lint-lesson-script.mjs', file, '--json'], {
    cwd: new URL('../', import.meta.url), encoding: 'utf8',
  });
  const draft = run('docs/stage1-20261201/sample-lesson.json');
  assert.equal(draft.status, 1);
  assert(has(JSON.parse(draft.stdout), 'REPEAT_INVITE_REQUIRED'));
  const baseline = run('scene-preview/assets/guided/first-three.json');
  assert.equal(baseline.status, 1);
  const report = JSON.parse(baseline.stdout);
  assert.equal(report.lessons.length, 3);
  assert.equal(has(report, 'CHINESE_LENGTH'), true);
  assert.equal(has(report, 'CHINESE_AVERAGE'), false);
  assert.equal(has(report, 'REPEAT_INVITE_REQUIRED'), false);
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

test('frozen stage-two source scripts retain their open turns and identify missing current invitations', () => {
  for (const file of ['sample-lesson.json', 'sample-order-water.json', 'sample-ask-repeat.json']) {
    const lesson = JSON.parse(fs.readFileSync(new URL('../docs/stage1-20261201/' + file, import.meta.url)));
    const report = lintLessonScript(lesson);
    assert(report.errors > 0, file);
    assert(report.issues.every(issue => issue.code === 'REPEAT_INVITE_REQUIRED'), file);
    assert.equal(report.warnings, 0, file);
    assert.equal(report.lessons[0].openTurns, 2, file);
    const spoken = lesson.steps.filter(step => step.speech).map(step => step.speech.lang);
    assert(spoken.some((lang, index) => index && lang === spoken[index - 1]), file + ' should allow natural consecutive speech');
    for (const step of lesson.steps.filter(step => step.practice?.mode === 'open')) {
      for (const key of step.practice.replyKeys) assert(lesson.replyClips[key]?.speech?.text);
    }
  }
});
