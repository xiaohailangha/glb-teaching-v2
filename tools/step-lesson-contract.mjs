const normalized = text => String(text ?? '').toLowerCase().replaceAll('’', "'").match(/[a-z]+(?:'[a-z]+)?/g)?.join(' ') ?? '';
import {openDialogueErrors} from './open-dialogue-contract.mjs';
const hasText = text => typeof text === 'string' && text.trim().length > 0;

// The same released JSON is installed as the trial server's registry. Neither
// client payloads nor a preceding Chinese narration supply a missing demo.
export function stepLessonContract(lesson, {sharedFeedback=false}={}) {
  const errors = [], compiled = lesson.schema === 'snow-speaks.step-lesson/1';
  const steps = lesson.steps ?? [], byId = new Map(steps.map(step => [step.id, step]));
  for(let i=1;i<steps.length;i++){
    const previous=steps[i-1],current=steps[i];
    if(previous.speech?.lang==='en'&&current.speech?.lang==='en'&&previous.audio?.sha256&&previous.audio.sha256===current.audio?.sha256){
      errors.push({stepId:current.id,code:'ADJACENT_ENGLISH_REPLAY'});
    }
  }
  const playable = clip => clip?.speech?.lang === 'en' && hasText(clip.speech.text) &&
    (!compiled || (clip.audio?.bytes > 0 && /^[a-f0-9]{64}$/.test(clip.audio.sha256 ?? '') &&
      hasText(clip.audio.url) && clip.audio.duration > 0));
  const full = (practice, target) => {
    if (practice.demoClipId) {
      const clip = byId.get(practice.demoClipId) ?? lesson.replays?.[practice.demoClipId];
      return playable(clip) && normalized(clip.speech.text) === normalized(target);
    }
    if (compiled) return Object.values(lesson.replays ?? {}).some(clip => playable(clip) && normalized(clip.speech.text) === normalized(target));
    return steps.some(clip => playable(clip) && normalized(clip.speech.text) === normalized(target));
  };
  for (const step of steps) {
    const task = step.practice;
    if (!task) continue;
    const fail = code => errors.push({stepId: step.id, code});
    if (!['repeat', 'open'].includes(task.mode)) { fail('PRACTICE_MODE'); continue; }
    const target = task.mode === 'repeat' ? task.target : task.modelAnswers?.[0];
    if (!hasText(target) || !full(task, target)) fail('COMPLETE_DEMO_REQUIRED');
    if (task.mode === 'open') {
      for(const code of openDialogueErrors(step,lesson)) fail(code);
      if (!Array.isArray(task.requiredMeaning) || !task.requiredMeaning.length) fail('OPEN_MEANING_REQUIRED');
      if (!Array.isArray(task.replyKeys) || !task.replyKeys.length || task.replyKeys.some(key => !lesson.replyClips?.[key])) fail('OPEN_REPLY_REQUIRED');
      if (!sharedFeedback && (!hasText(task.feedbackKey) || (compiled && !lesson.feedback?.openHints?.[task.feedbackKey]))) fail('OPEN_FEEDBACK_REQUIRED');
    }
  }
  if (compiled) {
    for (const [id, clip] of [...steps.map(step => [step.id, step]), ...Object.entries(lesson.replays ?? {}), ...Object.entries(lesson.replyClips ?? {})]) {
      if (!clip.speech) continue;
      const duration = clip.audio?.duration;
      if (!(duration > 0) || !clip.audio?.sha256) { errors.push({stepId: id, code: 'AUDIO_REQUIRED'}); continue; }
      for (const [kind, rows] of Object.entries({caption: clip.captionTimeline, focus: clip.focusTimeline, viseme: clip.visemes})) {
        if (!Array.isArray(rows)) { errors.push({stepId: id, code: 'TIMELINE_REQUIRED', kind}); continue; }
        let last = -1;
        for (const row of rows) {
          const time = kind === 'viseme' ? row.time : row[0];
          if (!Number.isFinite(time) || time < 0 || time < last || time > duration + .001) errors.push({stepId: id, code: 'TIMELINE_BOUNDS', kind});
          last = time;
        }
      }
      if (clip.captionTimeline?.some(row => /[\r\n]/.test(row[1]))) errors.push({stepId: id, code: 'CAPTION_SINGLE_LINE'});
    }
  }
  return {passed: !errors.length, errors};
}
