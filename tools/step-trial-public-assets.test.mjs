import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {checkTrialAsset,checkTrialEffects,checkTrialReleaseScope,formalPilotIds,formalPilotRevision,readTrialAsset,readTrialMedia,trialEffectNames} from './step-trial-public-assets.mjs';

test('the formal pilot release admits precisely the authorized catalogued courses',()=>{
  const index=ids=>({lessons:ids.map(id=>({id}))});
  assert.doesNotThrow(()=>checkTrialReleaseScope(formalPilotRevision,index(formalPilotIds)));
  assert.doesNotThrow(()=>checkTrialReleaseScope('step-trial-20261201-v11',index(['sample-order-water'])));
  assert.throws(()=>checkTrialReleaseScope(formalPilotRevision,index([...formalPilotIds,'U01-02'])),/authorized pilot/);
  assert.throws(()=>checkTrialReleaseScope(formalPilotRevision,index(['sample-order-water'])),/authorized pilot/);
  assert.throws(()=>checkTrialReleaseScope('step-trial-20261201-v11',index(formalPilotIds)),/scoped/);
  assert.throws(()=>checkTrialAsset({path:'lessons/../U01-01.json',sha256:'a'.repeat(64),bytes:1}),/Unexpected/);
  assert.throws(()=>checkTrialAsset({path:'source/U01-01.wav',sha256:'a'.repeat(64),bytes:1}),/Unexpected/);
});

test('effect recordings are complete, distinct, short and bound to their public bytes',()=>{
  const effects=Object.fromEntries(trialEffectNames.map((name,index)=>{
    const sha256=String(index+1).repeat(64);
    return [name,{sha256,url:'media/'+sha256+'.mp3',bytes:5000,duration:.35}];
  }));
  const byPath=new Map(Object.values(effects).map(audio=>[audio.url,{...audio}]));
  assert.doesNotThrow(()=>checkTrialEffects(effects,byPath));
  const {micReady,...missing}=effects;
  assert.throws(()=>checkTrialEffects(missing,byPath),/all five/);
  assert.throws(()=>checkTrialEffects({...effects,micReady:{...micReady,bytes:3970}},byPath),/micReady/);
  assert.throws(()=>checkTrialEffects({...effects,micReady:{...micReady,duration:Infinity}},byPath),/micReady/);
  assert.throws(()=>checkTrialEffects({...effects,micReady:effects.pass},byPath),/micReady/);
  assert.throws(()=>checkTrialEffects(effects,byPath,new Set([effects.complete.sha256])),/complete/);
});

test('a trial media manifest binds its exact catalog entries and checks published bytes',t=>{
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'snow-trial-assets-'));
  t.after(()=>{
    const target=fs.realpathSync(root);
    assert.equal(path.dirname(target),fs.realpathSync(os.tmpdir()));
    assert(path.basename(target).startsWith('snow-trial-assets-'));
    fs.rmSync(target,{recursive:true});
  });
  const write=(name,value)=>{
    const bytes=Buffer.from(JSON.stringify(value));
    fs.mkdirSync(path.dirname(path.join(root,name)),{recursive:true});
    fs.writeFileSync(path.join(root,name),bytes);
    return {path:name,bytes:bytes.length,sha256:crypto.createHash('sha256').update(bytes).digest('hex')};
  };
  const course=write('lessons/U01-01.json',{id:'U01-01'});
  const index=write('index.json',{schema:'snow-speaks.step-catalog/1',lessons:[{id:'U01-01',url:course.path,sha256:course.sha256,bytes:course.bytes}]});
  write('asset-manifest.json',{schema:'snow-speaks.step-assets/1',files:[index,course]});
  assert.equal(readTrialMedia(root).index.lessons[0].id,'U01-01');
  fs.writeFileSync(path.join(root,course.path),'unverified bytes');
  assert.throws(()=>readTrialAsset(root,course),/differs/);
  const unrelated=write('lessons/U01-02.json',{id:'U01-02'});
  write('asset-manifest.json',{schema:'snow-speaks.step-assets/1',files:[index,course,unrelated]});
  assert.throws(()=>readTrialMedia(root),/different lessons/);
});
