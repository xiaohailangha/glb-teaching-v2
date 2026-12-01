import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const scope={self:{}};
vm.runInNewContext(fs.readFileSync(new URL('../scene-preview/web/trial-vad/trial-input-gain.js',import.meta.url),'utf8'),scope);
const Gain=scope.self.SnowInputGain;
function wave(peak){return Int16Array.from({length:512},(_,i)=>Math.round(Math.sin(i*.3)*peak*32767));}
test('quiet input gains are bounded without becoming a voice classifier',()=>{
 const agc=new Gain();let output;
 for(let i=0;i<20;i++)output=agc.process(wave(.002));
 assert(output.gain<=8&&output.gain>7.9);assert.equal(output.pcm.length,512);
 assert(!('speech'in output));assert(!('passed'in output));
});
test('normal sudden onset after gain-raised noise retains all samples and peak headroom',()=>{
 const agc=new Gain();for(let i=0;i<30;i++)agc.process(wave(.003));
 const input=wave(.95),output=agc.process(input);
 assert.equal(output.pcm.length,input.length);assert(output.gain<=.92/.949);
 assert(Math.max(...output.pcm.map(Math.abs))/32768<=.92004);
 for(let i=0;i<input.length;i++)if(Math.abs(input[i])>100)assert.equal(Math.sign(output.pcm[i]),Math.sign(input[i]));
});
test('digital silence stays silence with finite gain',()=>{
 const agc=new Gain();const output=agc.process(new Int16Array(512));
 assert.equal(output.gain,1);assert(output.pcm.every(value=>value===0));assert.equal(output.inputRms,0);
});
