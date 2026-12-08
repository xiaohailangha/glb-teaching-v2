import test from 'node:test';
import assert from 'node:assert/strict';
import {addTrialWakeRoute,addTrialWeatherRoute,rewriteTrialSnippet,splitTrialSnippet,trialExactRoutes,trialAddedRoutes,trialWakeRoute} from './step-natural-nginx.mjs';
// Checked-in representation of the active location ordering, including quoted
// regex quantifier braces and nested MIME braces. No ignored work/ input needed.
const original=String.raw`location ^~ /admin/ {
  proxy_pass http://127.0.0.1:5297;
}
# BEGIN isolated Step trial
  location = /api/auth/guided/live {
    proxy_pass http://127.0.0.1:5296;
    proxy_read_timeout 600s;
    proxy_send_timeout 600s;
  }
  location = /api/guided/lesson-review {
    proxy_pass http://127.0.0.1:5296;
    proxy_read_timeout 10s;
  }
  location ~ "^/scene/step-trial/trial-vad/[0-9a-f]{16}/[A-Za-z0-9_.-]+\.(?:mjs|js)$" {
    types { application/javascript mjs js; }
    default_type application/javascript;
  }
  location ~ "^/scene/step-trial/trial-vad/[0-9a-f]{16}/[A-Za-z0-9_.-]+\.wasm$" {
    types { application/wasm wasm; }
    default_type application/wasm;
  }
  location ~ "^/scene/step-trial/trial-vad/[0-9a-f]{16}/[A-Za-z0-9_.-]+$" {
    default_type application/octet-stream;
  }
  location = /api/guided/judge-open {
    proxy_pass http://127.0.0.1:5296;
    proxy_read_timeout 10s;
  }
  location = /api/guided/step-oral {
    proxy_pass http://127.0.0.1:5296;
    proxy_read_timeout 100s;
  }
  location = /api/auth/guided/judge-open {
    proxy_pass http://127.0.0.1:5296;
    proxy_read_timeout 10s;
  }
  location = /api/auth/guided/step-oral {
    proxy_pass http://127.0.0.1:5296;
    proxy_read_timeout 100s;
  }
# END isolated Step trial
  location ^~ /api/auth/ {
    proxy_pass http://127.0.0.1:5296;
  }
`;
test('production location ordering changes only the trial marker and leaves VAD static routes intact',()=>{
  const result=rewriteTrialSnippet(original);
  assert.equal(splitTrialSnippet(result)[0],splitTrialSnippet(original)[0]);
  assert.equal(splitTrialSnippet(result)[2],splitTrialSnippet(original)[2]);
  const vad=t=>[...t.matchAll(/  location ~ "\^\/scene\/step-trial\/trial-vad\/[\s\S]*?^  \}/gm)].map(x=>x[0]);
  assert.equal(vad(original).length,3);assert.deepEqual(vad(result),vad(original));
  assert.equal((splitTrialSnippet(result)[1].match(/proxy_pass http:\/\/127\.0\.0\.1:5298;/g)||[]).length,9);
  assert.ok(result.includes('location ^~ /api/auth/guided/address-audio/'));
  assert.ok(result.includes('proxy_pass http://127.0.0.1:5297;'));
  assert.ok(result.includes('location ^~ /api/auth/ {\n    proxy_pass http://127.0.0.1:5296;'));
});
test('rollback fails closed for every trial API rather than restoring the old text-only judge',()=>{
  const result=rewriteTrialSnippet(original,{closed:true});
  for(const route of trialExactRoutes)assert.ok(result.includes(`location = ${route} { return 503; }`));
  for(const [modifier,route]of trialAddedRoutes)assert.ok(result.includes(`location ${modifier} ${route} { return 503; }`));
  assert.equal(splitTrialSnippet(result)[0],splitTrialSnippet(original)[0]);
  assert.equal(splitTrialSnippet(result)[2],splitTrialSnippet(original)[2]);
});
test('ambiguous or unexpected production layout is rejected',()=>{
  assert.throws(()=>rewriteTrialSnippet(original.replace('proxy_pass http://127.0.0.1:5296;','proxy_pass http://127.0.0.1:9999;')));
  assert.throws(()=>rewriteTrialSnippet(original+'\n# END isolated Step trial'));
  assert.throws(()=>rewriteTrialSnippet(original.replace('location = /api/auth/guided/live','location /api/auth/guided/live')));
});
test('V8 upgrade keeps routed Nginx identical and rollback closes existing trial-only routes',()=>{
  const live=rewriteTrialSnippet(original);
  assert.equal(rewriteTrialSnippet(live),live);
  const closed=rewriteTrialSnippet(live,{closed:true});
  for(const route of trialExactRoutes)assert(closed.includes(`location = ${route} { return 503; }`));
  for(const [modifier,route]of trialAddedRoutes)assert(closed.includes(`location ${modifier} ${route} { return 503; }`));
  assert.equal(splitTrialSnippet(closed)[0],splitTrialSnippet(live)[0]);
  assert.equal(splitTrialSnippet(closed)[2],splitTrialSnippet(live)[2]);
});

test('V27 adds only a single exact trial weather location on 5298',()=>{
  const live=rewriteTrialSnippet(original);
  const candidate=addTrialWeatherRoute(live);
  const [prefix,body,suffix]=splitTrialSnippet(candidate);
  const expected=splitTrialSnippet(live);
  assert.deepEqual([prefix,suffix],[expected[0],expected[2]]);
  assert(body.startsWith(expected[1]));
  const addition=body.slice(expected[1].length);
  assert.equal((addition.match(/\blocation\b/g)??[]).length,1);
  assert.match(addition,/location = \/api\/auth\/guided\/trial-atmosphere \{/);
  assert.match(addition,/proxy_pass http:\/\/127\.0\.0\.1:5298;/);
  assert.match(addition,/proxy_set_header X-Real-IP \$remote_addr;/);
  assert.equal(candidate.replace(addition,''),live);
  assert.throws(()=>addTrialWeatherRoute(candidate),/already exists/);
});

test('V43 adds and can close only the exact isolated PCM wake route',()=>{
  const live=addTrialWeatherRoute(rewriteTrialSnippet(original));
  const candidate=addTrialWakeRoute(live);
  const [prefix,body,suffix]=splitTrialSnippet(candidate);
  const baseline=splitTrialSnippet(live);
  assert.deepEqual([prefix,suffix],[baseline[0],baseline[2]]);
  assert(body.startsWith(baseline[1]));
  const location=body.slice(baseline[1].length);
  assert.equal((location.match(/\blocation\b/g)??[]).length,1);
  assert(location.includes(`location = ${trialWakeRoute} {`));
  assert.match(location,/proxy_pass http:\/\/127\.0\.0\.1:5298;/);
  assert.match(location,/client_max_body_size 128000;/);
  assert.match(location,/proxy_request_buffering off;/);
  assert.equal(candidate.replace(location,''),live);
  assert(rewriteTrialSnippet(candidate,{closed:true}).includes(`location = ${trialWakeRoute} { return 503; }`));
  assert.throws(()=>addTrialWakeRoute(candidate),/already exists/);
});
