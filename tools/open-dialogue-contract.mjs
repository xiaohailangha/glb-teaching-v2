const text=value=>typeof value==='string'&&value.trim().length>0;
const han=value=>typeof value==='string'&&/\p{Script=Han}/u.test(value);
const key=value=>String(value??'').toLowerCase().replaceAll('’',"'").match(/[a-z]+(?:'[a-z]+)?/g)?.join(' ')??'';

// A dialogue action is distinct from a repeat target. All spoken context and
// prompts are mandatory cached clips, including entry by an arrow.
export function openDialogueErrors(step,lesson){
 if(step.practice?.mode!=='open')return [];
 const errors=[],task=step.practice,board=step.board??{},clips=lesson.replyClips??{};
 const slot=/^You: "…(?: [a-z]+ …)?"$/;
 if(!slot.test(board.en??'')||board.prompt!==undefined||board.ipa!==undefined||board.pos!==undefined||!han(board.zh))errors.push('OPEN_BOARD_PROMPT');
 const prompt=clips[task.promptClipId];
 if(prompt?.speech?.lang!=='zh'||!han(prompt.speech.text))errors.push('OPEN_SPOKEN_PROMPT_REQUIRED');
 if(task.context){
  const context=task.context,clip=clips[task.contextClipId];
  if(!/^[A-Z][a-z]{0,19}$/.test(context.speaker??'')||!text(context.text)||!han(context.zh)||!han(context.echoHint)||
   clip?.speech?.lang!=='en'||key(clip.speech.text)!==key(context.text))errors.push('OPEN_SPOKEN_CONTEXT_REQUIRED');
  if(board.context?.speaker!==context.speaker||board.context?.en!==context.text||board.context?.zh!==context.zh)errors.push('OPEN_CONTEXT_BOARD');
  if(board.en!=='You: "…"')errors.push('OPEN_RESPONSE_SLOT');
  if(task.modelAnswers?.some(answer=>key(answer)===key(context.text)))errors.push('OPEN_CONTEXT_IS_ANSWER');
 }else {
  if(task.contextClipId||board.context)errors.push('OPEN_SPOKEN_CONTEXT_REQUIRED');
  const cue=/^You: "… ([a-z]+) …"$/.exec(board.en??'')?.[1];
  if(!cue||!task.modelAnswers?.every(answer=>key(answer).split(' ').includes(cue)))errors.push('OPEN_INITIATION_SLOT');
 }
 return errors;
}
