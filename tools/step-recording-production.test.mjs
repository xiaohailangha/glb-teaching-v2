import test from 'node:test';
import assert from 'node:assert/strict';
import {recordingPlan} from './step-recording-production.mjs';
test('all isolated content words are synthesized in a teaching carrier with unchanged Leo speed',()=>{
  for(const word of ['Some.','Please.','Pen.','Water.','thank','you','say','that']){
    const plan=recordingPlan({lang:'en',text:word});
    assert.equal(plan.anchored,true);assert.match(plan.synthesisText,/先听这个词/);
    assert.notEqual(plan.synthesisText,word);assert.equal(plan.config.voice,403008);assert.equal(plan.config.speed,0);
  }
});
test('normal phrases keep their accepted text and short comma edits affect only synthesis',()=>{
  for(const text of ['Here you are.','Thank you.','Say again?'])assert.equal(recordingPlan({lang:'en',text}).synthesisText,text);
  const plan=recordingPlan({lang:'en',text:'A pen, please.',ttsText:'A pen please.'});
  assert.equal(plan.synthesisText,'A pen please.');assert.equal(plan.anchored,false);
  assert.equal(recordingPlan({lang:'zh',text:'先听一遍。'}).synthesisText,'先听一遍。');
  assert.equal(recordingPlan({lang:'en',text:'a'}).anchored,false);
});
