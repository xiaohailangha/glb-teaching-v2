// Isolated real-browser regression. ASR/grading are explicit fixtures; no real learner/cloud writes.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const {greenTextPixels}=require('./step-trial-browser-pixels.cjs');
process.env.PLAYWRIGHT_BROWSERS_PATH=path.join(__dirname,'../work/playwright-browsers-v3');
const {chromium,webkit}=require('playwright');
const useWebkit=process.argv.includes('--webkit'),local=process.argv.includes('--local');
const keyOnly=process.argv.includes('--key-only'),remainingOnly=process.argv.includes('--remaining-only');
const rapidProbe=process.argv.includes('--rapid-probe');
const stressOnly=process.argv.includes('--stress-only');
const captureInitFault=process.argv.includes('--capture-init-fault'),playbackStall=process.argv.includes('--playback-stall'),faultMode=captureInitFault||playbackStall,handshakeFault=process.argv.includes('--handshake-fault');
const measureRapid=process.argv.includes('--measure-rapid');
const naturalOnly=process.argv.includes('--natural-only');
const verifyDuplex=process.argv.includes('--verify-duplex');
const verifyVadLifecycle=process.argv.includes('--verify-vad-lifecycle');
const vadOomFixture=process.argv.includes('--vad-oom-fixture');
if(vadOomFixture)assert(local&&verifyVadLifecycle,'The WASM OOM fixture is local-only');
const option=name=>{const i=process.argv.indexOf(name);return i>=0?process.argv[i+1]:null;};
const runLabel=option('--run-label');if(runLabel)assert(/^[a-z0-9-]{1,48}$/.test(runLabel),'Unsafe run label');
const interactive=option('--scenario')?JSON.parse(fs.readFileSync(option('--scenario'),'utf8')):null;
const gateMicrophoneUntilPrompt=interactive?.muteFixtureUntilArmed===true;
const fixtureNoProcessing=process.argv.includes('--fixture-no-processing');
const fixtureNoiseOff=process.argv.includes('--fixture-noise-off');
if(fixtureNoProcessing||fixtureNoiseOff)assert(interactive&&option('--mic-wav'),'Capture overrides are exclusively explicit synthetic microphone fixture options');
assert(!(fixtureNoProcessing&&fixtureNoiseOff),'Choose only one controlled fixture processing variant');
const lessonOption=process.argv.find(arg=>arg.startsWith('--lesson='))?.slice('--lesson='.length)||(process.argv.includes('--lesson')?process.argv[process.argv.indexOf('--lesson')+1]:null);
const originArgument=option('--origin')||'https://www.pillrill.com';
assert(/^https:\/\/www\.pillrill\.com\/?$/.test(originArgument),'Only the canonical HTTPS WWW origin is allowed');
const origin=new URL(originArgument).origin,prefix='/scene/step-trial/',strictTls=process.argv.includes('--strict-tls');
const build=path.resolve(option('--build')||'work/v11-20261202/web'),media=path.resolve(option('--media')||'../media/step-v11');
if(lessonOption)assert(lessonOption.split(',').every(id=>/^sample-[a-z-]+$/.test(id)),'Unsafe lesson id');
const output=option('--output')?path.resolve(option('--output')):path.join(path.resolve('work/step-remediation-20261201'),'browser-'+(useWebkit?'webkit':'chrome-mobile')+'-'+(local?'local':'online')+(interactive?'-interaction':rapidProbe?'-rapid':stressOnly?'-stress':naturalOnly?'-natural-'+(lessonOption||'key').replaceAll(',','-'):keyOnly?'-key':remainingOnly?'-remaining':'')+(origin.includes('www.pillrill.com')?'-pillrill':'')+(runLabel?'-'+runLabel:''));
fs.mkdirSync(output,{recursive:true});
const catalog=JSON.parse(fs.readFileSync(path.join(media,'index.json'))),lessons=catalog.lessons.map(item=>JSON.parse(fs.readFileSync(path.join(media,item.url))));
const mime={'.html':'text/html; charset=utf-8','.js':'application/javascript','.mjs':'application/javascript','.json':'application/json','.wasm':'application/wasm','.onnx':'application/octet-stream','.mp3':'audio/mpeg','.wav':'audio/wav','.ttf':'font/ttf','.bin':'application/octet-stream','.png':'image/png','.glb':'model/gltf-binary'};
const pcm=Buffer.alloc(32000*10),wav=Buffer.alloc(44);wav.write('RIFF');wav.writeUInt32LE(pcm.length+36,4);wav.write('WAVEfmt ',8);wav.writeUInt32LE(16,16);wav.writeUInt16LE(1,20);wav.writeUInt16LE(1,22);wav.writeUInt32LE(16000,24);wav.writeUInt32LE(32000,28);wav.writeUInt16LE(2,32);wav.writeUInt16LE(16,34);wav.write('data',36);wav.writeUInt32LE(pcm.length,40);
const silence=option('--mic-wav')?path.resolve(option('--mic-wav')):path.join(output,'silent-capture.wav');if(!option('--mic-wav'))fs.writeFileSync(silence,Buffer.concat([wav,pcm]));

