// Optional deployment smoke test. No customer data, credentials or provider bodies are logged.
import {deflateSync} from 'node:zlib';
import {classifyCore} from '../lib/mary-core.mjs';
import {transcribe,analyzeImage,synthesize} from '../lib/mary-media-provider.mjs';

function fixturePNG(){
 const crc32=b=>{let c=0xffffffff;for(const x of b){c^=x;for(let k=0;k<8;k++)c=(c>>>1)^((c&1)?0xedb88320:0);}return (c^0xffffffff)>>>0;};
 const chunk=(name,data)=>{const type=Buffer.from(name,'ascii'),len=Buffer.alloc(4),crc=Buffer.alloc(4);len.writeUInt32BE(data.length);crc.writeUInt32BE(crc32(Buffer.concat([type,data])));return Buffer.concat([len,type,data,crc]);};
 const header=Buffer.alloc(13);header.writeUInt32BE(128,0);header.writeUInt32BE(128,4);header[8]=8;header[9]=2;
 const rows=Buffer.alloc(128*(1+128*3));for(let y=0;y<128;y++)for(let x=0;x<128;x++){const i=y*385+1+x*3;const inside=x>=32&&x<96&&y>=32&&y<96;rows[i]=inside?220:255;rows[i+1]=inside?20:255;rows[i+2]=inside?30:255;}
 return Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',header),chunk('IDAT',deflateSync(rows)),chunk('IEND',Buffer.alloc(0))]);
}

if(process.env.VERCEL_ENV==='production'&&process.env.MARY_OPENAI_BUILD_PROBE==='true'){
 const config={enabled:true,privacyApproved:true,key:process.env.MARY_OPENAI_API_KEY,model:process.env.MARY_OPENAI_MODEL,transcriptionModel:process.env.MARY_TRANSCRIPTION_MODEL,visionModel:process.env.MARY_VISION_MODEL,speechModel:process.env.MARY_SPEECH_MODEL,voice:process.env.MARY_SPEECH_VOICE||'coral',dailyLimit:1};
 const report={credential:config.key?'present':'missing',text:'not_tested',vision:'not_tested',speech:'not_tested',transcription:'not_tested'};
 const statuses={},codes={};
 const measured=label=>async(url,options)=>{
  const r=await fetch(url,options);statuses[label]=r.status;
  if(!r.ok){try{const j=await r.clone().json();const code=j?.error?.code;const param=j?.error?.param;codes[label]={code:typeof code==='string'&&/^[a-z0-9_]{1,80}$/i.test(code)?code:'unknown',param:typeof param==='string'&&/^[a-z0-9_.\[\]]{1,100}$/i.test(param)?param:null};}catch{}}
  return r;
 };
 if(config.key){
  try{
   const d=await classifyCore('Gostaria de uma contagem das tarefas de hoje','admin',config,async()=>true,measured('text'));
   report.text=d?.intent==='tasks'&&d?.period==='today'?'passed':'unexpected_result';
  }catch{report.text='failed';}
  try{
   const image=fixturePNG();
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
 console.log('MARY_OPENAI_SMOKE '+JSON.stringify({report,http:statuses,codes}));
}
