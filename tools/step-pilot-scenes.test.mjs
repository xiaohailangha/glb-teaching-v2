import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {alignmentCues, pcmWave, readWave} from '../../server/services/tencent-speech.mjs';
import {transcode} from './build-step-lesson-media.mjs';
import {buildPilotScene, pilotSceneProfile, renderPilotScene, verifyPilotScene} from './step-pilot-scenes.mjs';

function waveform(length, formant) {
  const pcm = Buffer.alloc(length * 2);
  for (let i = 1; i < length - 1; i++) {
    const envelope = Math.sin(Math.PI * i / length) * (.6 + .4 * Math.sin(i / 313) ** 2);
    const voice = Math.sin(i / formant) + .22 * Math.sin(i / 4.02) + .31 * Math.sin(i / 6.8);
    pcm.writeInt16LE(Math.round(6000 * envelope * voice), i * 2);
  }
  return pcm;
}

const room = waveform(17000, 18.27);
const voice = waveform(14400, 17.8);
const phone = (Phone, MemBeginTime, MemEndTime) => ({Phone, MemBeginTime, MemEndTime});
const word = (ReferenceWord, ...PhoneInfos) =>
  ({ReferenceWord, MatchTag:0, MemBeginTime:PhoneInfos[0].MemBeginTime, MemEndTime:PhoneInfos.at(-1).MemEndTime, PhoneInfos});
const hi = word('hi',phone('h', 30, 70),phone('ay', 70, 340));
const partial = {Words:[
  word("I'm",phone('ay', 30, 160),phone('m', 160, 320)),
  word('Ben',phone('b', 340, 420),phone('eh', 420, 630),phone('n', 630, 760)),
]};

test('only the four approved cues may receive scene audio', () => {
  assert.equal(pilotSceneProfile('U01-01', {id:'s30'}),null);
  assert.equal(pilotSceneProfile('U02-01', {id:'context_s37'}),null);
  assert.equal(pilotSceneProfile('U02-01', {id:'s30',speech:{text:"Hi, my name's Kim."}}),'clear-introduction');
  assert.equal(pilotSceneProfile('U02-02', {id:'s40',speech:{text:'下一位刚要说名字，声音全断了。'}}),'guest-audio-dropout');
  assert.throws(() => pilotSceneProfile('U02-02', {id:'context_s36',speech:{text:"I'm Kim."}}),/approved dialogue/);
});

test('the clean take stays intelligible and the masked greeting adds no hidden name', () => {
  const complete = {Words:[hi,word('my',phone('m',340,380),phone('ay',380,470)),
    word("name's",phone('n',470,525),phone('ey',525,580),phone('m',580,610),phone('z',610,680)),
    word('Kim',phone('k',680,720),phone('ih',720,790),phone('m',790,840))]};
  const ordinary = renderPilotScene('clear-introduction',voice,room,complete);
  const masked = renderPilotScene('interrupted-introduction',voice,room,{Words:[hi]});
  assert.equal(ordinary.pcm.length,voice.length);
  assert.deepEqual(ordinary.alignment,complete);
  assert(masked.pcm.length > voice.length + 15000);
  assert.deepEqual(masked.alignment.Words,[hi]);
  assert(masked.proof.roomRms > ordinary.proof.roomRms);
  assert(masked.pcm.subarray(voice.length).some(value=>value!==0));
  assert.equal(masked.pcm.readInt16LE(masked.pcm.length-2),0);
  const awkward=renderPilotScene('clear-introduction',waveform(14404,17.8),room,complete);
  assert.equal(awkward.proof.silentPaddingSamples,43);
  assert.equal(awkward.proof.mixedSamples%576,47);
  assert(awkward.pcm.subarray(14404*2).every(value=>value===0));
});

test('the partial name mask follows the measured n onset and removes it from audible mouth timing', () => {
  const heard = renderPilotScene('masked-name-ending',voice,room,partial);
  assert.equal(heard.proof.maskFromSample,10080);
  assert.equal(heard.proof.maskedVoicePeak,0);
  assert.equal(heard.alignment.Words[1].MemEndTime,630);
  assert.deepEqual(heard.alignment.Words[1].PhoneInfos.map(row=>row.Phone),['b','eh']);
  assert.deepEqual(partial.Words[1].PhoneInfos.map(row=>row.Phone),['b','eh','n']);
  const wrong=structuredClone(partial);
  wrong.Words[1].PhoneInfos.at(-1).Phone='v';
  assert.throws(()=>renderPilotScene('masked-name-ending',voice,room,wrong),/final consonant/);
});

test('dropout carries the dry narration and fades the interrupted ambience into silence', () => {
  const alignment={Words:[]};
  const heard=renderPilotScene('guest-audio-dropout',voice,room,alignment);
  assert.equal(heard.proof.dropoutSample,17760);
  assert(heard.pcm.subarray(voice.length,heard.proof.dropoutSample*2).some(value=>value!==0));
  assert(heard.pcm.subarray((heard.proof.dropoutSample+1000)*2).every(value=>value===0));
  assert.deepEqual(heard.alignment,alignment);
  assert(heard.proof.maximumRoomSampleDelta<1000);
});

test('scene rendering keeps public compression and private evidence verifiable', t => {
  const output=fs.mkdtempSync(path.join(os.tmpdir(),'snow-scene-test-'));
  t.after(()=>fs.rmSync(output,{recursive:true,force:true}));
  fs.mkdirSync(path.join(output,'cache'));
  fs.mkdirSync(path.join(output,'media'));
  const dry={key:'a'.repeat(64),schema:'snow-speaks.step-audio-proof/2',displayText:"I'm Ben…",ttsText:"I'm Ben…",
    config:{language:'en'},alignment:partial};
  const roomProof={key:'b'.repeat(64),displayText:'轮到你登记。来宾的名字只听到一部分。'};
  for (const [source,pcm] of [[dry,voice],[roomProof,room]]) {
    const stem=path.join(output,'cache',source.key);
    fs.writeFileSync(stem+'.clip.wav',pcmWave(pcm));
    fs.writeFileSync(stem+'.proof.json',JSON.stringify(source));
  }
  const result=buildPilotScene({output,style:'masked-name-ending',dry,room:roomProof,readWave,pcmWave,alignmentCues,transcode});
  const archive={courseId:'U02-02',source:{steps:[{id:'s35',speech:{text:roomProof.displayText}}]},
    readFile:file=>fs.readFileSync(path.join(output,file))};
  const {pcm}=readWave(archive.readFile('cache/'+result.key+'.clip.wav'));
  assert(result.proof.correlation>=.98);
  assert.equal(result.visemes.at(-1).id,0);
  assert.deepEqual(verifyPilotScene({style:'masked-name-ending',proof:result,archive,readWave,pcm}),dry);
  const corrupted=Buffer.from(pcm);
  corrupted[2340]^=1;
  assert.throws(()=>verifyPilotScene({style:'masked-name-ending',proof:result,archive,readWave,pcm:corrupted}),/Scene PCM differs/);
});
