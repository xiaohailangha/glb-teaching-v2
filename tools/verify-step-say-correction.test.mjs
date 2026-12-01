import test from 'node:test';
import assert from 'node:assert/strict';
import {verifyNaturalBoundary,verifyDecodedWaveform} from './verify-step-say-correction.mjs';

test('a zero crossing inside an audible consonant is rejected as a silence cut',()=>{
  const pcm=Buffer.alloc(3200);pcm.writeInt16LE(7,1400);
  assert.equal(verifyNaturalBoundary(pcm,300),0);
  pcm.writeInt16LE(1000,1398);pcm.writeInt16LE(0,1400);pcm.writeInt16LE(-700,1402);
  assert.throws(()=>verifyNaturalBoundary(pcm,700),/audible sound/);
});
test('quiet amplitude alone cannot approve an arbitrary non-zero-crossing boundary',()=>{
  const pcm=Buffer.alloc(3200);pcm.writeInt16LE(3,598);pcm.writeInt16LE(4,600);
  assert.throws(()=>verifyNaturalBoundary(pcm,300),/zero crossing/);
});
test('MP3 proof rejects truncating a complete final syllable even when preceding waveform is unchanged',()=>{
  const pcm=Buffer.alloc(16000);for(let i=0;i<8000;i++)pcm.writeInt16LE(Math.round(5000*Math.sin(i*.06)),i*2);
  assert.equal(verifyDecodedWaveform(pcm,Buffer.from(pcm)),1);
  assert.throws(()=>verifyDecodedWaveform(pcm,pcm.subarray(0,-1600)),/sample count/);
});
test('a same-length replaced pronunciation fails the waveform proof',()=>{
  const original=Buffer.alloc(16000),replacement=Buffer.alloc(16000);
  for(let i=0;i<8000;i++){original.writeInt16LE(Math.round(5000*Math.sin(i*.06)),i*2);replacement.writeInt16LE(Math.round(5000*Math.sin(i*.13)),i*2);}
  assert.throws(()=>verifyDecodedWaveform(original,replacement),/waveform differs/);
});
