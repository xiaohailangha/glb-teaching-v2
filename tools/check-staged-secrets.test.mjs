import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

test('credential check handles over 128 MiB and still inspects the last staged blob',()=>{
 const parent=fs.realpathSync(os.tmpdir()),root=fs.mkdtempSync(path.join(parent,'snow-git-secrets-test-'));
 const checker=fileURLToPath(new URL('./check-staged-secrets.mjs',import.meta.url));
 const git=(...args)=>{
  const result=spawnSync('git',args,{cwd:root,encoding:'utf8'});
  assert.equal(result.status,0,result.stderr);
 };
 const run=()=>spawnSync(process.execPath,[checker],{cwd:root,encoding:'utf8',maxBuffer:1024*1024});
 try{
  git('init','-q');
  for(let i=0;i<3;i++)fs.writeFileSync(path.join(root,`asset-${i}.bin`),Buffer.alloc(44*1024*1024,i));
  git('add','.');
  const clean=run();assert.equal(clean.status,0,clean.stderr);
  const report=JSON.parse(clean.stdout);assert.equal(report.stagedFiles,3);assert(report.stagedBytes>128*1024*1024);
  fs.mkdirSync(path.join(root,'.secrets'));
  const secret='synthetic-test-credential-never-use';
  fs.writeFileSync(path.join(root,'.secrets/test.json'),JSON.stringify({secretKey:secret}));
  fs.writeFileSync(path.join(root,'z-secret.txt'),secret);git('add','z-secret.txt');
  const rejected=run();assert.notEqual(rejected.status,0);assert.match(rejected.stderr,/Credential material detected/);
  assert(!rejected.stdout.includes(secret));assert(!rejected.stderr.includes(secret));
 }finally{
  const resolved=fs.realpathSync(root);
  assert.equal(path.dirname(resolved),parent);assert(path.basename(resolved).startsWith('snow-git-secrets-test-'));
  fs.rmSync(resolved,{recursive:true,force:true});
 }
});
