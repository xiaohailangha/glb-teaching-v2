import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {stepLessonContract} from './step-lesson-contract.mjs';
import {validatedTtsText} from './step-prosody.mjs';
import {openDialogueErrors} from './open-dialogue-contract.mjs';

export const policy = Object.freeze({
  chineseWarning: 20, chineseError: 26, chineseAverageMax: 13.5, repeatInviteMax: 20,
  englishToChineseMin: 0.8, englishToChineseMax: 1.25, focusCoverageMin: 0.6,
});
const words = text => (String(text ?? '').match(/[a-z]+(?:['’][a-z]+)?/gi) ?? [])
  .map(word => word.toLowerCase().replaceAll('’', "'"));
const hanCount = text => (text.match(/\p{Script=Han}/gu) ?? []).length;
const hasText = value => typeof value === 'string' && value.trim().length > 0;
const forbiddenCopy = /做得好|太棒了|你真棒|你太厉害|学得真好|轻松掌握|高效学习|沉浸式|解锁|点击这里|教学目标|学习目标|课程说明|场景说明|可以这样说/;
export const positions = new Set(['名词', '形容词', '动词', '副词', '介词', '连词', '代词', '冠词', '数词', '助动词', '情态动词', '感叹词', '限定词', '不定式标记', '缩约形式', '所有格']);

const repeatAction = '(?:跟读|读|念|说|问)';
const repeatOnce = '(?:一遍|一下|一句|一声|一次)';
const repeatInviteAction = `(?:(?:跟着我?|跟我|自己)?(?:轻轻|慢慢)?${repeatAction}${repeatOnce}?|说说|试试(?:看)?)`;
const repeatInvite = new RegExp('^(?:(?:现在|接着|然后|这回|这次|听完后?|请|再|先)\\s*)*(' +
  `(?:轮到|该)你(?:来)?${repeatInviteAction}?|你(?:也)?(?:来)?${repeatInviteAction}|` +
  `(?:跟着我?|跟我|自己)(?:轻轻|慢慢)?${repeatAction}${repeatOnce}|试试(?:看)?` +
  ')[了吧呀啊啦]?$', 'u');
const keepListening = /^(?:这次|先|暂时|你|现在)*(?:听(?:一遍|听)?就好|(?:不用|不要|别|只听不用)(?:开口|(?:跟我|跟着)?(?:跟读|读|说|念|问)))/u;

function repeatInviteSignal(text) {
  for (const clause of text.split(/[，。！？、：；,.!?;:]/u).reverse()) {
    const phrase = clause.trim();
    if (keepListening.test(phrase)) return null;
    const signal = repeatInvite.exec(phrase);
    if (signal) return signal[1];
  }
  return null;
}

function repeatGuide(steps, index, step) {
  let guide = steps[index - 1];
  if (guide?.stage === step.stage && !guide?.practice && guide?.speech?.lang === 'en' &&
      words(guide.speech.text).join(' ') === words(step.practice.target).join(' ')) {
    guide = steps[index - 2];
  }
  return guide?.stage === step.stage && !guide?.practice && guide?.speech?.lang === 'zh' ? guide : null;
}

function containsPhrase(board, phrase, occurrence = 0) {
  const source = words(board), target = words(phrase);
  if (!target.length || !Number.isInteger(occurrence) || occurrence < 0) return false;
  let matches = 0;
  for (let i = 0; i <= source.length - target.length; i++) {
    if (target.every((word, j) => word === source[i + j]) && matches++ === occurrence) return true;
  }
  return false;
}

function normalize(input) {
  if (['snow-speaks.lesson-script/1', 'snow-speaks.step-lesson/1'].includes(input.schema) && Array.isArray(input.steps)) {
    return [{id: input.id, title: input.title, legacy: false, steps: input.steps}];
  }
  if (Array.isArray(input.lessons)) {
    return input.lessons.map(lesson => ({
      id: lesson.id, title: lesson.title, legacy: true,
      steps: (lesson.sections ?? []).flatMap((section, sectionIndex) =>
        (section.cues ?? []).map((cue, cueIndex) => ({
          id: 'section-' + (sectionIndex + 1) + '/cue-' + (cueIndex + 1),
          speech: {lang: cue.lang, text: cue.text}, board: cue.board,
          highlight: cue.highlight, focusTimeline: cue.focusTimeline,
          practice: cue.practice, sourceStart: cue.start,
        }))),
    }));
  }
  throw new Error('Expected snow-speaks.lesson-script/1 steps or an existing lessons/sections/cues package');
}

export function lintLessonScript(input) {
  const issues = [];
  const add = (severity, code, lesson, step, message, extra = {}) =>
    issues.push({severity, code, lesson, step: step?.id ?? null,
      ...(Number.isFinite(step?.sourceStart) ? {sourceStart: step.sourceStart} : {}), message, ...extra});
  const lessons = normalize(input);
  if (input.schema === 'snow-speaks.step-lesson/1') {
    for (const error of stepLessonContract(input).errors) {
      add('error', error.code, input.id, {id: error.stepId}, 'Released lesson contract is incomplete');
    }
  }
  if (!lessons.length) throw new Error('At least one lesson is required');
  const metrics = lessons.map(lesson => {
    const {steps, legacy} = lesson;
    if (!hasText(lesson.id)) add('error', 'LESSON_ID', lesson.id, null, 'Lesson ID is required');
    if (!steps.length) add('error', 'EMPTY_LESSON', lesson.id, null, 'Lesson has no steps');
    const ids = new Set();
    let chinese = 0, english = 0, totalHan = 0, maxHan = 0, focused = 0, spoken = 0, openTurns = 0;
    let run = 0, lastLang = '', longestRun = 0;
    let previousStep = null;
    const repeatSignals = [];
    for (const [index, step] of steps.entries()) {
      if (!legacy && previousStep?.speech?.lang === 'en' && step.speech?.lang === 'en') {
        const previousHash = previousStep.audio?.sha256, hash = step.audio?.sha256;
        if (previousHash && hash ? previousHash === hash : words(previousStep.speech.text).join(' ') === words(step.speech.text).join(' ')) {
          add('error', 'ADJACENT_ENGLISH_REPLAY', lesson.id, step, 'Adjacent English demonstrations must not replay the same recording; insert a meaningful teaching cue.');
        }
      }
      previousStep = step;
      if (!hasText(step.id) || ids.has(step.id)) add('error', 'STEP_ID', lesson.id, step, 'Step ID must be present and unique');
      ids.add(step.id);
      const speech = step.speech;
      if (speech) {
        if (speech.ttsText !== undefined) {
          try { validatedTtsText(speech); }
          catch (error) { add('error', 'TTS_TEXT_POLICY', lesson.id, step, error.message); }
        }
        const value = speech.text;
        if (!hasText(value)) add('error', 'EMPTY_SPEECH', lesson.id, step, 'Speech text is required');
        else {
          spoken++;
          if (!['zh', 'en'].includes(speech.lang)) add('error', 'SPEECH_LANGUAGE', lesson.id, step, 'Speech language must be zh or en');
          run = lastLang === speech.lang ? run + 1 : 1;
          lastLang = speech.lang;
          longestRun = Math.max(longestRun, run);
          if (speech.lang === 'zh') {
            chinese++;
            const count = hanCount(value);
            totalHan += count;
            maxHan = Math.max(maxHan, count);
            if (!count) add('error', 'CHINESE_EMPTY', lesson.id, step, 'Chinese speech must contain Chinese characters');
            if (count > policy.chineseError) add('error', 'CHINESE_LENGTH', lesson.id, step, 'Chinese segment has ' + count + ' characters, limit is ' + policy.chineseError, {text: value});
            else if (count > policy.chineseWarning) add('warning', 'CHINESE_LENGTH', lesson.id, step, 'Chinese segment has ' + count + ' characters, target is at most ' + policy.chineseWarning, {text: value});
            if (/[a-z]/i.test(value)) add('error', 'MIXED_SPEECH', lesson.id, step, 'Chinese speech contains English letters', {text: value});
          } else if (speech.lang === 'en') {
            english++;
            if (hanCount(value)) add('error', 'MIXED_SPEECH', lesson.id, step, 'English speech contains Chinese characters', {text: value});
            if (!words(value).length) add('error', 'ENGLISH_EMPTY', lesson.id, step, 'English speech must contain English words');
          }
        }
      } else if (!legacy && !step.practice) {
        add('error', 'EMPTY_STEP', lesson.id, step, 'Step requires speech or practice');
      }
      const board = step.board;
      if (step.practice?.mode !== 'open' && (!board || !hasText(board.en) || hanCount(board.en) || !words(board.en).length)) {
        add('error', 'BOARD_ENGLISH', lesson.id, step, 'Main board must contain readable English');
      }
      if (board && (board.picture || board.image || board.imageUrl)) add('error', 'BOARD_IMAGE', lesson.id, step, 'Teaching images are forbidden');
      if (!legacy && board) {
        const allowedBoard = step.practice?.mode === 'open' ? ['en','zh','context'] : ['en','zh','ipa','pos'];
        const unknown = Object.keys(board).filter(key => !allowedBoard.includes(key));
        if (unknown.length) add('error', 'BOARD_FIELDS', lesson.id, step, 'Unexpected board fields', {fields: unknown});
        if (board.pos && !positions.has(board.pos)) add('error', 'WORD_CLASS', lesson.id, step, 'Use a standard word-class label');
      }
      for (const value of [board?.en, board?.zh, speech?.text]) {
        if (typeof value === 'string' && forbiddenCopy.test(value)) add('error', 'EXTRA_COPY', lesson.id, step, 'Promotional or instructional filler found', {text: value});
      }
      const focus = typeof step.highlight === 'string'
        ? (step.highlight ? [{phrase: step.highlight, occurrence: 0}] : [])
        : step.highlight ? [step.highlight] : [];
      const timeline = step.focusTimeline ?? [];
      if (!Array.isArray(timeline)) add('error', 'FOCUS_TIMELINE', lesson.id, step, 'Focus timeline must be an array');
      else {
        let previous = -1;
        for (const entry of timeline) {
          if (!Array.isArray(entry) || !Number.isFinite(entry[0]) || entry[0] < 0 || entry[0] <= previous) {
            add('error', 'FOCUS_TIME', lesson.id, step, 'Focus times must increase from zero');
            continue;
          }
          previous = entry[0];
          if (entry[1]) focus.push({phrase: entry[1], occurrence: entry[2] ?? 0});
        }
      }
      for (const entry of focus) {
        if (!hasText(entry.phrase) || !containsPhrase(board?.en ?? '', entry.phrase, entry.occurrence ?? 0)) {
          add('error', 'FOCUS_TARGET', lesson.id, step, 'Highlighted phrase or occurrence is absent from the board', {focus: entry});
        }
      }
      if (speech && hasText(speech.text) && focus.length) focused++;
      if (!legacy && speech?.lang === 'en' && board &&
          containsPhrase(board.en ?? '', speech.text ?? '') && !focus.length) {
        add('error', 'MODEL_WITHOUT_FOCUS', lesson.id, step, 'English board demonstration requires a focus target');
      }
      if (step.practice) {
        if (!['repeat', 'open'].includes(step.practice.mode)) add('error', 'PRACTICE_MODE', lesson.id, step, 'Practice mode must be repeat or open');
        if (step.practice.mode === 'open') {
          openTurns++;
          if (!legacy) for(const code of openDialogueErrors(step,input)) add('error',code,lesson.id,step,'Open dialogue requires an English response slot, Chinese task and cached spoken context/prompt.');
          if (!legacy && (!hasText(step.practice.taskIntent) || !Array.isArray(step.practice.modelAnswers) ||
              !step.practice.modelAnswers.length || step.practice.modelAnswers.some(answer => !hasText(answer) || hanCount(answer)))) {
            add('error', 'OPEN_TASK', lesson.id, step, 'Open turn needs an intent and English model answers');
          }
        }
        if (!legacy && step.practice.mode === 'repeat') {
          if (!hasText(step.practice.target) || hanCount(step.practice.target)) {
            add('error', 'REPEAT_TARGET', lesson.id, step, 'Repeat target must be English');
          }
          const guide = repeatGuide(steps, index, step);
          const cue = guide?.speech.text;
          const signal = hasText(cue) && repeatInviteSignal(cue);
          if (!signal) {
            add('error', 'REPEAT_INVITE_REQUIRED', lesson.id, step,
              'Repeat needs a spoken Chinese invitation to speak in the same stage, immediately before the answer window or its English demonstration.',
              {guideStep: guide?.id ?? null});
          } else {
            repeatSignals.push(signal);
          }
          if (hasText(cue) && hanCount(cue) > policy.repeatInviteMax) {
            add('error', 'REPEAT_INVITE_LENGTH', lesson.id, guide,
              'Chinese repeat guidance may use at most ' + policy.repeatInviteMax + ' Chinese characters.',
              {repeatStep: step.id});
          }
        }
        if (!legacy && step.practice.mode === 'open' && step.practice.modelAnswers?.some(answer =>
          words(answer).join(' ') === words(board?.en ?? '').join(' '))) {
          add('error', 'ANSWER_VISIBLE', lesson.id, step, 'Open-turn model answer is already visible on the board');
        }
      }
    }
    const average = chinese ? totalHan / chinese : 0;
    const ratio = chinese ? english / chinese : 0;
    const coverage = spoken ? focused / spoken : 0;
    if (!chinese || !english) add('error', 'LANGUAGE_BALANCE', lesson.id, null, 'Both Chinese and English speech are required');
    else if (ratio < policy.englishToChineseMin || ratio > policy.englishToChineseMax) add('error', 'LANGUAGE_BALANCE', lesson.id, null, 'English/Chinese segment ratio must be between 0.8 and 1.25');
    if (average > policy.chineseAverageMax) add('error', 'CHINESE_AVERAGE', lesson.id, null, 'Average Chinese length ' + average.toFixed(2) + ' exceeds ' + policy.chineseAverageMax);
    if (coverage < policy.focusCoverageMin) add('error', 'FOCUS_COVERAGE', lesson.id, null, 'Focus coverage ' + (coverage * 100).toFixed(2) + '% is below 60%');
    if (longestRun > 4) add('warning', 'LANGUAGE_RUN', lesson.id, null, 'Found ' + longestRun + ' consecutive segments in one language');
    if (!legacy && (openTurns < 1 || openTurns > 2)) add('error', 'OPEN_TURN_COUNT', lesson.id, null, 'New lesson requires one or two open dialogue turns');
    if (repeatSignals.length > 1 && new Set(repeatSignals).size === 1) {
      add('error', 'REPEAT_INVITE_VARIETY', lesson.id, null, 'Vary the spoken invitation across the lesson\'s repeat turns.');
    }
    if (!legacy) {
      const stages = steps.map(step => step.stage);
      let previous = -1;
      for (const stage of ['word', 'chunk', 'sentence', 'dialogue']) {
        const index = stages.indexOf(stage);
        if (index <= previous) add('error', 'SCAFFOLD_SEQUENCE', lesson.id, null, 'Required order is word, chunk, sentence, dialogue');
        previous = index;
      }
      if (steps.some(step => !['word', 'chunk', 'sentence', 'dialogue', 'closing'].includes(step.stage))) add('error', 'STAGE', lesson.id, null, 'Step stage is required');
    }
    return {id: lesson.id, title: lesson.title, format: legacy ? 'legacy-cues' : 'step-script',
      steps: steps.length, speechSegments: spoken, chineseSegments: chinese, englishSegments: english,
      chineseAverage: Number(average.toFixed(4)), chineseMax: maxHan, englishChineseRatio: Number(ratio.toFixed(4)),
      focusedSegments: focused, focusCoverage: Number(coverage.toFixed(4)), openTurns};
  });
  const errors = issues.filter(issue => issue.severity === 'error').length;
  const warnings = issues.filter(issue => issue.severity === 'warning').length;
  return {schema: 'snow-speaks.lesson-lint/1', policy, passed: errors === 0, errors, warnings, lessons: metrics,
    manualReviewRequired: true,
    manualReview: ['Confirm that the task works through speech without imagined pictures or spatial memory.',
      'Confirm that every board, meaning and focus serves the current spoken teaching.',
      'Confirm by ear that every repeat cue hands the turn over clearly and varies naturally.',
      'Confirm actual pacing, word onsets, continuous playback and naturalness after audio exists.'],
    issues};
}

function main(args) {
  let file, courseId, output, json = false;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--json') json = true;
    else if (args[i] === '--report') {
      output = args[++i];
      if (!output || output.startsWith('--')) throw new Error('--report requires a filename');
    } else if (args[i] === '--course-id') {
      if (courseId) throw new Error('Only one --course-id is allowed');
      courseId = args[++i];
      if (!/^[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+$/.test(courseId??'')) throw new Error('Invalid formal course ID');
    } else if (args[i].startsWith('--') || file) throw new Error('Unknown argument ' + args[i]);
    else file = args[i];
  }
  if(courseId){
    if(file)throw new Error('Use --course-id or an explicit script path');
    const media=fileURLToPath(new URL('../../media/lessons/',import.meta.url));
    file=path.join(media,courseId,'source','lesson-script.json');
  }
  if (!file) throw new Error('Usage: node tools/lint-lesson-script.mjs <script.json> | --course-id <ID> [--json] [--report output.json]');
  const input = JSON.parse(fs.readFileSync(path.resolve(file), 'utf8').replace(/^\uFEFF/, ''));
  if(courseId&&input.id!==courseId)throw new Error('Canonical script does not match the requested course ID');
  const report = {...lintLessonScript(input), source: path.resolve(file)};
  if (output) fs.writeFileSync(path.resolve(output), JSON.stringify(report, null, 2) + '\n');
  if (json) console.log(JSON.stringify(report, null, 2));
  else {
    console.log((report.passed ? 'PASS ' : 'FAIL ') + file + ' | ' + report.errors + ' errors, ' + report.warnings + ' warnings');
    for (const lesson of report.lessons) console.log(lesson.id + ' | zh avg ' + lesson.chineseAverage + ', max ' + lesson.chineseMax +
      ' | en/zh ' + lesson.englishChineseRatio + ' | focus ' + (lesson.focusCoverage * 100).toFixed(2) + '% | open ' + lesson.openTurns);
    for (const issue of report.issues) console.log(issue.severity.toUpperCase() + ' ' + issue.lesson + ' ' + (issue.step ?? '-') + ' ' + issue.code + ' ' + issue.message);
  }
  process.exitCode = report.passed ? 0 : 1;
}
if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try { main(process.argv.slice(2)); }
  catch (error) { console.error(error.message); process.exitCode = 2; }
}
