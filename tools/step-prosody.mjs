import assert from 'node:assert/strict';

export const prosodyPolicy = Object.freeze({
  monoSyllable: [.26, .58], twoSyllable: [.35, .75], maximumWordGap: .18,
  maximumSorryGap: .22, maximumSentenceGap: .50, minimumMarginMs: 40, maximumMarginMs: 60,
});
const syllables = new Map(Object.entries({pen:1,please:1,some:1,thank:1,you:1,say:1,that:1,
  tea:1,hi:1,i:1,water:2,sorry:2,again:2,hello:2,thanks:1,ben:1,no:1,yes:1,word:1}));
const vowelPhones = new Set(['aa','ae','ah','ao','aw','ax','axr','ay','eh','er','ey','ih','ix','iy','ow','oy','uh','uw','ux']);
export const normalizedEnglishTokens = value => String(value ?? '').toLowerCase().replaceAll('’', "'").match(/[a-z]+(?:'[a-z]+)?/g) ?? [];
const key = value => normalizedEnglishTokens(String(value).replace(/_\d+$/, '')).join(' ');

// The first release deliberately permits exactly one prosody transformation:
// removing hard commas from a short English utterance. Matching tokens alone
// would also allow exclamation/question/ellipsis changes, which are forbidden.
export function validatedTtsText(speech) {
  assert(speech && typeof speech.text === 'string' && speech.text.trim(), 'Display speech text is required');
  const value = speech.ttsText ?? speech.text;
  assert.equal(typeof value, 'string', 'ttsText must be a string');
  if (value !== speech.text) {
    assert.equal(speech.lang, 'en', 'Chinese narration must reuse its accepted text/audio');
    const expected = speech.text.replace(/,\s*/g, ' ');
    assert.equal(value, expected, 'ttsText permits comma removal only; preserve all words and other punctuation');
    const length = normalizedEnglishTokens(value).length;
    assert(length >= 2 && length <= 5, 'Comma normalization is limited to short English utterances');
  }
  assert.deepEqual(normalizedEnglishTokens(value), normalizedEnglishTokens(speech.text), 'ttsText changed the normalized English word sequence');
  return value;
}

export function alignedEnglishWords(alignment) {
  assert(Array.isArray(alignment?.Words) && alignment.Words.length, 'Measured SOE word alignment is required');
  return alignment.Words.map(row => {
    assert.equal(Number(row.MatchTag), 0, 'SOE alignment contains missing, inserted or wrong words');
    const phones = row.PhoneInfos;
    assert(Array.isArray(phones) && phones.length, 'Measured SOE phone alignment is required');
    const begin = Number(row.MemBeginTime) / 1000, end = Number(row.MemEndTime) / 1000;
    assert(Number.isFinite(begin) && Number.isFinite(end) && begin >= 0 && end > begin, 'SOE word boundary is invalid');
    const measuredPhones = phones.map(phone => {
      const from = Number(phone.MemBeginTime) / 1000, to = Number(phone.MemEndTime) / 1000;
      assert(Number.isFinite(from) && Number.isFinite(to) && from >= 0 && to > from, 'SOE phone boundary is invalid');
      return {from, to, phone: String(phone.Phone ?? '')};
    });
    return {word:key(row.ReferenceWord ?? row.Word),begin,end,phones:measuredPhones,row};
  });
}

export function prosodyQa(text, alignment, {syllables: authoredSyllables, weakArticle = false} = {}) {
  const expected = normalizedEnglishTokens(text), errors = [];
  const rows = alignedEnglishWords(alignment);
  assert.deepEqual(rows.map(row => row.word), expected, 'Prosody alignment words differ from the displayed word sequence');
  const phones = rows.flatMap(row => row.phones);
  const firstPhoneStart = Math.min(...phones.map(phone => phone.from));
  const lastPhoneEnd = Math.max(...phones.map(phone => phone.to));
  const voicedSpan = lastPhoneEnd - firstPhoneStart;
  const gaps = [];
  let syllableCount = null;
  if (expected.length === 1) {
    if (weakArticle) assert.equal(expected[0], 'a', 'Only contextual weak article a may bypass isolated-word timing');
    else {
      syllableCount = authoredSyllables ?? syllables.get(expected[0]) ?? phones.filter(({phone}) =>
        vowelPhones.has(phone.toLowerCase().replace(/[012]$/, ''))).length;
      assert(Number.isSafeInteger(syllableCount) && syllableCount > 0, 'Isolated English word requires a reviewed syllable count: ' + expected[0]);
      const bounds = syllableCount === 1 ? prosodyPolicy.monoSyllable : syllableCount === 2 ? prosodyPolicy.twoSyllable : null;
      if (bounds && (voicedSpan < bounds[0] - .000001 || voicedSpan > bounds[1] + .000001)) {
        const [minimum, maximum] = bounds;
        errors.push({code:'ISOLATED_WORD_SPAN',word:expected[0],syllables:syllableCount,voicedSpan,minimum,maximum});
      }
    }
  }
  if (expected.length >= 2 && expected.length <= 5) {
    const sentenceEnds = new Set();
    let wordCount = 0;
    for (const sentence of text.split(/[.!?]+/).slice(0, -1)) {
      wordCount += normalizedEnglishTokens(sentence).length;
      sentenceEnds.add(wordCount);
    }
    for (let i=1;i<rows.length;i++) {
      const seconds=rows[i].begin-rows[i-1].end;
      let maximum = prosodyPolicy.maximumWordGap;
      if (sentenceEnds.has(i)) maximum = prosodyPolicy.maximumSentenceGap;
      else if (i === 1 && rows[0].word === 'sorry') maximum = prosodyPolicy.maximumSorryGap;
      gaps.push({after:rows[i-1].word,before:rows[i].word,seconds,maximum});
      if(seconds>maximum+.000001)errors.push({code:'INTERNAL_WORD_GAP',after:rows[i-1].word,before:rows[i].word,seconds,maximum});
    }
  }
  return {passed:errors.length===0,wordCount:expected.length,syllables:syllableCount,
    firstPhoneStart,lastPhoneEnd,voicedSpan,gaps,weakArticle,errors};
}

function silenceBoundary(pcm, minimum, maximum, preferred, rate, accepts=()=>true) {
  const count=pcm.length/2, radius=Math.ceil(rate*.004), candidates=[];
  minimum=Math.max(radius,Math.ceil(minimum));maximum=Math.min(count-radius-1,Math.floor(maximum));
  for(let at=minimum;at<=maximum;at++) {
    if(!accepts(at))continue;
    const previous=pcm.readInt16LE((at-1)*2),current=pcm.readInt16LE(at*2);
    if(current!==0 && !(previous<=0&&current>=0) && !(previous>=0&&current<=0))continue;
    let peak=0;
    for(let i=at-radius;i<=at+radius;i++)peak=Math.max(peak,Math.abs(pcm.readInt16LE(i*2)));
    if(peak<=16)candidates.push({at,peak,distance:Math.abs(at-preferred)});
  }
  assert(candidates.length,'No natural pure-silence zero-crossing with the required 40–60 ms margin');
  candidates.sort((a,b)=>a.distance-b.distance || a.peak-b.peak);
  return candidates[0];
}

// MPEG-2 Layer III uses 576-sample frames. The decoder can expose a minimum
// 47-sample tail when the final partial frame is shorter.
export function hasExactMp3Length(samples) {
  const tail=samples%576;
  return tail===0||tail>=47;
}

function quietRuns(pcm, from, to, rate, minimumSeconds=.08) {
  const runs=[];let start=null;
  for(let at=Math.max(0,Math.floor(from*rate));at<Math.min(pcm.length/2,Math.ceil(to*rate));at++){
    const quiet=Math.abs(pcm.readInt16LE(at*2))<=16;
    if(quiet&&start===null)start=at;
    if(!quiet&&start!==null){if(at-start>=rate*minimumSeconds)runs.push({from:start,to:at});start=null;}
  }
  if(start!==null){const end=Math.min(pcm.length/2,Math.ceil(to*rate));if(end-start>=rate*minimumSeconds)runs.push({from:start,to:end});}
  return runs;
}

export function findTeachingCarrierValley(pcm, alignment, target, rate=16000) {
  const rows=alignment.Words??[];
  const spokenChinese=rows.filter(row=>Number(row.MatchTag)===0&&/\p{Script=Han}/u.test(row.ReferenceWord||row.Word||''));
  const english=rows.find(row=>normalizedEnglishTokens(row.ReferenceWord||row.Word)[0]===normalizedEnglishTokens(target)[0]);
  const last=spokenChinese.at(-1);
  assert(last?.PhoneInfos?.length,'Teaching carrier requires real Chinese phoneme alignment');
  const carrierPhoneEnd=Math.max(...last.PhoneInfos.map(phone=>Number(phone.MemEndTime)/1000));
  const approximateStart=Number(english?.MemBeginTime)/1000;
  const from=Math.max(.1,Number(last.MemBeginTime)/1000-.15);
  const to=Math.min(pcm.length/2/rate,Math.max(carrierPhoneEnd,Number.isFinite(approximateStart)?approximateStart:0)+.35);
  const valleys=quietRuns(pcm,from,to,rate,.15).filter(valley=>
    valley.from>Math.floor(from*rate)&&valley.to<Math.ceil(to*rate)&&
    (!Number.isFinite(approximateStart)||Math.abs(valley.to/rate-approximateStart)<=.55));
  valleys.sort((a,b)=>(b.to-b.from)-(a.to-a.from));
  assert(valleys.length,'No measured-carrier-to-target natural silence valley');
  return {fromSample:valleys[0].from,toSample:valleys[0].to,carrierPhoneEnd};
}

export function extractAnchoredUtterancePcm({pcm, alignment, target, rate=16000, paddingMs=50,
  carrierEndSeconds, alignmentOffsetSeconds=0, carrierValley}) {
  assert(Buffer.isBuffer(pcm)&&pcm.length%2===0,'PCM16LE source is required');
  assert.equal(rate,16000,'Step pipeline source must remain 16 kHz mono PCM16LE');
  assert(paddingMs>=40&&paddingMs<=60,'Natural padding must be 40–60 ms');
  const expected=normalizedEnglishTokens(target);assert(expected.length,'An isolated English target is required');
  const shiftedSource=structuredClone(alignment);
  if(alignmentOffsetSeconds){
    for(const row of shiftedSource.Words)for(const item of [row,...(row.PhoneInfos??[])]){
      item.MemBeginTime=Number(item.MemBeginTime)+alignmentOffsetSeconds*1000;
      item.MemEndTime=Number(item.MemEndTime)+alignmentOffsetSeconds*1000;
    }
  }
  const rows=alignedEnglishWords(shiftedSource),targetRows=rows.slice(-expected.length);
  const firstWord=targetRows[0],lastWord=targetRows.at(-1),previous=rows.at(-expected.length-1);
  assert(previous||Number.isFinite(carrierEndSeconds),'The target must follow a spoken teaching carrier');
  assert(!Number.isFinite(carrierEndSeconds)||rows.length===expected.length,
    'Target-only SOE alignment must contain exactly the isolated utterance');
  assert.deepEqual(targetRows.map(row=>row.word),expected,'The complete target must be the final contiguous word sequence');
  const first=Math.min(firstWord.begin,...firstWord.phones.map(phone=>phone.from));
  const last=Math.max(lastWord.end,...lastWord.phones.map(phone=>phone.to));
  assert(targetRows.every(row=>row.begin>=first&&row.end<=last&&row.phones.every(phone=>phone.from>=first&&phone.to<=last)),
    'All target words and phonemes must fit within the isolated utterance');
  const previousEnd=carrierEndSeconds??Math.max(previous.end,...previous.phones.map(phone=>phone.to));
  assert(first-previousEnd>=.044,'Teaching carrier and target need a natural sentence silence valley');
  let acousticFirst=first,acousticLast=last,boundaryBasis='measured-word-phone-margin';
  let leading,trailing;
  // Stop consonants may be labelled from their silent closure. If that label
  // lies in a long *pure zero* valley, use the actual burst onset before the
  // second phone. Never extend this exception to frication or breath noise.
  const firstPhone=firstWord.phones[0],secondPhone=firstWord.phones[1];
  if(secondPhone&&['p','t','k','b','d','g'].includes(firstPhone.phone.toLowerCase())){
    let end=Math.floor(first*rate);const limit=Math.min(pcm.length/2,Math.floor(Math.min(secondPhone.from,first+.22)*rate));
    while(end<limit&&pcm.readInt16LE(end*2)===0)end++;
    if(end<limit&&end/rate>first+.04){acousticFirst=end/rate;boundaryBasis='silent-stop-closure-with-unchanged-SOE';}
  }
  if(carrierValley){
    acousticFirst=carrierValley.toSample/rate;
    leading=silenceBoundary(pcm,(acousticFirst-.06)*rate,(acousticFirst-.04)*rate,(acousticFirst-paddingMs/1000)*rate,rate);
    boundaryBasis='measured-carrier-acoustic-silence-valley';
  }else try{leading=silenceBoundary(pcm,(acousticFirst-.06)*rate,(acousticFirst-.04)*rate,(acousticFirst-paddingMs/1000)*rate,rate);}
  catch{
    // SOE may place a quiet /s/ onset late. Preserve the real frication rather
    // than moving/fabricating phone timestamps to make the crop appear valid.
    const valley=quietRuns(pcm,previousEnd,first,rate).at(-1);
    assert(valley&&valley.to/rate<=first,'No measured-carrier-to-target natural silence valley');
    acousticFirst=valley.to/rate;
    leading=silenceBoundary(pcm,(acousticFirst-.06)*rate,(acousticFirst-.04)*rate,(acousticFirst-paddingMs/1000)*rate,rate);
    boundaryBasis='acoustic-silence-valley-with-unchanged-SOE';
  }
  {
    // End-of-file silence needs only the requested 40 ms margin plus the
    // boundary inspection radius. A real 50 ms tail must not require 80 ms.
    const valley=quietRuns(pcm,last,Math.min(pcm.length/2/rate,last+.5),rate,.044)[0];
    assert(valley,'No natural silence valley after the complete target tail');
    acousticLast=valley.from/rate;
    trailing=silenceBoundary(pcm,(acousticLast+.04)*rate,(acousticLast+.06)*rate,(acousticLast+paddingMs/1000)*rate,rate,
      at=>!carrierValley||hasExactMp3Length(at-leading.at));
    if(acousticLast!==last&&!carrierValley)boundaryBasis='acoustic-silence-valley-with-unchanged-SOE';
  }
  assert(leading.at/rate>previousEnd,'Carrier phoneme cannot remain in the isolated utterance');
  const sliced=Buffer.from(pcm.subarray(leading.at*2,trailing.at*2));
  const local=structuredClone(shiftedSource);local.Words=targetRows.map(({row})=>structuredClone(row));
  const offsetMs=leading.at/rate*1000;
  for(const word of local.Words)for(const row of [word,...word.PhoneInfos]){
    row.MemBeginTime=Number(row.MemBeginTime)-offsetMs;
    row.MemEndTime=Number(row.MemEndTime)-offsetMs;
  }
  return {pcm:sliced,alignment:local,fromSample:leading.at,toSample:trailing.at,
    proof:{method:'teaching-carrier-silence-zero-crossing',rate,sourceSamples:pcm.length/2,
      fromSample:leading.at,toSample:trailing.at,firstTargetStart:first,lastTargetEnd:last,previousCarrierEnd:previousEnd,
      boundaryBasis,measuredAlignmentOffsetSeconds:alignmentOffsetSeconds,acousticTargetStart:acousticFirst,acousticTargetEnd:acousticLast,
      leadingMarginMs:(acousticFirst-leading.at/rate)*1000,trailingMarginMs:(trailing.at/rate-acousticLast)*1000,
      leadingBoundaryPeak:leading.peak,trailingBoundaryPeak:trailing.peak,losslessPcmSlice:true}};
}

export function extractAnchoredWordPcm(input) {
  assert.equal(normalizedEnglishTokens(input.target).length,1,'An isolated word is required');
  return extractAnchoredUtterancePcm(input);
}

export function validateEnglishProof(step, proof) {
  assert.equal(proof.config.voice,403008,'Teacher voice must remain Leo 403008');
  assert.equal(proof.config.speed,0,'Global speed changes are forbidden');
  const ttsText=validatedTtsText(step.speech);
  assert.equal(proof.config.language,step.speech.lang);
  if(step.speech.lang==='en'){
    const display=proof.displayText??proof.config.text;
    assert.equal(display,step.speech.text,'Proof belongs to a different display utterance');
    assert.equal(proof.ttsText??proof.config.text,ttsText,'Proof does not match approved prosody text');
    if(proof.schema==='snow-speaks.step-audio-proof/2')assert.equal(proof.config.text,ttsText);
    else assert.equal(proof.config.text,step.speech.text);
    assert(proof.alignment,'Full measured local alignment is required for prosody QA');
    const qa=prosodyQa(step.speech.text,proof.alignment,{syllables:step.speech.syllables,weakArticle:proof.weakArticle===true});
    assert(qa.passed,'Prosody QA rejected '+step.speech.text+': '+JSON.stringify(qa.errors));
    return qa;
  }
  assert.equal(proof.config.text,step.speech.text,'Chinese narration must be preserved');
  return null;
}

export function verifyAnchorPcmBounds(pcm,anchor){
  assert(Buffer.isBuffer(pcm)&&pcm.length%2===0,'Source PCM16 is required');
  const samples=pcm.length/2,rate=16000,{fromSample:from,toSample:to}=anchor;
  assert(Number.isSafeInteger(from)&&Number.isSafeInteger(to)&&from>=0&&to>from&&to<=samples,'Invalid anchored PCM boundaries');
  const boundary=at=>{
    const before=pcm.readInt16LE(Math.max(0,at-1)*2),now=at<samples?pcm.readInt16LE(at*2):before;
    assert(now===0||(before<=0&&now>=0)||(before>=0&&now<=0),'Anchored boundary is not a real zero crossing');
    let peak=0;for(let i=Math.max(0,at-64);i<=Math.min(samples-1,at+64);i++)peak=Math.max(peak,Math.abs(pcm.readInt16LE(i*2)));
    assert(peak<=16,'Anchored boundary crosses audible sound');return peak;
  };
  const leadingPeak=boundary(from),trailingPeak=boundary(to);
  for(const [actual,declared]of [[(anchor.acousticTargetStart-from/rate)*1000,anchor.leadingMarginMs],[(to/rate-anchor.acousticTargetEnd)*1000,anchor.trailingMarginMs]]){
    assert(Number.isFinite(actual)&&actual>=40-.01&&actual<=60+.01,'Actual anchored sound margin must be 40–60 ms');
    assert(Number.isFinite(declared)&&Math.abs(actual-declared)<.01,'Declared anchored margin differs from source sample boundaries');
  }
  assert(from/rate>anchor.previousCarrierEnd,'Anchored word retains the teaching carrier');
  return {leadingPeak,trailingPeak};
}
