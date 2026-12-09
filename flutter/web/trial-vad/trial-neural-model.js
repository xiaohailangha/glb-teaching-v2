/* Silero's upstream reset_states/audio_forward treat each new utterance as a
 * fresh recurrent stream. Keep PCM history separate from recurrent model state.
 * Source: silero-vad v5.1.2 utils_vad.py, pinned in sources.json (MIT).
 */
self.SnowTrialNeuralModel = class {
  constructor(ort,session){
    this.ort=ort;this.session=session;this.state=new Float32Array(256);
    this.context=new Float32Array(64);
    this.modelEpoch=0;this.rearmCount=0;this.rearmReason='initial';this.primedFrames=0;
  }
  async _infer(pcm){
    const input=new Float32Array(576);input.set(this.context);
    for(let i=0;i<512;i++)input[64+i]=pcm[i]/32768;
    const result=await this.session.run({
      input:new this.ort.Tensor('float32',input,[1,576]),
      state:new this.ort.Tensor('float32',this.state,[2,1,128]),
      sr:new this.ort.Tensor('int64',BigInt64Array.of(16000n),[]),
    });
    this.state=new Float32Array(result.stateN.data);this.context=input.slice(-64);
    return Number(result.output.data[0]);
  }
  async infer(pcm){
    return this._infer(pcm);
  }
  async rearm(reason){
    this.state=new Float32Array(256);this.context=new Float32Array(64);
    this.modelEpoch++;this.rearmCount++;this.rearmReason=reason;this.primedFrames=0;
    // A new target/teacher boundary is not a continuation of the old stream.
    // The upload pre-roll lives in Dart; never replay old speech into the LSTM.
  }
};
