// Optional deployment smoke test. No customer data, credentials or provider bodies are logged.
import {classifyCore} from '../lib/mary-core.mjs';
import {transcribe,analyzeImage,synthesize} from '../lib/mary-media-provider.mjs';

if(process.env.VERCEL_ENV==='production'&&process.env.MARY_OPENAI_BUILD_PROBE==='true'){
 const config={enabled:true,privacyApproved:true,key:process.env.MARY_OPENAI_API_KEY,model:process.env.MARY_OPENAI_MODEL,transcriptionModel:process.env.MARY_TRANSCRIPTION_MODEL,visionModel:process.env.MARY_VISION_MODEL,speechModel:process.env.MARY_SPEECH_MODEL,voice:process.env.MARY_SPEECH_VOICE||'coral',dailyLimit:1};
 const report={credential:config.key?'present':'missing',text:'not_tested',vision:'not_tested',speech:'not_tested',transcription:'not_tested'};
 const statuses={};
 const measured=label=>async(url,options)=>{const r=await fetch(url,options);statuses[label]=r.status;return r;};
 if(config.key){
  try{
   const d=await classifyCore('Gostaria de uma contagem das tarefas de hoje','admin',config,async()=>true,measured('text'));
   report.text=d?.intent==='tasks'&&d?.period==='today'?'passed':'unexpected_result';
  }catch{report.text='failed';}
  try{
   const image=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jCw8AAAAASUVORK5CYII=','base64');
   const result=await analyzeImage(image,{kind:'image',mime:'image/png',extension:'png'},config,true,measured('vision'));
   report.vision=result&&typeof result==='object'?'passed':'unexpected_result';
  }catch{report.vision='failed';}
  let sample;
  try{
   sample=await synthesize('Olá, Marina ProGuard.',config,true,measured('speech'));
   report.speech=sample?.length>0?'passed':'unexpected_result';
  }catch{report.speech='failed';}
  if(sample?.length){
   try{
    const t=await transcribe(sample,{kind:'audio',mime:'audio/mpeg',extension:'mp3'},config,true,measured('transcription'));
    report.transcription=/marina/i.test(t)?'passed':'unexpected_result';
   }catch{report.transcription='failed';}
  }
 }
 console.log('MARY_OPENAI_SMOKE '+JSON.stringify({report,http:statuses}));
}
