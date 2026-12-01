import test from 'node:test';
import assert from 'node:assert/strict';
import {stepLessonContract} from './step-lesson-contract.mjs';
const clip = text => ({speech:{lang:'en',text},audio:{url:'media/x.mp3',bytes:100,sha256:'a'.repeat(64),duration:1},captionTimeline:[[0,text]],focusTimeline:[],visemes:[{time:0,id:0}]});
const lesson = () => ({schema:'snow-speaks.step-lesson/1',id:'fixture',steps:[{id:'p',practice:{mode:'repeat',target:'Say again?'}}],replays:{say:clip('Say'),target:clip('Say again?')},replyClips:{}});
test('release contract requires complete phrase, not isolated word or Chinese narration', () => {
  const good=lesson(); assert.equal(stepLessonContract(good).passed,true);
  delete good.replays.target;good.steps.unshift({id:'narration',speech:{lang:'zh',text:'再跟我读一遍'}});
  assert(stepLessonContract(good).errors.some(error=>error.code==='COMPLETE_DEMO_REQUIRED'));
});
test('explicit demo must match target and incomplete timing/caption is rejected', () => {
  const bad=lesson();bad.steps[0].practice.demoClipId='say';bad.replays.say.captionTimeline=[[2,'Say\nagain']];
  const codes=stepLessonContract(bad).errors.map(error=>error.code);
  for(const code of ['COMPLETE_DEMO_REQUIRED','TIMELINE_BOUNDS','CAPTION_SINGLE_LINE'])assert(codes.includes(code));
});
test('open practice requires trusted reply and cached feedback', () => {
  const bad=lesson();bad.steps[0].practice={mode:'open',modelAnswers:['Say again?'],requiredMeaning:['repeat'],feedbackKey:'repeat',replyKeys:['reply']};
  const codes=stepLessonContract(bad).errors.map(error=>error.code);assert(codes.includes('OPEN_REPLY_REQUIRED'));assert(codes.includes('OPEN_FEEDBACK_REQUIRED'));
});
test('compiled adjacent duplicate hash is rejected even with different display punctuation',()=>{
 const value=lesson(),a=clip('Say again?'),b=clip('Say again.');
 value.steps=[{id:'first',...a},{id:'second',...b}];
 assert(stepLessonContract(value).errors.some(error=>error.code==='ADJACENT_ENGLISH_REPLAY'));
 value.steps[1].audio.sha256='b'.repeat(64);
 assert.equal(stepLessonContract(value).passed,true);
});
