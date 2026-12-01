// Input conditioning only. Speech decisions always come from Silero, never RMS.
self.SnowInputGain = class {
  constructor(){this.gain=1;}
  process(input){
    let sum=0,peak=0;
    for(const sample of input){const value=sample/32768;sum+=value*value;peak=Math.max(peak,Math.abs(value));}
    const rms=Math.sqrt(sum/input.length)||0;
    const target=rms>0?Math.min(8,Math.max(1,.035/rms)):1;
    this.gain+=(target-this.gain)*(target>this.gain?.6:.1);
    // Immediately reserve peak headroom when normal speech follows quiet noise.
    const applied=Math.min(this.gain,peak>0?.92/peak:8,8);
    this.gain=applied;
    const pcm=new Int16Array(input.length);
    for(let i=0;i<input.length;i++)pcm[i]=Math.round(input[i]*applied);
    return {pcm,gain:applied,inputRms:rms,inputPeak:peak,outputPeak:peak*applied};
  }
};
