import test from 'node:test';
import assert from 'node:assert/strict';
import {validatedTtsText,prosodyQa,extractAnchoredWordPcm,extractAnchoredUtterancePcm,findTeachingCarrierValley,hasExactMp3Length,verifyAnchorPcmBounds} from './step-prosody.mjs';
const row=(word,from,to)=>({Word:word,MatchTag:0,MemBeginTime:from*1000,MemEndTime:to*1000,PhoneInfos:[{Phone:'p',MemBeginTime:from*1000,MemEndTime:to*1000}]});
test('approved TTS text removes only short-utterance commas and preserves exact tokens/punctuation',()=>{
  assert.equal(validatedTtsText({lang:'en',text:'A pen, please.',ttsText:'A pen please.'}),'A pen please.');
  for(const ttsText of ['A pencil please.','A pen please!','A pen ... please.','a pen please.'])assert.throws(()=>validatedTtsText({lang:'en',text:'A pen, please.',ttsText}));
  assert.throws(()=>validatedTtsText({lang:'zh',text:'听这个词。',ttsText:'听一下这个词。'}));
});
test('actual phone span rejects drawn-out mono and disyllables, not padded MP3 duration',()=>{
  assert.equal(prosodyQa('Some.',{Words:[row('some',.2,.7)]}).passed,true);
  assert.equal(prosodyQa('Some.',{Words:[row('some',.2,1.44)]}).passed,false);
  assert.equal(prosodyQa('Water.',{Words:[row('water',.2,.9)]}).passed,true);
  assert.equal(prosodyQa('Water.',{Words:[row('water',.2,1.26)]}).passed,false);
  assert.equal(prosodyQa('a',{Words:[row('a',.05,.14)]},{weakArticle:true}).passed,true);
  assert.throws(()=>prosodyQa('pen',{Words:[row('pen',.1,.2)]},{weakArticle:true}));
});
test('short phrase gaps have strict 180ms limit with only initial Sorry exception',()=>{
  assert.equal(prosodyQa('Pen, please.',{Words:[row('pen',0,.4),row('please',.58,.98)]}).passed,true);
  assert.equal(prosodyQa('Pen, please.',{Words:[row('pen',0,.4),row('please',.9,1.3)]}).passed,false);
  assert.equal(prosodyQa('Sorry, say that again?',{Words:[row('sorry',0,.5),row('say',.72,1),row('that',1.1,1.3),row('again',1.4,1.9)]}).passed,true);
});
test('a dry multi-sentence reply preserves its natural pause while within-sentence gaps stay strict',()=>{
  const alignment={Words:[row('hi',0,.31),row("i'm",.79,1.05),row('amy',1.15,1.50)]};
  assert.equal(prosodyQa("Hi! I'm Amy.",alignment).passed,true);
  assert.equal(prosodyQa("Hi, I'm Amy.",alignment).passed,false);
  assert.equal(prosodyQa("Hi! I'm Amy.",{Words:[row('hi',0,.31),row("i'm",.84,1.05),row('amy',1.15,1.50)]}).passed,false);
  assert.equal(prosodyQa("Hi! I'm Amy.",{Words:[row('hi',0,.31),row("i'm",.79,1.05),row('amy',1.24,1.50)]}).passed,false);
});
test('additional isolated words derive syllables from real vowel phones when no reviewed count exists',()=>{
  const word=row('bev',.1,.45);
  word.PhoneInfos=[{Phone:'b',MemBeginTime:100,MemEndTime:160},
    {Phone:'EH1',MemBeginTime:160,MemEndTime:380},{Phone:'v',MemBeginTime:380,MemEndTime:450}];
  const result=prosodyQa('Bev.',{Words:[word]});
  assert.equal(result.syllables,1);
  assert(result.passed);
});
function sound(pcm,from,to){for(let i=Math.round(from*16000);i<Math.round(to*16000);i++)pcm.writeInt16LE(Math.round(1800*Math.sin(i/5)),i*2);}
test('a late bilingual SOE carrier label cannot cut off an isolated word onset',()=>{
  const pcm=Buffer.alloc(2*16000*2);
  sound(pcm,.3,.9);
  sound(pcm,1.22,1.69);
  const biling={Words:[row('听',.5,1.32),row('yes',1.39,1.75)]};
  const valley=findTeachingCarrierValley(pcm,biling,'Yes.');
  assert(valley.fromSample>=.899*16000&&valley.fromSample<=.901*16000);
  assert(valley.toSample>=1.219*16000&&valley.toSample<=1.221*16000);
  assert.equal(valley.carrierPhoneEnd,1.32);
  const offset=(valley.toSample-1040)/16000;
  const result=extractAnchoredUtterancePcm({pcm,alignment:{Words:[row('yes',.07,.53)]},
    target:'Yes.',carrierEndSeconds:valley.fromSample/16000,alignmentOffsetSeconds:offset,carrierValley:valley});
  assert(result.fromSample<Math.round(1.22*16000));
  assert(result.toSample>Math.round(1.69*16000));
  assert(hasExactMp3Length((result.toSample-result.fromSample)));
  assert.deepEqual(result.pcm,pcm.subarray(result.fromSample*2,result.toSample*2));
  assert(!hasExactMp3Length(36874));
  assert(hasExactMp3Length(36911));
});
test('anchored extraction preserves unchanged PCM and complete target with 50ms silent margins',()=>{
  const pcm=Buffer.alloc(2*16000*2);sound(pcm,.1,.4);sound(pcm,1,1.4);
  const result=extractAnchoredWordPcm({pcm,alignment:{Words:[row('word',.1,.4),row('some',1,1.4)]},target:'Some.'});
  assert.equal(result.fromSample,15200);assert.equal(result.toSample,23200);
  assert.deepEqual(result.pcm,pcm.subarray(15200*2,23200*2));
  assert.equal(result.proof.leadingMarginMs,50.00000000000004);
  assert.equal(result.proof.losslessPcmSlice,true);assert.equal(prosodyQa('Some.',result.alignment).passed,true);
});
test('anchored phrase extraction keeps every word, repeated token and internal connected sample',()=>{
  const pcm=Buffer.alloc(2*16000*2);
  sound(pcm,.1,.4);
  sound(pcm,1,1.7);
  const Words=[row('go',.5,.72),row('go_2',.72,.95),row('now',.95,1.2)];
  const plan={pcm,alignment:{Words},target:'Go, go now!',carrierEndSeconds:.4,alignmentOffsetSeconds:.5};
  const result=extractAnchoredUtterancePcm(plan);
  assert.deepEqual(result.alignment.Words.map(word=>word.Word),['go','go_2','now']);
  assert.deepEqual(result.alignment.Words.map(word=>word.MemBeginTime),[50,270,500]);
  assert.deepEqual(result.pcm,pcm.subarray(15200*2,28000*2));
  assert(prosodyQa(plan.target,result.alignment).passed);
  assert.deepEqual(verifyAnchorPcmBounds(pcm,result.proof),{leadingPeak:0,trailingPeak:0});
  assert.throws(()=>extractAnchoredUtterancePcm({...plan,target:'Go now!'}),/exactly the isolated utterance/);
  assert.throws(()=>extractAnchoredUtterancePcm({...plan,target:'Go now go!'}),/complete target/);
});
test('late SOE fricative onset uses earlier natural silence valley without falsifying phone timestamps',()=>{
  const pcm=Buffer.alloc(3*16000*2);sound(pcm,.1,1.78);sound(pcm,1.98,2.57);
  const alignment={Words:[row('some',.17,.67)]}; // EN rough crop begins1.90s; SOE starts2.07s.
  const result=extractAnchoredWordPcm({pcm,alignment,target:'Some.',carrierEndSeconds:1.78,alignmentOffsetSeconds:1.9});
  assert(result.fromSample<1.98*16000);assert(result.proof.acousticTargetStart<2.0);
  assert.equal(result.proof.firstTargetStart,2.07);
  assert(result.proof.leadingMarginMs>=40&&result.proof.leadingMarginMs<=60);
  assert.deepEqual(result.pcm,pcm.subarray(result.fromSample*2,result.toSample*2));
});
test('a voiced carrier/word junction cannot be disguised as a lossless silence split',()=>{
  const pcm=Buffer.alloc(2*16000*2);sound(pcm,.1,1.4);
  assert.throws(()=>extractAnchoredWordPcm({pcm,alignment:{Words:[row('word',.1,.8),row('some',1,1.4)]},target:'Some.'}));
});
test('a genuine 53 ms file tail retains the complete sound without requiring invented padding',()=>{
  const pcm=Buffer.alloc(Math.round(1.453*16000)*2);sound(pcm,.1,.4);sound(pcm,1,1.4);
  const result=extractAnchoredWordPcm({pcm,alignment:{Words:[row('word',.1,.4),row('thank',1,1.37)]},target:'Thank.'});
  assert(result.proof.trailingMarginMs>=40&&result.proof.trailingMarginMs<=60);
  assert(result.toSample>1.44*16000);assert(result.toSample<=pcm.length/2);
  assert.deepEqual(result.pcm,pcm.subarray(result.fromSample*2,result.toSample*2));
});
test('early stop-closure SOE may remove only pure zero and preserves even tiny first sound samples',()=>{
  const pcm=Buffer.alloc(3*16000*2);sound(pcm,.1,1.5);sound(pcm,1.8,2.15);
  for(let at=1.756*16000;at<1.8*16000;at++)pcm.writeInt16LE(7,Math.floor(at)*2);
  const target=row('please',1.685,2.15);target.PhoneInfos=[{Phone:'p',MemBeginTime:1685,MemEndTime:1895},{Phone:'l',MemBeginTime:1895,MemEndTime:2150}];
  const result=extractAnchoredWordPcm({pcm,alignment:{Words:[target]},target:'Please.',carrierEndSeconds:1.61});
  assert.equal(result.proof.boundaryBasis,'silent-stop-closure-with-unchanged-SOE');
  assert(result.fromSample<1.756*16000&&result.fromSample>1.69*16000);
  for(let at=1685*16;at<result.fromSample;at++)assert.equal(pcm.readInt16LE(at*2),0);
  assert.deepEqual(result.pcm,pcm.subarray(result.fromSample*2,result.toSample*2));
});
test('anchor verification measures real zero-crossing windows and rejects forged margin declarations',()=>{
  const pcm=Buffer.alloc(2*16000*2);sound(pcm,.1,.4);sound(pcm,1,1.4);
  const result=extractAnchoredWordPcm({pcm,alignment:{Words:[row('word',.1,.4),row('some',1,1.4)]},target:'Some.'});
  assert.deepEqual(verifyAnchorPcmBounds(pcm,result.proof),{leadingPeak:0,trailingPeak:0});
  assert.throws(()=>verifyAnchorPcmBounds(pcm,{...result.proof,acousticTargetStart:1.1}));
  assert.throws(()=>verifyAnchorPcmBounds(pcm,{...result.proof,leadingMarginMs:45}));
  const changed=Buffer.from(pcm);changed.writeInt16LE(1000,result.fromSample*2);
  assert.throws(()=>verifyAnchorPcmBounds(changed,result.proof));
});
