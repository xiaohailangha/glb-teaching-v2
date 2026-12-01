import {test} from 'node:test';
import assert from 'node:assert/strict';
import {CandidateInputGain,compareInputGain} from './compare-trial-input-gain.mjs';

const tone = rms => Int16Array.from({length:512},(_,i)=>Math.round(
  Math.sin(i*Math.PI*2/64)*rms*Math.SQRT2*32768));

test('offline candidate decays low energy toward unity and keeps peak safety without becoming a speech classifier',()=>{
  const gain=new CandidateInputGain();
  let last;
  for(let i=0;i<40;i++)last=gain.process(tone(.006));
  assert(last.gain>3.9&&last.gain<=4);
  for(let i=0;i<80;i++)last=gain.process(tone(.002));
  assert(last.gain>=1&&last.gain<1.0001);
  const impulse=new Int16Array(512);impulse[0]=32760;
  last=gain.process(impulse);
  assert(last.outputPeak<=.92000001);
  assert(last.pcm[0]>0);
  assert(!('speech'in last)&&!('passed'in last));
});

test('hysteresis avoids amplitude oscillation at the comparison point without deleting quiet samples',()=>{
  const gain=new CandidateInputGain();
  for(let i=0;i<100;i++){
    const input=tone(i%2?.0041:.0039),out=gain.process(input);
    assert.equal(out.gain,1);
    assert.deepEqual(out.pcm,input);
  }
});

test('pinned-fixture comparison remains offline, preserves sample counts and reports the quiet-speech tradeoff',()=>{
  const report=compareInputGain();
  assert.equal(report.pinnedFixtureCount,10);
  assert.equal(report.syntheticCaseCount,4);
  assert.equal(report.productionRuntimeUnchanged,true);
  assert.equal(report.realHumanRecordings,0);
  assert.equal(report.realPhoneAcceptance,false);
  assert.equal(report.sileroAccuracyCompared,false);
  assert.equal(report.aggregate.currentClippedSamples,0);
  assert.equal(report.aggregate.candidateClippedSamples,0);
  assert(report.aggregate.syntheticNoiseRmsChangeDb.current>17);
  assert.equal(report.aggregate.syntheticNoiseRmsChangeDb.candidate,0);
  assert(report.aggregate.quietFixtureOutputChangeDb.some(row=>row.candidateVersusCurrent < -6));
  for(const row of report.cases){
    assert.equal(row.currentMax8.samples,row.candidateMax4.samples);
    assert(row.candidateMax4.gain.maximum<=4);
    assert(row.candidateMax4.outputPeak<=.92004);
    assert(row.candidateMax4.firstNonzeroSamplePreserved);
  }
});
