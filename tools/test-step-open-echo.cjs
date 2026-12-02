// One isolated browser: open echo UI, persistent green answer, rapid arrows and 3 natural lessons.
// Teacher speech is intentionally used as synthetic microphone input. No human-ASR claim.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),{execFileSync,spawnSync}=require('node:child_process');
const args=process.argv.slice(2),option=name=>{const i=args.indexOf(name);return i<0?null:args[i+1];};
const root=path.resolve(__dirname,'..'),media=path.resolve(root,option('--media')||'../media/step-v11');
const fixtureRoot=path.join(root,'work/step-browser-inputs');fs.mkdirSync(fixtureRoot,{recursive:true});
const lesson=JSON.parse(fs.readFileSync(path.join(media,'lessons/sample-borrow-a-pen.json'))),pen=lesson.replays['pen.'];
const ffmpeg=process.env.SNOW_FFMPEG||'D:/sdk/snow-speaks/video-tools/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe';
const pcm=execFileSync(ffmpeg,['-nostdin','-v','error','-i',path.join(media,pen.audio.url),'-f','s16le','-ac','1','-ar','16000','pipe:1']);
const wave=Buffer.alloc(44),sound=Buffer.concat([Buffer.alloc(8000),pcm,Buffer.alloc(32000)]);wave.write('RIFF');wave.writeUInt32LE(sound.length+36,4);wave.write('WAVEfmt ',8);wave.writeUInt32LE(16,16);wave.writeUInt16LE(1,20);wave.writeUInt16LE(1,22);wave.writeUInt32LE(16000,24);wave.writeUInt32LE(32000,28);wave.writeUInt16LE(2,32);wave.writeUInt16LE(16,34);wave.write('data',36);wave.writeUInt32LE(sound.length,40);
const file=path.join(fixtureRoot,'accepted-pen-synthetic-input.wav');fs.writeFileSync(file,Buffer.concat([wave,sound]));fs.writeFileSync(file+'.json',JSON.stringify({synthetic:true,human:false,sourceAudioSha256:pen.audio.sha256,inputSha256:crypto.createHash('sha256').update(Buffer.concat([wave,sound])).digest('hex'),purpose:'Known teacher Pen recording with 250ms head and1000ms tail silence; ASR/grade are independent browser fixtures, not cloud measurements.'},null,2));
const result=spawnSync(process.execPath,[path.join(__dirname,'test-step-trial-remediation.cjs'),'--local','--build',option('--build')||'work/v11-20261202/web','--media',media,'--scenario',path.join(__dirname,'fixtures/step-trial-open-echo.json'),'--mic-wav',file,'--run-label',option('--run-label')||'open-echo-v11',...(args.includes('--webkit')?['--webkit']:[])],{cwd:root,stdio:'inherit'});if(result.error)throw result.error;process.exitCode=result.status??1;
