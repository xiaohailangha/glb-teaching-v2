
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {stepLessonContract} from './step-lesson-contract.mjs';
import {normalizedEnglishTokens} from './step-prosody.mjs';

const root=fileURLToPath(new URL('../',import.meta.url));
const read=relative=>JSON.parse(fs.readFileSync(path.join(root,relative),'utf8'));
const catalog=read('../server/data/guided/published-courses.json');
const design=read('../server/data/guided/design-source.json');
const ids=['U01-01','U02-01','U02-02'];
const sourceFor=id=>'../media/lessons/'+id+'/source/';
const lessons=ids.map(id=>read(sourceFor(id)+'lesson-script.json'));

test('App Git index keeps formal course files in the independent asset library',()=>{
  const courseIds=new Set(catalog.courses.map(course=>course.id));
  const files=execFileSync('git',['ls-files','-z'],{cwd:root,encoding:'utf8'}).split('\0');
  const tracked=files.filter(file=>file.startsWith('docs/formal-v11-pilot/')||
    file.split('/').some(part=>courseIds.has(part.split('.')[0].toUpperCase())));
  assert.deepEqual(tracked,[]);
});

test('formal pilot scripts retain their official designs and pass the archived machine gates',()=>{
  for(const lesson of lessons){
    const catalogEntry=catalog.courses.find(course=>course.id===lesson.id);
    const designEntry=design.lessons.find(course=>course.id===lesson.id);
    const source=sourceFor(lesson.id);
    assert.equal(lesson.title,catalogEntry.title);
    assert.equal(lesson.title,designEntry.title);
    assert.equal(lesson.objective,catalogEntry.goal);
    assert.equal(lesson.schema,'snow-speaks.lesson-script/1');
    assert.deepEqual(stepLessonContract(lesson),{passed:true,errors:[]});
    const report=JSON.parse(execFileSync(process.execPath,['tools/lint-lesson-script.mjs','--course-id',lesson.id,'--json'],{cwd:root,encoding:'utf8'}));
    assert.equal(report.errors,0);
    assert.equal(report.warnings,0);
    assert.deepEqual({...report,source:'source/lesson-script.json'},read(source+'lint-report.json'));
    assert.ok(fs.readFileSync(path.join(root,source,'review.md'),'utf8').trim());
  }
});

test('formal pilot repeat and dialogue routes point to full demos, valid cached replies and hidden model answers',()=>{
  for(const lesson of lessons){
    const opens=lesson.steps.filter(step=>step.practice?.mode==='open');
    assert.equal(opens.length,2);
    for(const {id,board,practice} of opens){
      const model=lesson.replays[practice.demoClipId];
      const context=lesson.replyClips[practice.contextClipId];
      const prompt=lesson.replyClips[practice.promptClipId];
      assert.equal(board.en,'You: "…"',lesson.id+':'+id);
      assert.equal(context.speech.lang,'en');
      assert.equal(prompt.speech.lang,'zh');
      assert.equal(model.speech.text,practice.modelAnswers[0]);
      assert.ok(lesson.feedback.openHints[practice.feedbackKey]);
      for(const answer of practice.modelAnswers){
        assert.ok(![board.en,board.zh,context.speech.text,prompt.speech.text].some(value=>value.includes(answer)),
          lesson.id+':'+id+' exposes '+answer);
      }
    }
    for(const step of lesson.steps.filter(step=>step.practice?.mode==='repeat')){
      const index=lesson.steps.indexOf(step);
      const demo=lesson.steps.slice(0,index).find(candidate=>candidate.id===step.practice.demoClipId);
      assert.equal(step.speech,undefined,'Waiting must be a separate step from Leo’s playback');
      assert.equal(demo.speech.text,step.practice.target);
      assert.deepEqual(normalizedEnglishTokens(step.board.en),normalizedEnglishTokens(step.practice.target));
    }
  }
});


test('pilot conversation handoffs preserve meaningful playback without duplicate steps',()=>{
  const [first,second]=lessons;
  const firstDialogue=first.steps.findIndex(step=>step.id==='s47');
  assert.deepEqual(first.steps.slice(firstDialogue,firstDialogue+3).map(step=>step.id),['s47','s49','s50']);
  assert.equal(first.steps[firstDialogue+1].speech.text,'再换一位。留意她有没有报名字。');

  const repeatRequest=second.steps.findIndex(step=>step.id==='s33');
  const [request,report]=second.steps.slice(repeatRequest,repeatRequest+2);
  assert.equal(report.id,'s37');
  assert.deepEqual(request.practice.replyKeys,[report.practice.leadInReplyClipId]);
  assert.equal(second.replyClips[report.practice.leadInReplyClipId].speech.text,"My name's Pat.");
  assert.ok(second.steps.every(step=>step.speech?.text!=="My name's Pat."));

  const invalid=structuredClone(second);
  invalid.steps[repeatRequest+1].practice.leadInReplyClipId='context_s37';
  assert.ok(stepLessonContract(invalid).errors.some(error=>error.code==='OPEN_LEAD_IN_REPLY'));
  delete invalid.replyClips.reply_s33;
  invalid.steps[repeatRequest+1].practice.leadInReplyClipId='reply_s33';
  assert.ok(stepLessonContract(invalid).errors.some(error=>error.code==='OPEN_LEAD_IN_REPLY'));
});

test('formal pilot marks prior learning and never repeats a taught term in the new-focus list',()=>{
  const taught=new Set();
  const preceding=new Set();
  for(const lesson of lessons){
    const {newFocus,review}=lesson.vocabularyProgression;
    assert.ok(newFocus.length>0);
    assert.equal(Boolean(review.length),preceding.size>0);
    for(const {source,terms} of review){
      assert.ok(preceding.has(source));
      assert.ok(terms.length>0);
    }
    for(const {term,ipa,wordClass,meaning} of newFocus){
      const key=normalizedEnglishTokens(term).join(' ');
      assert.ok(key&&ipa&&wordClass&&meaning);
      assert.ok(!taught.has(key),term+' is repeatedly marked as new');
      taught.add(key);
    }
    preceding.add(lesson.id);
  }
});