(async()=>{
 const browser=await (useWebkit?webkit:chromium).launch(useWebkit?{}:{...(process.env.SNOW_CHROME_EXECUTABLE?{executablePath:process.env.SNOW_CHROME_EXECUTABLE}:{channel:'chrome'}),args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--autoplay-policy=no-user-gesture-required','--use-fake-ui-for-media-stream','--use-fake-device-for-media-stream','--use-file-for-fake-audio-capture='+silence]});
 const context=await browser.newContext({viewport:{width:844,height:interactive?.compactSummary?310:390},isMobile:true,hasTouch:true,deviceScaleFactor:1,ignoreHTTPSErrors:!strictTls,serviceWorkers:'block',userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.7 Mobile/15E148 Safari/604.1'});
 const report={engine:useWebkit?'Playwright WebKit Windows':'Chrome with iPhone Safari UA',realSafariPhone:false,local,paidSpeechCalls:0,realAccountWrites:0,backendMocked:true,reviewMocked:true,nicknameSource:'Actual cached Tencent Leo/SOE synthetic-account fixture',humanMic:false,coverageLimits:['No real learner or phone used.','ASR and grade protocol may be fixture-driven; cloud accuracy is a separate backend report.','A software GPU draw sample does not establish actual phone FPS.'],unexpected:[],pageerrors:[],failedHttp:[],consoleErrors:[],audioGets:[],blockedAudioGets:[],sessions:[],frameSamples:[],screenshots:[],legacyLiveHttp:[],vadRequests:[],classSockets:[],reviewRequests:[],gradeRequests:[],addressRequests:[]};
 report.origin=origin;report.strictTls=strictTls;report.ignoreHTTPSErrors=!strictTls;report.ipNetworkRequests=[];report.webSocketBackendMocked=true;report.webSocketEvidence='Main classroom transport is browser-route mocked; this run does not claim a real authenticated WebSocket upgrade. Real public unauthenticated 401 and actual cloud provider evidence are checked separately.';
 const release=fs.existsSync(path.join(build,'scene-release.json'))?JSON.parse(fs.readFileSync(path.join(build,'scene-release.json'))):{revision:'unpublished-local-remediation',mainSha256:crypto.createHash('sha256').update(fs.readFileSync(path.join(build,'main.dart.js'))).digest('hex')};report.revision=release.revision;report.mainSha256=release.mainSha256;report.mediaManifestFiles=JSON.parse(fs.readFileSync(path.join(media,'asset-manifest.json'))).files.length;assert(report.mediaManifestFiles>catalog.lessons.length+1);
 const answerPrefix=Number(/^step-trial-20261201-v(\d+)$/.exec(release.revision)?.[1])>=21?'正确答案':'Try';
 let frozen=false,slow=false;
 const addressBase=option('--address-fixture-dir')?path.resolve(option('--address-fixture-dir')):path.resolve(__dirname,'../../server/work/upgrade-neural-server');
 const addressFile=path.join(addressBase,'nickname-pack.json');const addressFixture=fs.existsSync(addressFile)?JSON.parse(fs.readFileSync(addressFile,'utf8')):{clips:{opening:[],early:[],streak:[],recovery:[],closing:[]}};
 const addressPack=addressFixture.clips?addressFixture:addressFixture.result??addressFixture.pack;
 assert(addressPack?.clips,'Nickname fixture has no clips');
 const reviewFor=lessonId=>{const word=lessons.find(lesson=>lesson.id===lessonId)?.vocabulary[0]?.word||'pen';return `莉莉，这节课你先听到了“${word}”的表达，还没有留下开口作答的记录。下次可以先跟着老师轻松说一遍，再把它放进这个情境里。`;};
 const attempts=new Map();
 const captures=new Map(),lastTurnForStep=new Map();let scenarioArmed=false,activeMockSocket=null,dropPlanned=false,blockApplicationHandshake=false;report.injectedDisconnects=[];report.injectionErrors=[];
 const plan=(lessonId,stepId)=>{const entries=interactive?.turns?.[stepId]??[];return entries[Math.min(attempts.get(lessonId+':'+stepId)??0,Math.max(0,entries.length-1))]??null;};
 const mockSession='a'.repeat(48);
 await context.routeWebSocket('**/api/auth/guided/live',socket=>{activeMockSocket=socket;
  const record={url:socket.url(),openedAt:Date.now(),closedAt:null,controls:[],binaryPackets:0,binaryBytes:0,applicationHandshakeSuppressed:blockApplicationHandshake};report.classSockets.push(record);let turn=null,sent=false,turnPackets=0;
  socket.onClose(()=>record.closedAt=Date.now());
  socket.onMessage(async message=>{
   if(Buffer.isBuffer(message)){
    record.binaryPackets++;record.binaryBytes+=message.length;turnPackets++;
    if(turn){turn.bytes+=message.length;turn.pcmHash.update(message);}
    if(turn&&!sent&&turnPackets>=3&&scenarioArmed){const fixture=plan(turn.lessonId,turn.stepId);if(fixture){sent=true;socket.send(JSON.stringify({type:'asr',generation:turn.generation,turnId:turn.turnId,text:fixture.transcript??'',slice_type:2}));}}return;
   }
   const data=JSON.parse(String(message));record.controls.push({...data,at:Date.now()});
   if(data.type==='start'){
    assert.equal(data.protocol,2,'The real trial reader did not use receipt protocol2');
    assert.equal(data.lessonVersion,catalog.lessons.find(l=>l.id===data.lessonId)?.sha256);
    turn=data;sent=false;turnPackets=0;data.captureId=crypto.createHash('sha256').update(data.turnId).digest('hex').slice(0,48);
    data.serverTurnId=crypto.randomBytes(24).toString('hex');data.bytes=0;data.pcmHash=crypto.createHash('sha256');
    data.clientStart=await page.evaluate(turnId=>window.v4Smoke.webSockets.flatMap(socket=>socket.controls??[]).find(control=>control.type==='start'&&control.turnId===turnId),data.turnId);
    assert(data.clientStart,'No synchronous browser WS.start onset trace');data.earlyAtStart=data.clientStart.activeSources.length>0;
    if(turn!==data)return;captures.set(data.captureId,data);lastTurnForStep.set(data.lessonId+':'+data.stepId,data);
    socket.send(JSON.stringify({type:'ready',generation:data.generation,turnId:data.turnId,protocol:2,captureId:data.captureId,sessionId:mockSession,serverTurnId:data.serverTurnId}));
   }else if(data.type==='end'&&turn){
    const fixture=plan(turn.lessonId,turn.stepId);
    turn.receipt??={protocol:2,captureId:turn.captureId,sessionId:mockSession,serverTurnId:turn.serverTurnId,lessonVersion:turn.lessonVersion,bytes:turn.bytes,pcmSha256:turn.pcmHash.digest('hex'),asrStatus:'final'};
    socket.send(JSON.stringify({type:'capture',generation:turn.generation,turnId:turn.turnId,receipt:turn.receipt,text:scenarioArmed?fixture?.transcript??'':''}));
    socket.send(JSON.stringify({type:'ended',generation:turn.generation,turnId:turn.turnId,receipt:turn.receipt,text:scenarioArmed?fixture?.transcript??'':'',asrStatus:'final'}));
   }else if(data.type==='cancel'){turn=null;sent=false;}
  });
  if(!blockApplicationHandshake)socket.send(JSON.stringify({type:'connected',protocols:[1,2],sampleRate:16000,channels:1,format:'pcm16le',frameMs:100,maxTurnBytes:640000}));
 });
 await context.grantPermissions(['microphone'],{origin}).catch(error=>report.permissionWarning=error.message);
 await context.route('**/*',async route=>{
  const request=route.request(),url=new URL(request.url()),name=url.pathname,stub=(json,status=200)=>route.fulfill({json,status});
  if(origin==='https://www.pillrill.com'&&(/^(?:\d{1,3}\.){3}\d{1,3}$/.test(url.hostname)||url.hostname.startsWith('[')))return route.fulfill({status:599,body:'Canonical WWW trial must not request an IP origin'});
  if(url.origin===origin){
   if(/[?&]live=(?:chunk|poll|events|start|end)/.test(request.url()))report.legacyLiveHttp.push(request.url());
   if(name==='/api/auth/status')return stub({smsReady:true,testMode:false});
   if(name==='/api/auth/me')return stub({user:{id:'v4-isolated-browser',nickname:'莉莉',phoneMasked:'199****0000'}});
   if(name==='/api/auth/logout')return stub({ok:true});
   if(name==='/api/speech/status')return stub({configured:true});
   if(name==='/api/auth/guided/address-prefetch'){const data=request.postDataJSON();report.addressRequests.push({lessonId:data.lessonId,kind:'metadata',emptyFixture:interactive?.nicknamePack==='empty'});return stub({...addressPack,schema:'snow-speaks.step-address/1',lessonId:data.lessonId,...(interactive?.nicknamePack==='empty'?{clips:Object.fromEntries(Object.keys(addressPack.clips).map(key=>[key,[]]))}:{})});}
   if(/^\/api\/auth\/guided\/address-audio\/[a-f0-9]{64}\/[a-z]+\.mp3$/.test(name)){
    if(frozen){report.blockedAudioGets.push({name,at:Date.now()});return route.fulfill({status:599,body:'Nickname hot-path request forbidden'});}
    report.audioGets.push({name,at:Date.now(),nickname:true});
    const suffix=name.slice('/api/auth/guided/address-audio/'.length),file=path.resolve(addressBase,'address-clips',suffix);assert(file.startsWith(path.join(addressBase,'address-clips')+path.sep));return route.fulfill({path:file,contentType:'audio/mpeg'});
   }
   if(name==='/api/auth/guided/lesson-review'){const input=request.postDataJSON();report.reviewRequests.push({input,at:Date.now(),mocked:true});await new Promise(r=>setTimeout(r,450));return stub({review:interactive?.review??reviewFor(input.lessonId),source:'mock-ui-only',milliseconds:450});}
   if(['step-oral','judge-open'].some(endpoint=>name==='/api/auth/guided/'+endpoint)){
    const data=request.postDataJSON(),fixture=plan(data.lessonId,data.stepId),turn=captures.get(data.captureId),heldEarly=turn?.earlyAtStart&&(!fixture?.passed||fixture?.ordinaryOnly),held=!scenarioArmed||heldEarly;report.gradeRequests.push({input:{...data},fixture,clientStart:turn?.clientStart??null,earlyAtStart:turn?.earlyAtStart??null,held,at:Date.now()});
    assert.equal(data.protocol,2);assert(!('audio' in data)&&!('studentTranscript' in data)&&!('asrTranscript' in data),'Second PCM or client text submitted to HTTP judge');
    assert(turn?.receipt,'Grade arrived before a sealed PCM receipt');assert.equal(data.serverTurnId,turn.serverTurnId);assert.equal(data.sessionId,mockSession);assert.equal(data.lessonVersion,turn.lessonVersion);assert.equal(data.generation,turn.answerGeneration);
    if(!fixture)return stub({error:'No scripted grading fixture for this step'},503);
    if(!held)attempts.set(data.lessonId+':'+data.stepId,(attempts.get(data.lessonId+':'+data.stepId)??0)+1);
    if(!held&&interactive?.dropDuringCorrection&&!dropPlanned&&fixture.redWords?.length){
      dropPlanned=true;const socketToDrop=activeMockSocket,gradeAt=Date.now(),lesson=lessons.find(item=>item.id===data.lessonId);
      const guideHashes=[...(lesson.feedback.wordFocus??[]),...(lesson.feedback.wordCorrection??[])].map(clip=>clip.audio.sha256);
      void (async()=>{
        await page.waitForFunction(({hashes,after})=>window.v4Smoke.sources.some(s=>s.startAt+performance.timeOrigin>=after&&s.endedAt===null&&s.stoppedAt===null&&hashes.includes(window.v4Smoke.decodes[s.bufferId]?.sha)),{hashes:guideHashes,after:gradeAt},{timeout:10000});
        const observed=await page.evaluate(()=>({at:Date.now(),active:window.v4Smoke.sources.filter(s=>s.endedAt===null&&s.stoppedAt===null).map(s=>({id:s.id,sha:window.v4Smoke.decodes[s.bufferId]?.sha}))}));
        report.injectedDisconnects.push({...observed,lessonId:data.lessonId,stepId:data.stepId,reason:'test-only server disconnect during cached correction demonstration'});
        await socketToDrop.close({code:1011,reason:'isolated transient connection loss'});
      })().catch(error=>report.injectionErrors.push(String(error)));
    }
    const identity={attemptId:data.attemptId,sessionId:data.sessionId,generation:data.generation,asrTranscript:fixture.transcript??''};
    if(name.endsWith('step-oral'))return stub({...identity,asrTranscript:fixture.transcript??'',judgement:{passed:held?false:fixture.passed,confirmed:held?false:fixture.confirmed??true,redWords:held?[]:fixture.redWords??[],hint:held?'这次暂时没确认，再说一次。':fixture.hint??'',source:'fixture',route:'fixture'},redPositions:held?[]:fixture.redPositions??[]});
    return stub({...identity,passed:held?false:fixture.passed,confirmed:held?false:fixture.confirmed??true,hint:held?'这次暂时没确认，再说一次。':fixture.hint??'',replyKey:fixture.replyKey,source:fixture.source??'fixture',showModelAnswer:!held&&fixture.showModelAnswer===true});
   }
   if(name.startsWith('/api/')&&!['/api/assets/scene-manifest','/api/assets/model-manifest'].includes(name)&&!name.startsWith('/api/speech/audio/')){report.unexpected.push({url:request.url(),method:request.method()});return stub({error:'Browser isolation blocked grading/ASR/learning writes'},503);}
   if(/\.(mp3|wav)(?:$|\?)/.test(name)){
    if(frozen){report.blockedAudioGets.push({name,at:Date.now()});return route.fulfill({status:599,body:'Post-preload audio GET forbidden'});}
    report.audioGets.push({name,at:Date.now()});
    if(slow&&local)await new Promise(resolve=>setTimeout(resolve,220+Math.min(800,((fs.existsSync(path.join(build,name.slice(prefix.length))))?fs.statSync(path.join(build,name.slice(prefix.length))).size:20000)/65536*1000)));
   }
   if(local&&name.startsWith(prefix)){
    let file=path.resolve(build,decodeURIComponent(name.slice(prefix.length))||'index.html');if(!fs.existsSync(file)&&name.startsWith(prefix+'assets/step-trial/'))file=path.resolve(media,name.slice((prefix+'assets/step-trial/').length));
    if(!(file.startsWith(build+path.sep)||file.startsWith(media+path.sep))||!fs.existsSync(file)||!fs.statSync(file).isFile())return route.fulfill({status:404,body:'Missing local V4 asset'});
    if(/^main(?:\.[a-f0-9]+)?\.dart\.js$/.test(path.basename(file)))report.loadedMainSha256=crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
    if(name.includes('/trial-vad/')){assert(!fs.existsSync(path.join(build,'scene-release.json'))||/\/trial-vad\/[a-f0-9]{16}\//.test(name),'Packaged VAD assets must be fingerprinted');report.vadRequests.push(name);}
    return route.fulfill({path:file,contentType:mime[path.extname(file)]||'application/octet-stream'});
   }
  }else if(!['GET','HEAD'].includes(request.method())){report.unexpected.push({url:request.url(),method:request.method()});return stub({error:'External write forbidden'},503);}
  return route.continue();
 });
 const page=await context.newPage();
 page.on('request',request=>{const url=new URL(request.url());if(origin==='https://www.pillrill.com'&&(/^(?:\d{1,3}\.){3}\d{1,3}$/.test(url.hostname)||url.hostname.startsWith('[')))report.ipNetworkRequests.push({url:request.url(),method:request.method()});});
 await page.addInitScript(({fixtureNoProcessing,fixtureNoiseOff,gateMicrophoneUntilPrompt,gateUsingAudioGain,clockSkewMs,captureInitFault,verifyDuplex,vadOomFixture})=>{
  const s=window.v4Smoke={timeOrigin:performance.timeOrigin,contexts:[],decodes:[],sources:[],microphones:[],worklets:[],workers:[],gains:[],oscillators:[],frameTimes:[],webSockets:[],htmlAudioPlays:0,pointerUps:[],loopDelays:[],longTasks:[]};
  if(verifyDuplex){
   s.audioSessionTransitions=[];
   let type='auto';
   Object.defineProperty(navigator,'audioSession',{configurable:true,value:{get type(){return type;},set type(next){
    s.audioSessionTransitions.push({before:type,after:next,at:performance.now()});type=next;
   }}});
  }
  s.microphoneGates=[];const fixtureTracks=[],fixtureGains=[];let fixtureGainEnabled=!gateMicrophoneUntilPrompt;
  window.v4SetMicrophoneFixtureEnabled=enabled=>{fixtureGainEnabled=enabled;for(const gain of fixtureGains)gain.gain.value=enabled?1:0;for(const track of fixtureTracks){if(!gateUsingAudioGain)track.enabled=enabled;s.microphoneGates.push({trackId:track.id,enabled,gateKind:gateUsingAudioGain?'synthetic audio gain; native track stays enabled':'track',at:performance.now(),wallMs:Date.now(),reason:'explicit synthetic fixture gate; not a production microphone control'});}};
  if(gateMicrophoneUntilPrompt)window.v4ArmMicrophoneFixture=expectedHash=>{const activeSources=s.sources.filter(source=>source.endedAt===null&&source.stoppedAt===null).map(source=>({id:source.id,sha:s.decodes[source.bufferId]?.sha,startAt:source.startAt}));if(!activeSources.some(source=>source.sha===expectedHash))throw Error('Synthetic microphone cannot arm after its teacher prompt ended');for(const track of fixtureTracks){track.enabled=true;s.microphoneGates.push({trackId:track.id,enabled:true,at:performance.now(),wallMs:Date.now(),activeSources,reason:'public UI reached the recorded teacher prompt'});}};
  document.addEventListener('pointerup',event=>s.pointerUps.push({id:s.pointerUps.length,at:performance.now(),x:event.clientX,y:event.clientY,trusted:event.isTrusted}),true);
  let previousLoop=performance.now();setInterval(()=>{const now=performance.now(),delay=now-previousLoop-50;if(delay>16)s.loopDelays.push({at:now,delay});previousLoop=now;},50);
  if(window.PerformanceObserver)try{new PerformanceObserver(list=>list.getEntries().forEach(entry=>s.longTasks.push({at:entry.startTime,duration:entry.duration}))).observe({type:'longtask',buffered:true});}catch(_){}
  const contexts=new WeakMap(),buffers=new WeakMap(),realContexts=[];let drawSerial=0,lastPresented=0,playbackFaultActive=false,captureFailureInjected=false;
  window.v4SetPlaybackFault=async active=>{playbackFaultActive=active;for(const c of realContexts)if(!c.entry.recording){if(active)await c.suspend();else await c.resume();}};
  const sceneGl=new WeakSet();
  if(window.OffscreenCanvas){const get=OffscreenCanvas.prototype.getContext;OffscreenCanvas.prototype.getContext=function(type,attrs){const result=get.call(this,type,attrs);if(result&&type==='webgl2'&&this.width===1&&this.height===1&&attrs?.preserveDrawingBuffer&&attrs?.depth===false)sceneGl.add(result);return result;};}
  if(window.WebGL2RenderingContext)for(const method of ['drawArrays','drawElements','drawArraysInstanced','drawElementsInstanced']){const native=WebGL2RenderingContext.prototype[method];WebGL2RenderingContext.prototype[method]=function(...args){if(sceneGl.has(this))drawSerial++;return native.apply(this,args);};}
  window.addEventListener('flutter-scene-frame-presented',()=>{if(drawSerial!==lastPresented){lastPresented=drawSerial;s.frameTimes.push(performance.now());}});
  for(const name of ['AudioContext','webkitAudioContext']){
   const Native=window[name];if(!Native)continue;
   window[name]=new Proxy(Native,{construct(target,args){
    const ctx=Reflect.construct(target,args),entry={id:s.contexts.length,createdAt:performance.now(),sampleRate:ctx.sampleRate,recording:false,closedAt:null};s.contexts.push(entry);contexts.set(ctx,entry);
    const resume=ctx.resume.bind(ctx),suspend=ctx.suspend.bind(ctx);realContexts.push({entry,resume,suspend});ctx.resume=function(){if(playbackFaultActive&&!entry.recording)return new Promise(()=>{});return resume();};
    const addModule=ctx.audioWorklet.addModule.bind(ctx.audioWorklet);ctx.audioWorklet.addModule=function(...args){if(captureInitFault&&entry.recording&&!captureFailureInjected){captureFailureInjected=true;entry.injectedWorkletFailureAt=performance.now();return Promise.reject(Error('Isolated Worklet initialization failure'));}return addModule(...args);};
    const createGain=ctx.createGain.bind(ctx);ctx.createGain=function(){const node=createGain(),gain={id:s.gains.length,contextId:entry.id,events:[]};s.gains.push(gain);for(const name of ['setValueAtTime','linearRampToValueAtTime','cancelScheduledValues']){const native=node.gain[name].bind(node.gain);node.gain[name]=function(...args){gain.events.push({type:name,value:args[0],time:args[1]??args[0],calledAt:performance.now()});return native(...args);};}return node;};
    const createOscillator=ctx.createOscillator.bind(ctx);ctx.createOscillator=function(){const node=createOscillator(),effect={id:s.oscillators.length,contextId:entry.id,startAt:null,audioTime:null,stopTime:null};s.oscillators.push(effect);const start=node.start.bind(node),stop=node.stop.bind(node);node.start=function(time){effect.startAt=performance.now();effect.audioTime=time??ctx.currentTime;return start(time);};node.stop=function(time){effect.stopTime=time??ctx.currentTime;return stop(time);};return node;};
    const decode=ctx.decodeAudioData.bind(ctx);ctx.decodeAudioData=function(data,...rest){
     const copy=data.slice(0),item={id:s.decodes.length,contextId:entry.id,calledAt:performance.now(),sha:null,resolvedAt:null,bufferId:null};s.decodes.push(item);
     crypto.subtle.digest('SHA-256',copy).then(value=>item.sha=Array.from(new Uint8Array(value),v=>v.toString(16).padStart(2,'0')).join(''));
     return decode(data,...rest).then(buffer=>{item.resolvedAt=performance.now();item.bufferId=item.id;item.duration=buffer.duration;buffers.set(buffer,item);return buffer;},error=>{item.error=String(error);throw error;});
    };
    const create=ctx.createBufferSource.bind(ctx);ctx.createBufferSource=function(){
     const node=create(),start=node.start.bind(node),stop=node.stop.bind(node);let item;
     node.start=function(...params){const decoded=buffers.get(node.buffer);item={id:s.sources.length,contextId:entry.id,bufferId:decoded?.id??null,startAt:performance.now(),pointerId:s.pointerUps.at(-1)?.id??null,audioTime:ctx.currentTime,offset:params[1]||0,endedAt:null,stoppedAt:null,...(verifyDuplex?{audioSession:navigator.audioSession.type}:{})};s.sources.push(item);node.addEventListener('ended',()=>item.endedAt=performance.now());return start(...params);};
     node.stop=function(...params){if(item)item.stoppedAt=performance.now();return stop(...params);};return node;
    };
    const createInput=ctx.createMediaStreamSource.bind(ctx);ctx.createMediaStreamSource=function(stream){entry.recording=true;entry.streamId=stream.id;const source=createInput(stream);if(gateUsingAudioGain){const gain=ctx.createGain();gain.gain.value=fixtureGainEnabled?1:0;fixtureGains.push(gain);source.connect(gain);source.connect=(...args)=>gain.connect(...args);const disconnect=source.disconnect.bind(source);source.disconnect=(...args)=>{gain.disconnect();return disconnect(...args);};}return source;};
    const close=ctx.close.bind(ctx);ctx.close=function(){entry.closeCalledAt=performance.now();return close().then(value=>{entry.closedAt=performance.now();return value;});};return ctx;
   }});
  }
  const getUserMedia=navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
  navigator.mediaDevices.getUserMedia=async constraints=>{const effective=fixtureNoProcessing?{...constraints,audio:{...(constraints.audio||{}),echoCancellation:false,noiseSuppression:false,autoGainControl:false}}:fixtureNoiseOff?{...constraints,audio:{...(constraints.audio||{}),noiseSuppression:false}}:constraints;const entry={at:performance.now(),constraints,effectiveConstraints:effective,fixtureProcessingOverride:fixtureNoProcessing?'all-off':fixtureNoiseOff?'noise-only-off':'none',streamId:null,stoppedAt:null};s.microphones.push(entry);try{const stream=await getUserMedia(effective);entry.streamId=stream.id;entry.resolvedAt=performance.now();entry.trackSettings=stream.getAudioTracks().map(track=>track.getSettings());for(const track of stream.getAudioTracks()){if(gateMicrophoneUntilPrompt){if(!gateUsingAudioGain)track.enabled=false;fixtureTracks.push(track);s.microphoneGates.push({trackId:track.id,enabled:false,at:performance.now(),wallMs:Date.now(),reason:'synthetic learner stays quiet before public teacher prompt'});}const stop=track.stop.bind(track);track.stop=function(){entry.stoppedAt=performance.now();return stop();};}return stream;}catch(error){entry.error=String(error);throw error;}};
  const Worklet=window.AudioWorkletNode;if(Worklet)window.AudioWorkletNode=new Proxy(Worklet,{construct(target,args){const node=Reflect.construct(target,args),entry={at:performance.now(),frames:0,bytes:0};s.worklets.push(entry);node.port.addEventListener('message',event=>{entry.frames++;entry.bytes+=event.data?.byteLength||0;});node.port.start();return node;}});
  const play=HTMLMediaElement.prototype.play;HTMLMediaElement.prototype.play=function(){s.htmlAudioPlays++;return play.call(this);};
  const WebSocketNative=window.WebSocket,socketRecords=new WeakMap();window.WebSocket=class extends WebSocketNative{
   constructor(url,...args){super(url,...args);const record={url:String(url),createdAt:performance.now(),closedAt:null,messages:[],controls:[]};socketRecords.set(this,record);s.webSockets.push(record);this.addEventListener('close',()=>record.closedAt=performance.now());this.addEventListener('message',event=>{try{const value=JSON.parse(event.data);record.messages.push({type:value.type,slice_type:value.slice_type,at:performance.now()});}catch(_){}});}
   send(data){if(typeof data==='string'){let value;try{value=JSON.parse(data);}catch(_){}if(value){const record=socketRecords.get(this);record?.controls.push({...value,sentAt:performance.now(),sentWallMs:Date.now(),activeSources:s.sources.filter(source=>source.endedAt===null&&source.stoppedAt===null).map(source=>({id:source.id,bufferId:source.bufferId,sha:s.decodes[source.bufferId]?.sha,startAt:source.startAt}))});}}return super.send(data);}
  };
  const WorkerNative=window.Worker;if(WorkerNative)window.Worker=new Proxy(WorkerNative,{construct(target,args){
   const url=String(args[0]);
   const injectedOom=vadOomFixture&&url.includes('neural-vad-worker')&&!s.workers.some(worker=>worker.injectedOom);
   const mockUrl=injectedOom?URL.createObjectURL(new Blob([`postMessage({type:'error',code:'initialization-oom',message:'VAD setup failed',detail:'RangeError: Out of memory'});self.onmessage=({data})=>{if(data.type==='dispose'){postMessage({type:'disposed'});close();}};`],{type:'application/javascript'})):null;
   const worker=Reflect.construct(target,mockUrl?[mockUrl]:args);
   if(mockUrl)URL.revokeObjectURL(mockUrl);
   const record={url,createdAt:performance.now(),readyAt:null,frames:0,maxProbability:0,frameWindows:[],modelRearms:[],errors:[],terminatedAt:null,injectedOom,resets:[],disposeAt:null,disposedAt:null};s.workers.push(record);
   worker.addEventListener('message',event=>{
    const data=event.data;if(data?.type==='ready'){record.readyAt=performance.now();record.initializationMs=data.initializationMs??null;}
    if(data?.type==='disposed')record.disposedAt=performance.now();
    if(data?.type==='model-rearmed')record.modelRearms.push({...data,at:performance.now(),receivedAtMs:Date.now()});
    if(data?.type==='frame'){
     record.frames++;record.lastCapturedEndSamples=data.capturedEndSamples;record.maxProbability=Math.max(record.maxProbability,data.probability||0);const second=Math.floor(performance.now()/1000);let bucket=record.frameWindows.at(-1);
     if(!bucket||bucket.second!==second){bucket={second,frames:0,generations:[],modelEpochs:[],maxRearmCount:0,rearmReasons:[],maxPrimedFrames:0,maxProbability:0,maxRawProbability:0,maxPcmRms:0,maxPcmPeak:0,minCaptureLagMs:null,maxCaptureLagMs:null,minGain:null,maxGain:null,maxInputRms:0,maxInferenceMs:0};record.frameWindows.push(bucket);}
     bucket.frames++;if(!bucket.generations.includes(data.generation))bucket.generations.push(data.generation);
     if(Number.isFinite(data.modelEpoch)&&!bucket.modelEpochs.includes(data.modelEpoch))bucket.modelEpochs.push(data.modelEpoch);
     bucket.maxRearmCount=Math.max(bucket.maxRearmCount,data.rearmCount||0);bucket.maxPrimedFrames=Math.max(bucket.maxPrimedFrames,data.primedFrames||0);
     if(data.rearmReason&&!bucket.rearmReasons.includes(data.rearmReason))bucket.rearmReasons.push(data.rearmReason);
     if(Number.isFinite(data.capturedEndMs)){const lag=Date.now()-data.capturedEndMs;bucket.minCaptureLagMs=Math.min(bucket.minCaptureLagMs??lag,lag);bucket.maxCaptureLagMs=Math.max(bucket.maxCaptureLagMs??lag,lag);}
     if(Number.isFinite(data.gain)){bucket.minGain=Math.min(bucket.minGain??data.gain,data.gain);bucket.maxGain=Math.max(bucket.maxGain??data.gain,data.gain);}
     bucket.maxInputRms=Math.max(bucket.maxInputRms,data.inputRms||0);bucket.maxInferenceMs=Math.max(bucket.maxInferenceMs,data.inferenceMs||0);
     bucket.maxProbability=Math.max(bucket.maxProbability,data.probability||0);bucket.maxRawProbability=Math.max(bucket.maxRawProbability,data.rawProbability||0);
     if(data.pcm){const view=new DataView(data.pcm);let sum=0,peak=0;for(let i=0;i<view.byteLength;i+=2){const value=view.getInt16(i,true)/32768;sum+=value*value;peak=Math.max(peak,Math.abs(value));}bucket.maxPcmRms=Math.max(bucket.maxPcmRms,Math.sqrt(sum/(view.byteLength/2)));bucket.maxPcmPeak=Math.max(bucket.maxPcmPeak,peak);}
    }
    if(data?.type==='error'){record.errors.push(data.message);record.errorAt=performance.now();}
   });
   const post=worker.postMessage.bind(worker);worker.postMessage=function(data,...rest){
      if(data?.type==='reset')record.resets.push({generation:data.generation,at:performance.now()});
      if(data?.type==='dispose')record.disposeAt=performance.now();
      if(data?.type==='pcm'&&clockSkewMs){data={...data,capturedEndMs:(data.capturedEndMs??Date.now())+clockSkewMs,arrivalMs:(data.arrivalMs??Date.now())+clockSkewMs};record.injectedClockSkewMs=clockSkewMs;}
      return post(data,...rest);
    };const terminate=worker.terminate.bind(worker);worker.terminate=function(){record.terminatedAt=performance.now();return terminate();};return worker;
  }});
 },{fixtureNoProcessing,fixtureNoiseOff,gateMicrophoneUntilPrompt,gateUsingAudioGain:interactive?.openEcho===true,clockSkewMs:interactive?.clockSkewMs??0,captureInitFault,verifyDuplex,vadOomFixture});
 page.on('pageerror',error=>report.pageerrors.push(error.message));page.on('console',msg=>{if(msg.type()==='error')report.consoleErrors.push(msg.text());});
 page.on('response',response=>{if(response.status()>=400)report.failedHttp.push({url:response.url(),status:response.status()});});
 const snapshot=()=>page.evaluate(()=>{const s=window.v4Smoke;return {...s,sources:s.sources.map(source=>({...source,sha:s.decodes[source.bufferId]?.sha}))};});
 const button=name=>page.getByRole('button',{name,exact:true});
 const click=async locator=>{await locator.waitFor({state:'attached',timeout:60000});const box=await locator.boundingBox();assert(box);await page.mouse.click(box.x+box.width/2,box.y+box.height/2);};
 const shot=async name=>{await page.screenshot({path:path.join(output,name+'.png')});report.screenshots.push(name+'.png');};
 const frames=async(label,cap,ms=1000)=>{const start=await page.evaluate(()=>performance.now());await page.waitForTimeout(ms);const state=await snapshot(),end=await page.evaluate(()=>performance.now()),count=state.frameTimes.filter(t=>t>=start&&t<=end).length,fps=count*1000/(end-start);report.frameSamples.push({label,configuredCap:cap,descriptiveOnly:true,drawnFrames:count,milliseconds:end-start,observedSoftwareGpuFps:fps});};
 const waitSource=async(hash,after=0,ended=false)=>{await page.waitForFunction(({hash,after,ended})=>window.v4Smoke.sources.some(item=>item.id>=after&&window.v4Smoke.decodes[item.bufferId]?.sha===hash&&(!ended||(item.endedAt&&!item.stoppedAt))),{hash,after,ended},{timeout:180000});return (await snapshot()).sources.find(item=>item.id>=after&&item.sha===hash&&(!ended||(item.endedAt&&!item.stoppedAt)));};
 const allHashes=lesson=>{const out=new Set();const visit=value=>{if(Array.isArray(value))value.forEach(visit);else if(value&&typeof value==='object'){if(value.audio?.sha256)out.add(value.audio.sha256);Object.values(value).forEach(visit);}};visit(lesson);return [...out];};
 const hotCheck=async record=>{const state=await snapshot();record.hotPathAudioGets=report.audioGets.length-record.audioGetsReady;record.hotPathAudioAttempts=report.blockedAudioGets.length;record.hotPathDecodeCalls=state.decodes.length-record.decodesReady;record.hotPathSampled=true;assert.equal(record.hotPathAudioGets,0,'Post-start audio fetch');assert.equal(record.hotPathAudioAttempts,0,'A blocked hot-path audio fetch was attempted');assert.equal(record.hotPathDecodeCalls,0,'Post-start decode');assert(state.sources.filter(item=>item.id>=record.firstSourceId).every(item=>item.contextId===record.playContextId),'Playback context changed within a course');return state;};
 let lastPlayback=null,cursor=0;
 const select=async lesson=>{frozen=false;await click(button('课程'));await button('关闭').waitFor({state:'attached',timeout:10000});await page.waitForTimeout(500);const before=await snapshot(),socketBefore=report.classSockets.length;await click(button(lesson.title));if(!verifyVadLifecycle)await button('关闭').waitFor({state:'detached',timeout:10000});const first=await waitSource(lesson.steps[0].audio.sha256,before.sources.length);cursor=first.id+1;const state=await snapshot(),earliest=state.sources[before.sources.length];
  if(lastPlayback!==null){assert.equal(first.contextId,lastPlayback,'Playback context was recreated across courses');const oldStreams=before.microphones.filter(m=>!m.stoppedAt&&m.streamId).map(m=>m.streamId);await page.waitForFunction(ids=>ids.every(id=>window.v4Smoke.microphones.some(m=>m.streamId===id&&m.stoppedAt!==null)),oldStreams,{timeout:10000});(report.leaveChecks??=[]).push({sharedPlaybackContextId:first.contextId,oldTracksStopped:true,oldBufferRelease:'covered by StepPlayer/StepAudio unit tests; not inferred from GC'});}
  const expected=allHashes(lesson),decoded=state.decodes.slice(before.decodes.length).filter(item=>item.contextId===first.contextId);const available=state.decodes.filter(item=>item.contextId===first.contextId&&item.resolvedAt<=earliest.startAt);assert(expected.every(hash=>available.some(item=>item.sha===hash)),'First voice began before required lesson/feedback/replay clips decoded or reused');assert(decoded.filter(item=>expected.includes(item.sha)).every(item=>item.resolvedAt<=earliest.startAt));assert.equal(new Set(decoded.map(item=>item.sha)).size,decoded.length,'A course clip decoded twice');
  assert.equal(state.microphones.length-before.microphones.length,1,'Class microphone must prepare once before first voice');assert.equal(report.classSockets.length-socketBefore,1,'One class WebSocket per course');
  const record={id:lesson.id,playContextId:first.contextId,firstSourceId:earliest.id,firstStartAt:earliest.startAt,firstStartWallMs:state.timeOrigin+earliest.startAt,decodedBuffers:decoded.length,preloadedKnownClips:expected.length,decodesReady:state.decodes.length,audioGetsReady:report.audioGets.length,micBefore:before.microphones.length,socketBefore,naturalClips:[],nicknameOpeningObserved:earliest.sha!==first.sha};lastPlayback=first.contextId;frozen=true;return {record,first};};
 try{
  await page.goto(origin+prefix,{waitUntil:'domcontentloaded'});await page.locator('flutter-view').waitFor({state:'attached',timeout:60000});const placeholder=page.locator('flt-semantics-placeholder');if(await placeholder.count())await placeholder.evaluate(e=>e.dispatchEvent(new MouseEvent('click',{bubbles:true})));
  report.capabilities=await page.evaluate(()=>({webgl2:!!document.createElement('canvas').getContext('webgl2'),audioContext:!!window.AudioContext,audioWorklet:!!window.AudioWorkletNode}));
  await page.getByText('hello',{exact:true}).waitFor({state:'attached',timeout:180000});await shot('home-mobile');await frames('welcome original quality',60);
  slow=!interactive?.uiOnly&&!verifyVadLifecycle;if(slow&&!useWebkit){const cdp=await context.newCDPSession(page);await cdp.send('Network.enable');await cdp.send('Network.emulateNetworkConditions',{offline:false,latency:220,downloadThroughput:65536,uploadThroughput:32768,connectionType:'cellular3g'});report.network='CDP slow 3G after model ready; local audio fulfillment also delayed';}else report.network=slow?'Delayed local audio responses after model ready; WebKit has no Chrome CDP':'Unthrottled isolated browser probe';
  if(verifyVadLifecycle){
   const courses=[];
   for(const lesson of lessons){
    const {record}=await select(lesson);
    const lastDemo=lesson.steps.slice(0,lesson.steps.findIndex(step=>step.practice)).filter(step=>step.speech).at(-1);
    const demo=await waitSource(lastDemo.audio.sha256,record.firstSourceId,true);
    const state=await hotCheck(record);
    const workers=state.workers.filter(worker=>worker.url.includes('neural-vad-worker'));
    assert.equal(workers.length,vadOomFixture?2:1,'The page must reuse its successfully initialized VAD Worker');
    const resident=workers.at(-1);
    assert(resident.readyAt!==null&&resident.terminatedAt===null&&resident.frames>0);
    const courseMic=state.microphones[record.micBefore];
    const firstDecode=state.decodes.find(entry=>entry.contextId===record.playContextId);
    assert(resident.readyAt<=courseMic.at&&courseMic.resolvedAt<=record.firstStartAt);
    assert(resident.readyAt<=firstDecode.calledAt,'VAD initialization overlapped lesson decoding');
    if(vadOomFixture){
     const failed=workers[0];
     assert(failed.injectedOom&&failed.errorAt!==undefined&&failed.terminatedAt!==null);
     assert(failed.terminatedAt<=resident.createdAt&&resident.createdAt-failed.errorAt>=285,'WASM retry must follow worker cleanup and a short backoff');
    }
    courses.push({id:lesson.id,firstVoiceAt:record.firstStartAt,demoEndedAt:demo.endedAt,micAt:courseMic.at,frames:resident.frames});
    report.sessions.push(record);
   }
   report.vadLifecycle={courses,syntheticOom:vadOomFixture};
  }
  if(rapidProbe){
   const {record}=await select(lessons[0]);
   const right=await button('跳过当前小段').boundingBox(),left=await button('返回上一小段').boundingBox();assert(right&&left);
   const start=await page.evaluate(()=>performance.now());
   for(let i=0;i<40;i++){const box=i%2===0?right:left;await page.mouse.click(box.x+box.width/2,box.y+box.height/2);await page.waitForTimeout(80);}
   await page.waitForTimeout(1000);const state=await hotCheck(record),end=await page.evaluate(()=>performance.now());
   const pointers=state.pointerUps.filter(item=>item.at>=start&&item.at<=end),sources=state.sources.filter(item=>item.startAt>=start&&item.startAt<=end);
   const latencies=pointers.map(pointer=>{const source=sources.find(item=>item.pointerId===pointer.id&&item.startAt>=pointer.at);return {pointerId:pointer.id,trusted:pointer.trusted,delayMs:source?source.startAt-pointer.at:null,bufferId:source?.bufferId??null};});
   report.rapidProbe={requestedClicks:40,capturedPointerUps:pointers.length,responded:latencies.filter(item=>item.delayMs!==null).length,latencies,actualPointerIntervals:pointers.slice(1).map((item,i)=>item.at-pointers[i].at),loopDelays:state.loopDelays.filter(item=>item.at>=start&&item.at<=end),longTasks:state.longTasks.filter(item=>item.at>=start&&item.at<=end),record};
   assert.equal(pointers.length,40);assert(latencies.at(-1).delayMs!==null,'Latest arrow did not start its cached source');report.sessions.push(record);await shot('rapid-arrows');
   console.log(JSON.stringify({stage:'rapid-coordinate-burst',clicks:pointers.length,responded:report.rapidProbe.responded,lastDelayMs:latencies.at(-1).delayMs}));
  }
  if(faultMode){
   const lesson=lessons[0],{record}=await select(lesson);
   if(captureInitFault){
    let state=await snapshot();assert(state.microphones[0]?.stoppedAt!==null,'Failed Worklet leaked its actual MediaStream track');
    assert(state.contexts.some(c=>c.injectedWorkletFailureAt&&c.closedAt),'Failed Worklet leaked its AudioContext');
    const firstPractice=lesson.steps.findIndex(s=>s.practice);for(let i=0;i<firstPractice;i++){await click(button('跳过当前小段'));await page.waitForTimeout(90);}
    await page.waitForFunction(()=>window.v4Smoke.microphones.length>=2&&window.v4Smoke.worklets.some(w=>w.frames>2),null,{timeout:12000});
    state=await snapshot();assert(state.microphones[0].stoppedAt<state.microphones[1].resolvedAt,'Replacement opened before old microphone was stopped');
    report.captureInitFailure={verified:true,actualTrackStopped:true,contextClosed:true,replacementCaptureProducedPcm:true,microphoneStarts:state.microphones.length};
    if(handshakeFault){
      const since=report.classSockets.length,at=Date.now();blockApplicationHandshake=true;
      await activeMockSocket.close({code:1011,reason:'Isolated handshake test'});
      await page.getByText('网络连接未恢复，请点右箭头重试',{exact:true}).waitFor({state:'attached',timeout:18000});
      const elapsed=Date.now()-at,blocked=report.classSockets.slice(since);assert(blocked.length>=3);assert(blocked.every(s=>s.applicationHandshakeSuppressed&&s.binaryBytes===0),'TCP-open socket without application connected admitted PCM');
      assert(elapsed<17500,'Missing application handshake never reached a bounded retry state');
      blockApplicationHandshake=false;await click(button('跳过当前小段'));
      await page.waitForFunction(()=>window.v4Smoke.webSockets.at(-1)?.messages.some(m=>m.type==='connected'),null,{timeout:8000});
      report.applicationHandshake={verified:true,missingConnectedAttempts:blocked.length,boundedVisibleRetryMs:elapsed,pcmBeforeAuthenticatedApplicationReady:0,originalArrowRecovered:true};
    }

   }
   if(playbackStall){
    const at=Date.now();await page.evaluate(()=>window.v4SetPlaybackFault(true));
    await page.getByText('声音暂时未能加载，请重试本段',{exact:true}).waitFor({state:'attached',timeout:8500});
    const boundedMs=Date.now()-at;assert(boundedMs<8000,'Stalled context never reached a bounded retry state');
    await page.evaluate(()=>window.v4SetPlaybackFault(false));const before=(await snapshot()).sources.length;await click(button('跳过当前小段'));
    await page.waitForFunction(n=>window.v4Smoke.sources.length>n,before,{timeout:6000});
    report.playbackStall={verified:true,injected:'Actual playback AudioContext suspended; resume promise test-only held',boundedErrorMs:boundedMs,originalArrowRecovered:true};
   }
   await hotCheck(record);report.sessions.push(record);await shot('fault-recovery');
  }
  if(interactive){
   const lesson=lessons.find(lesson=>lesson.id===interactive.lessonId);assert(lesson);assert(option('--mic-wav'),'An interaction test needs an explicitly named microphone WAV fixture');
   const {record}=await select(lesson);const targetIndex=lesson.steps.findIndex(step=>step.id===interactive.startStepId);assert(targetIndex>=0);
   let targetEntrySourceId=(await snapshot()).sources.length;
   const targetStep=lesson.steps[targetIndex],targetContext=targetStep.board.context;
   const targetLabel=targetContext?`${targetContext.speaker}: "${targetContext.en}" · ${targetContext.zh}`:targetStep.board.en;
   let targetFound=false;
   for(let i=0;i<=lesson.steps.length;i++){
    if(await page.getByText(targetLabel,{exact:true}).count()) {targetFound=true;break;}
    targetEntrySourceId=(await snapshot()).sources.length;
    await click(button('跳过当前小段'));
    // Flutter commits accessibility nodes after the frame. Do not click past
    // a newly reached open turn while its semantics are still in flight.
    await page.getByText(targetLabel,{exact:true}).last().waitFor({state:'attached',timeout:700}).catch(()=>{});
   }
   assert(targetFound,'Could not navigate to the actual target board before summary');
   console.log(JSON.stringify({stage:'target-board',stepId:targetStep.id,label:targetLabel}));
   scenarioArmed=true;
   if(gateMicrophoneUntilPrompt&&!interactive.openEcho){const hash=lesson.steps[targetIndex].audio?.sha256;assert(hash,'Gated microphone fixture must enter a teacher audio step');await waitSource(hash,record.firstSourceId);await page.evaluate(hash=>window.v4ArmMicrophoneFixture(hash),hash);}
   if(interactive.openEcho){
    const current=lesson.steps[targetIndex],practice=current.practice;assert.equal(practice.mode,'open');
    const contextClip=lesson.replyClips[practice.contextClipId],promptClip=lesson.replyClips[practice.promptClipId];assert(contextClip&&promptClip);
    const contextVoice=await waitSource(contextClip.audio.sha256,targetEntrySourceId,true),promptVoice=await waitSource(promptClip.audio.sha256,contextVoice.id+1,true);
    assert(contextVoice.endedAt&&!contextVoice.stoppedAt&&promptVoice.endedAt&&!promptVoice.stoppedAt,'Dialogue context and Chinese prompt must play completely');assert(promptVoice.audioTime>=contextVoice.audioTime+contextClip.audio.duration-1/48000,'Chinese handoff interrupted context voice on the actual AudioContext sample clock');
    const promptLabel=current.board.en,contextLabel=`${current.board.context.speaker}: "${current.board.context.en}" · ${current.board.context.zh}`;
    await page.getByText(promptLabel,{exact:true}).last().waitFor({state:'attached'});await page.getByText(contextLabel,{exact:true}).last().waitFor({state:'attached'});await shot('open-before-answer');
    const promptBox=await page.getByText(promptLabel,{exact:true}).last().boundingBox(),contextBox=await page.getByText(contextLabel,{exact:true}).last().boundingBox();assert(promptBox&&contextBox);
    const contextLineLimit=answerPrefix==='正确答案'?2:1;
    assert(promptBox.height>contextBox.height/contextLineLimit*1.2,'Answer slot is not visually more prominent than one context line');
    assert.equal(report.gradeRequests.filter(x=>!x.held).length,0,'Synthetic learner spoke before complete open-turn context');
    await page.evaluate(()=>window.v4SetMicrophoneFixtureEnabled(true));
    const echoFixture=interactive.turns[current.id][0];await page.getByText(echoFixture.hint,{exact:true}).waitFor({state:'attached',timeout:25000});
    await page.evaluate(()=>window.v4SetMicrophoneFixtureEnabled(false));
    const answer=page.locator('[flt-semantics-identifier="guided-model-answer"]');await answer.waitFor({state:'attached',timeout:5000});assert.equal((await answer.innerText()).trim(),`${answerPrefix}: "${practice.modelAnswers[0]}"`);await page.waitForTimeout(400);
    const samples=[];for(let i=0;i<6;i++){const box=await answer.boundingBox();assert(box);const name='open-echo-green-'+i+'.png',png=await page.screenshot({path:path.join(output,name)});report.screenshots.push(name);const pixels=greenTextPixels(png,box);assert(pixels.count>=8,'Model answer has no rendered green text');samples.push({at:Date.now(),...pixels});if(i<5)await page.waitForTimeout(650);}
    const brightness=samples.map(s=>s.meanRGB.reduce((sum,c)=>sum+c,0));assert(Math.max(...brightness)-Math.min(...brightness)>2,'Persistent green answer did not visibly breathe');
    const echoRequest=report.gradeRequests.find(x=>!x.held&&x.input.stepId===current.id&&x.fixture.source==='context_echo');assert(echoRequest&&echoRequest.fixture.showModelAnswer===true,'Context-echo response was not delivered');assert.equal(echoRequest.fixture.passed,false);assert.equal(echoRequest.earlyAtStart,false);assert(echoRequest.clientStart.sentAt>=promptVoice.endedAt,'Open capture began before context and Chinese prompt completed');
    report.openEcho={verified:true,fixtureDriven:true,realSafariPhone:false,primaryPrompt:promptLabel,weakContext:contextLabel,promptBox,contextBox,contextVoice,promptVoice,orderedComplete:true,echoSource:echoRequest.fixture.source,echoTranscriptFixture:echoFixture.transcript,targetedHint:echoFixture.hint,showModelAnswerReturned:true,modelAnswer:practice.modelAnswers[0],persistentGreenSamples:samples,breathingBrightnessRange:Math.max(...brightness)-Math.min(...brightness),waitedAcrossFullBreathingCycleMs:samples.at(-1).at-samples[0].at};
    if(interactive.untilSummary)await page.evaluate(()=>window.v4SetMicrophoneFixtureEnabled(true));
   }
   if(interactive.untilSummary){await page.getByText('本次实际表现',{exact:true}).waitFor({state:'attached',timeout:interactive.durationMs??180000});await page.waitForTimeout(3500);}else await page.waitForTimeout(interactive.durationMs??25000);const state=await hotCheck(record);
   report.interaction={fixture:option('--scenario'),micWave:option('--mic-wav'),gradingCalls:report.gradeRequests.length,sources:state.sources.slice(record.firstSourceId),workerSpeechProbabilities:state.workers.map(w=>({max:w.maxProbability,frames:w.frames})),mocked:true};
   assert(report.gradeRequests.length>0,'Real neural VAD / fixture microphone did not reach a grading request');
   if(interactive.expectedPlayedHashes)for(const hash of interactive.expectedPlayedHashes)assert(report.interaction.sources.some(source=>source.sha===hash),'Expected cached feedback was not actually played: '+hash);
   const consumed=report.gradeRequests.filter(request=>!request.held);report.interaction.consumedTurns=consumed.map(request=>({stepId:request.input.stepId,transcript:request.fixture.transcript,passed:request.fixture.passed,confirmed:request.fixture.confirmed??true,earlyAtStart:request.earlyAtStart,at:request.at}));
   if(interactive.halfDuplex){
    const starts=report.classSockets.flatMap(s=>s.controls).filter(c=>c.type==='start');
    assert(starts.length>0&&consumed.some(g=>g.fixture.passed),'No post-demo answer was observed');
    const clientStarts=state.webSockets.flatMap(s=>s.controls??[]).filter(c=>c.type==='start');
    assert(starts.every(c=>c.early===false)&&clientStarts.length===starts.length&&clientStarts.every(c=>c.activeSources.length===0),'Capture started during teacher playback');
    assert(consumed.every(g=>g.earlyAtStart===false),'Teacher playback gained a passing response');
    const demo=lesson.steps.find(s=>s.id===interactive.finalDemoStepId),first=consumed.find(g=>g.input.stepId===interactive.answerStepId);
    const played=state.sources.filter(s=>s.sha===demo.audio.sha256&&s.endedAt&&s.startAt+state.timeOrigin<first.at).at(-1);
    assert(played&&first.clientStart.sentAt>=played.endedAt,'Answer began before the final demonstration ended');
    report.halfDuplex={verified:true,fixtureDriven:true,realSafariPhone:false,teacherAudioUsedAsSyntheticMicrophone:true,cloudStarts:starts.length,cloudStartsDuringTeacher:0,allEarlyFlagsFalse:true,finalDemoEndedAt:played.endedAt,firstAnswerStartedAt:first.clientStart.sentAt,passedAfterDemo:true,residentMicrophoneStarts:state.microphones.length-record.micBefore};
   }
   report.interaction.actualEarlyPasses=consumed.filter(request=>request.fixture.passed&&request.earlyAtStart===true).length;
   if(interactive.minEarlyPassed)assert(report.interaction.actualEarlyPasses>=interactive.minEarlyPassed,'Actual VAD onset during teacher playback was not observed for enough passing responses');
   for(const expected of interactive.expectedGradeOutcomes??[])assert(consumed.some(request=>request.input.stepId===expected.stepId&&request.fixture.passed===expected.passed&&(expected.confirmed===undefined||(request.fixture.confirmed??true)===expected.confirmed)&&(!expected.redWords||expected.redWords.every(word=>request.fixture.redWords?.includes(word)))),'Scripted grading outcome was not reached: '+JSON.stringify(expected));
   const correction=consumed.find(request=>request.fixture.redWords?.includes('pen'));if(correction){const start=correction.at-state.timeOrigin,guideHashes=new Set((lesson.feedback.wordCorrection??[]).map(clip=>clip.audio.sha256)),guide=state.sources.find(source=>source.startAt>=start&&guideHashes.has(source.sha)),example=guide&&state.sources.find(source=>source.id===guide.id+1);assert(guide&&guide.endedAt&&!guide.stoppedAt,'Pen correction guide did not play to completion');assert(example?.sha===lesson.replays['pen.'].audio.sha256&&example.endedAt&&!example.stoppedAt,'Correction did not seamlessly follow with cached isolated pen voice');report.interaction.penCorrection={guide,example,orderedComplete:true};}
   if(interactive.untilSummary){
    const review=page.getByText(interactive.review,{exact:true});await review.waitFor({state:'attached',timeout:5000});report.interaction.summaryReviewVisible=true;
    if(interactive.compactSummary){
     const pending=page.getByText(/待复习：/);await pending.waitFor({state:'attached'});
     const viewport=page.viewportSize();assert.equal(viewport.width,844);assert.equal(viewport.height,310);
     const before=await review.boundingBox();assert(before&&before.height>=30,'Two-sentence review has no full text height');
     // Scroll the summary itself, leaving the outer arrows in their fixed lane.
     await page.mouse.move(before.x+Math.min(40,before.width/2),Math.min(220,before.y+10));await page.mouse.wheel(0,500);await page.waitForTimeout(400);
     const after=await review.boundingBox();assert(after&&after.y+after.height<=264,'Review final line remains clipped below the summary viewport');
     await shot('compact-summary-complete');
     report.compactSummary={verified:true,viewport,reviewBefore:before,reviewAfter:after,pendingReviewPresent:true,wholeSummaryScroll:true,realSafariPhone:false};
    }
   }
   if(interactive.expectedCorrection){
     const wanted=interactive.expectedCorrection,correction=consumed.find(x=>x.input.stepId===wanted.stepId&&x.fixture.redWords?.includes(wanted.word));assert(correction,'No target word correction reached');
     const after=correction.at-state.timeOrigin,guideHashes=[...(lesson.feedback.wordFocus??[]),...(lesson.feedback.wordCorrection??[])].map(x=>x.audio.sha256);
     const guide=state.sources.find(s=>s.startAt>=after&&guideHashes.includes(s.sha)),word=guide&&state.sources.find(s=>s.id===guide.id+1),full=word&&state.sources.find(s=>s.id===word.id+1);
     assert(guide?.endedAt&&!guide.stoppedAt,'Cached word-focus guide was cut');assert(word?.sha===wanted.wordSha&&word.endedAt&&!word.stoppedAt,'Isolated word cut or wrong');assert(full?.sha===wanted.fullSha&&full.endedAt&&!full.stoppedAt,'Full target was not played after word');
     report.interaction.correction={guide,word,full,orderedComplete:true};
   }
   if(interactive.dropDuringCorrection){assert.deepEqual(report.injectionErrors,[]);assert.equal(report.injectedDisconnects.length,1);assert(report.classSockets.length>=2,'Socket did not reconnect');assert.equal(state.microphones.length-record.micBefore,1,'Network recovery restarted the resident mic');const lost=report.injectedDisconnects[0].at;assert(consumed.some(x=>x.at>lost&&x.fixture.passed),'No real neural utterance scored after reconnect');report.interaction.recoveredWithResidentMic=true;}
   if(interactive.clockSkewMs){assert(state.workers.some(w=>w.injectedClockSkewMs===interactive.clockSkewMs));assert(state.workers.every(w=>Number.isInteger(w.lastCapturedEndSamples)&&w.lastCapturedEndSamples>0),'Worker lacks a real sample timeline');report.interaction.clockSkewMs=interactive.clockSkewMs;}

   report.singlePcmUpload={verified:report.gradeRequests.length>0,judgeRequests:report.gradeRequests.length,webSocketBytes:report.classSockets.reduce((sum,s)=>sum+s.binaryBytes,0),secondAudioUploadCount:report.gradeRequests.filter(g=>'audio'in g.input).length};assert.equal(report.singlePcmUpload.secondAudioUploadCount,0);
   const beforeOverlay=await snapshot();await click(button('设置'));await button('关闭我的').waitFor({state:'attached'});await page.waitForTimeout(250);await click(button('关闭我的'));await page.waitForTimeout(500);const afterOverlay=await snapshot();
   report.overlayResume={verified:true,microphoneStartsBefore:beforeOverlay.microphones.length,microphoneStartsAfter:afterOverlay.microphones.length};assert.equal(beforeOverlay.microphones.length,afterOverlay.microphones.length,'Short settings overlay restarted native capture');
   report.sessions.push(record);await shot('interaction-evidence');
  }
  if(interactive?.coverRapid){
   await page.evaluate(()=>window.v4SetMicrophoneFixtureEnabled(false));const lesson=lessons[0],{record}=await select(lesson);await click(button('跳过当前小段'));await page.waitForTimeout(350);
   const right=await button('跳过当前小段').boundingBox(),left=await button('返回上一小段').boundingBox();assert(right&&left);const start=await page.evaluate(()=>performance.now());
   for(let i=0;i<40;i++){const box=i%2===0?right:left;await page.mouse.click(box.x+box.width/2,box.y+box.height/2);await page.waitForTimeout(80);}await page.waitForTimeout(300);
   const state=await hotCheck(record),pointers=state.pointerUps.filter(p=>p.at>=start),sources=state.sources.filter(s=>s.startAt>=start),latencies=pointers.map(p=>{const source=sources.find(s=>s.pointerId===p.id&&s.startAt>=p.at);return {trusted:p.trusted,delayMs:source?source.startAt-p.at:null};});assert.equal(pointers.length,40);assert(latencies.at(-1).delayMs!==null);report.rapidProbe={requestedClicks:40,responded:latencies.filter(p=>p.delayMs!==null).length,latencies,record};report.sessions.push(record);await shot('rapid-after-open-echo');
  }
  const selectedLessons=interactive?.coverNatural?lessons:interactive||rapidProbe||stressOnly||faultMode||verifyVadLifecycle?[]:lessonOption?lessons.filter(item=>lessonOption.split(',').includes(item.id)):keyOnly?lessons.slice(0,1):remainingOnly?lessons.slice(1):lessons;
  for(let li=0;li<selectedLessons.length;li++){
   const lesson=selectedLessons[li],{record,first}=await select(lesson);console.log(JSON.stringify({stage:'all-decoded-before-play',id:lesson.id,buffers:record.decodedBuffers,knownClips:record.preloadedKnownClips,contextId:record.playContextId}));
   if(li===0)await frames('narration original quality',60,700);
   let next=first.id;
   for(let i=0;i<lesson.steps.length;i++){
    const step=lesson.steps[i];
    if(step.speech){const source=await waitSource(step.audio.sha256,next,true);next=source.id+1;cursor=next;record.naturalClips.push({stepId:step.id,...source});if(record.naturalClips.length%10===0)console.log(JSON.stringify({stage:'natural-memory-play',id:lesson.id,played:record.naturalClips.length}));}
    else if(step.practice){if(step.practice.mode==='open'){await page.getByText(`${answerPrefix}: "${step.practice.modelAnswers[0]}"`,{exact:true}).last().waitFor({state:'attached',timeout:10000});if(li===0&&step.id===lesson.steps.find(item=>item.practice?.mode==='open').id)await frames('waiting keeps original animation budget',60,700);}await click(button('跳过当前小段'));}
   }
   await page.getByText('本次实际表现',{exact:true}).waitFor({state:'attached',timeout:10000});
   const closing=[...(lesson.feedback?.closing??[]),...(addressPack.clips.closing??[])].map(clip=>clip.audio.sha256),lastNatural=record.naturalClips.at(-1).id;
   await page.waitForFunction(({closing,last})=>window.v4Smoke.sources.some(source=>source.id>last&&closing.includes(window.v4Smoke.decodes[source.bufferId]?.sha)&&source.endedAt&&!source.stoppedAt),{closing,last:lastNatural},{timeout:15000});record.closingPlayed=true;
   const hadCapture=report.classSockets.slice(record.socketBefore).some(socket=>socket.controls.some(control=>control.type==='start'));
   if(hadCapture){await page.getByText(reviewFor(lesson.id),{exact:true}).waitFor({state:'attached',timeout:5000});record.reviewUiOnlyMock=true;}
   else{assert(!report.reviewRequests.some(request=>request.input.lessonId===lesson.id&&request.at>=record.firstStartWallMs),'A silent course invented a server session for review');record.optionalReviewOmittedWithoutSealedSession=true;}
   await hotCheck(record);await shot(lesson.id+'-summary');if(li===0)await frames('summary keeps original animation budget',60);
   const before=(await snapshot()).microphones.length;assert.equal(before-record.micBefore,1,'Microphone stream was reopened between rounds');record.microphoneCalls=before-record.micBefore;assert.equal(report.classSockets.length-record.socketBefore,1);record.classWebSockets=1;
   const state=await hotCheck(record);record.sources=state.sources.filter(item=>item.id>=record.firstSourceId);record.buffersReused=true;
   if(verifyDuplex){
    const micAt=state.microphones[record.micBefore].at;
    const enabled=state.audioSessionTransitions.filter(event=>event.after==='play-and-record'&&event.at<=micAt).at(-1);
    assert(enabled&&enabled.before==='auto'&&enabled.at<=micAt&&micAt<=record.firstStartAt,'Duplex must be established before capture preparation and first voice');
    assert(record.sources.every(source=>source.audioSession==='play-and-record'),'Teacher played outside the resident duplex session');
    assert.equal(state.audioSessionTransitions.at(-1),enabled,'The first waiting step or a later turn switched the audio session');
    record.duplexSession={browserFixture:true,enabledAt:enabled.at,micAt,firstVoiceAt:record.firstStartAt,turnTimeSwitches:0};
   }
   report.sessions.push(record);console.log(JSON.stringify({stage:'course-complete-offline-audio',id:lesson.id,naturalClips:record.naturalClips.length,microphoneCalls:record.microphoneCalls,duplex:record.duplexSession}));
  }
  if(!interactive&&!remainingOnly&&!rapidProbe&&!naturalOnly&&!faultMode&&!verifyVadLifecycle){
  // A separate stress selection gets one fresh course context, then remains fully in memory.
  const lesson=lessons[0],{record}=await select(lesson);report.stress={rapidArrowClicks:0,previews:[],record};
  if(stressOnly||measureRapid){
   await click(button('跳过当前小段'));await page.waitForTimeout(1000);
   assert(await button('返回上一小段').isEnabled(),'Left arrow did not enable before audio-only burst');
   const right=await button('跳过当前小段').boundingBox(),left=await button('返回上一小段').boundingBox();assert(right&&left);
   const start=await page.evaluate(()=>performance.now());
   for(let i=0;i<40;i++){const box=i%2===0?right:left;await page.mouse.click(box.x+box.width/2,box.y+box.height/2);await page.waitForTimeout(80);}
   await page.waitForTimeout(300);const state=await hotCheck(record),end=await page.evaluate(()=>performance.now()),pointers=state.pointerUps.filter(item=>item.at>=start&&item.at<=end),sources=state.sources.filter(item=>item.startAt>=start&&item.startAt<=end);
   report.rapidProbe={requestedClicks:40,capturedPointerUps:pointers.length,alternatingSpeechStepIds:[lesson.steps[1].id,lesson.steps[2].id],latencies:pointers.map((pointer,i)=>{const source=sources.find(item=>item.pointerId===pointer.id&&item.startAt>=pointer.at);return {pointerId:pointer.id,trusted:pointer.trusted,expectedSha:lesson.steps[i%2===0?2:1].audio.sha256,observedSha:source?.sha??null,delayMs:source?source.startAt-pointer.at:null};}),actualPointerIntervals:pointers.slice(1).map((item,i)=>item.at-pointers[i].at),loopDelays:state.loopDelays.filter(item=>item.at>=start&&item.at<=end),longTasks:state.longTasks.filter(item=>item.at>=start&&item.at<=end)};
   assert.equal(pointers.length,40);assert(report.rapidProbe.latencies.at(-1).delayMs!==null);console.log(JSON.stringify({stage:'coordinate-burst-complete',pointers:pointers.length,started:report.rapidProbe.latencies.filter(item=>item.delayMs!==null).length}));
  }
  for(let i=0;i<24;i++){await click(button('跳过当前小段'));await click(button('返回上一小段'));report.stress.rapidArrowClicks+=2;}
  const sentenceReplay=page.getByRole('button',{name:/复读整句/}).first();
  for(let i=0;i<45&&!await sentenceReplay.count();i++){await click(button('跳过当前小段'));await page.waitForTimeout(80);}
  assert(await sentenceReplay.count(),'No sentence replay reachable');
  let baseline=(await snapshot()).sources.length;await click(sentenceReplay);await page.waitForFunction(n=>window.v4Smoke.sources.length>n,baseline,{timeout:10000});report.stress.previews.push('sentence');await hotCheck(record);
  for(let i=0;i<70;i++){
   if(await button('查看完整词表下一页').count())break;
   const next=button('跳过当前小段');if(!await next.count()){await page.waitForTimeout(100);continue;}
   try{await next.waitFor({state:'attached',timeout:1200});const box=await next.boundingBox({timeout:1200});if(box)await page.mouse.click(box.x+box.width/2,box.y+box.height/2);}catch(error){if(!await button('查看完整词表下一页').count())throw error;}
   await page.waitForTimeout(120);
  }
  await button('查看完整词表下一页').waitFor({state:'attached',timeout:10000});
  if(!await page.getByText('本次实际表现',{exact:true}).count())await click(button('查看总结或上一页词表'));
  await page.getByText('本次实际表现',{exact:true}).waitFor({state:'attached',timeout:10000});await click(button('查看完整词表下一页'));
  baseline=(await snapshot()).sources.length;await click(page.getByText('pen',{exact:true}).last());await page.waitForFunction(n=>window.v4Smoke.sources.length>n,baseline,{timeout:10000});report.stress.previews.push('word');
  await page.waitForTimeout(1400);baseline=(await snapshot()).sources.length;await click(page.getByRole('button',{name:/^试听音标 /}).first());await page.waitForFunction(n=>window.v4Smoke.sources.length>n,baseline,{timeout:10000});report.stress.previews.push('IPA');await page.waitForTimeout(1200);
  await hotCheck(record);report.stress.record=record;report.stress.noNewAudioGets=true;report.stress.noNewDecodes=true;await shot('stress-vocabulary');
  await click(button('查看总结或上一页词表'));await click(button('设置'));await button('关闭我的').waitFor({state:'attached'});await shot('settings');await click(button('关闭我的'));
  }
  for(const viewport of [{width:1280,height:720},{width:932,height:430}]){await page.setViewportSize(viewport);await page.waitForTimeout(250);await shot('summary-'+viewport.width);}
  report.telemetry=await snapshot();assert(report.telemetry.sources.every(item=>item.bufferId!==null),'A source played an unknown uncached buffer');assert.equal(report.blockedAudioGets.length,0);assert.deepEqual(report.unexpected,[]);assert.deepEqual(report.pageerrors,[]);assert.deepEqual(report.failedHttp,[]);assert.deepEqual(report.consoleErrors,[]);assert.deepEqual(report.legacyLiveHttp,[]);assert.deepEqual(report.ipNetworkRequests,[],'Canonical WWW requested an IP origin');const expectedWsOrigin=origin.replace(/^https:/,'wss:');assert(report.telemetry.webSockets.every(socket=>{const url=new URL(socket.url);return url.origin===expectedWsOrigin&&url.pathname==='/api/auth/guided/live'&&!url.search&&!url.hash;}),'Class WebSocket must use the exact canonical WSS origin and route');assert.equal(report.telemetry.htmlAudioPlays,0,'Trial played legacy HTMLAudio');
  report.playbackContextIds=[...new Set(report.telemetry.sources.map(source=>source.contextId))];assert.equal(report.playbackContextIds.length,1,'The class recreated its playback context');
  report.linearFadeOuts=report.telemetry.gains.flatMap(gain=>gain.events.flatMap((event,i)=>event.type==='linearRampToValueAtTime'&&event.value===0&&i>0?[{contextId:gain.contextId,durationSeconds:event.time-gain.events[i-1].time}]:[])).filter(event=>Math.abs(event.durationSeconds-.045)<.002);if(report.telemetry.sources.some(source=>source.stoppedAt!==null))assert(report.linearFadeOuts.length>0,'Interrupted audio did not schedule a real 45 ms gain fade');
  report.mixing={oscillators:report.telemetry.oscillators.length,observed:report.telemetry.oscillators.length>0,reason:report.telemetry.oscillators.length?'A correct-answer feedback tone was rendered':'Silent natural/stress flow does not manufacture a correct answer.'};
  report.neuralInference=report.telemetry.workers.filter(worker=>worker.url.includes('neural-vad-worker')&&!worker.injectedOom).map(worker=>({ready:worker.readyAt!==null,frames:worker.frames,maxProbability:worker.maxProbability,errors:worker.errors}));assert(report.neuralInference.length>0);assert(report.neuralInference.some(worker=>worker.ready&&worker.frames>0&&worker.errors.length===0));assert(report.neuralInference.every(worker=>worker.errors.length===0));
  const played=new Set(report.telemetry.sources.map(source=>source.sha));report.cachedFeedbackPlayback=Object.fromEntries(Object.entries(lessons[0].feedback).map(([category,pool])=>[category,(Array.isArray(pool)?pool:Object.values(pool)).filter(clip=>played.has(clip.audio.sha256)).map(clip=>clip.id)]));report.nicknamePlayback=Object.fromEntries(Object.entries(addressPack.clips).map(([category,pool])=>[category,pool.some(clip=>played.has(clip.audio.sha256))]));
  if(interactive?.expectedCategories)for(const category of interactive.expectedCategories)assert(report.cachedFeedbackPlayback[category]?.length,'Expected cached feedback category was not actually played: '+category);
  if(interactive?.expectedNameMoments)for(const category of interactive.expectedNameMoments)assert(report.nicknamePlayback[category],'Expected ready nickname moment was not actually played: '+category);
  if(interactive?.nicknamePack==='empty'){assert(!report.audioGets.some(item=>item.nickname),'Empty nickname fixture unexpectedly requested a nickname audio');assert(Object.values(report.nicknamePlayback).every(value=>!value),'Empty nickname fixture played a personal clip');report.nicknameEmptyFallback={httpStatus:200,noPersonalAudio:true,configuredEarlyPool:lessons[0].feedback.early.length};assert(report.nicknameEmptyFallback.configuredEarlyPool>=11);}
  await click(button('设置'));const leave=button('退出登录');await leave.scrollIntoViewIfNeeded();await click(leave);await page.waitForFunction(id=>window.v4Smoke.contexts[id].closedAt!==null,report.playbackContextIds[0],{timeout:10000});report.finalLeave={lastPlaybackContextClosed:true};
  if(verifyVadLifecycle){
   const residentOf=state=>state.workers.filter(worker=>worker.url.includes('neural-vad-worker')).at(-1);
   assert.equal(residentOf(await snapshot()).terminatedAt,null,'Classroom teardown disposed the page Worker');
   await page.evaluate(()=>{
    window.dispatchEvent(new Event('beforeunload'));
    window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}));
   });
   await page.waitForFunction(()=>window.v4Smoke.workers.filter(worker=>worker.url.includes('neural-vad-worker')).at(-1).terminatedAt!==null);
   const worker=residentOf(await snapshot());
   assert(worker.disposeAt!==null&&worker.disposedAt!==null&&worker.disposedAt<=worker.terminatedAt);
   assert(new Set(worker.resets.map(reset=>reset.generation)).size>=report.vadLifecycle.courses.length);
   report.vadLifecycle.resident=worker;
  }
  const observations=[...report.sessions,...(report.stress?.record?[report.stress.record]:[]),...(report.rapidProbe?.record?[report.rapidProbe.record]:[])];
  report.hotPathSampled=observations.length>0&&observations.every(item=>item.hotPathSampled===true);report.hotPathAudioGets=observations.reduce((sum,item)=>sum+item.hotPathAudioGets,0);report.hotPathAudioAttempts=observations.reduce((sum,item)=>sum+item.hotPathAudioAttempts,0);report.hotPathDecodeCalls=observations.reduce((sum,item)=>sum+item.hotPathDecodeCalls,0);assert(report.hotPathSampled);if(local)assert.equal(report.loadedMainSha256,report.mainSha256);report.passed=true;
 }catch(error){report.passed=false;report.failure=error.stack||String(error);report.telemetry=await snapshot().catch(()=>null);report.buttons=await page.getByRole('button',{includeHidden:true}).evaluateAll(nodes=>nodes.map(n=>n.textContent)).catch(()=>[]);await shot('failure').catch(()=>{});throw error;}
 finally{
  const outputReport=JSON.parse(JSON.stringify(report,(key,value)=>{
    if(['captureId','sessionId','serverTurnId','turnId','pcmSha256','transcript','asrTranscript','studentTranscript','text','nickname','phoneMasked','streamId','trackId','deviceId','groupId','trackSettings','pcmHash','attemptId'].includes(key))return undefined;
    if(key==='url'&&typeof value==='string'){try{const u=new URL(value);return u.origin+u.pathname;}catch{return value;}}
    if(key==='input')return value?{protocol:value.protocol,lessonId:value.lessonId,stepId:value.stepId,hasSecondAudio:Object.hasOwn(value,'audio'),requestKind:'sealed-receipt-only'}:value;
    return value;
  }));
  fs.writeFileSync(path.join(output,'report.json'),JSON.stringify(outputReport,null,2)+'\n');await context.close();await browser.close();}
 console.log(JSON.stringify({passed:report.passed,output,engine:report.engine,contexts:report.telemetry.contexts.length,decodes:report.telemetry.decodes.length,rapidArrows:report.stress?.rapidArrowClicks??report.rapidProbe?.requestedClicks??0}));
})().catch(error=>{console.error(error);process.exitCode=1;});
