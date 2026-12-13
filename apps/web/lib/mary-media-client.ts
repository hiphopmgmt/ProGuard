'use client';
import {sampleVideo} from './mary-video';
import {MAX_MEDIA_BYTES,inspectMedia,mediaOperation} from './mary-media-policy.mjs';
import {extractNauticalReview,nauticalReviewText} from './nautical-document-review.mjs';
import type {NauticalReview} from './nautical-document-review.mjs';
import type {ScanResult} from '../app/ui-preview/finance-ingest';
export const FILE_ACCEPT='.png,.jpg,.jpeg,.webp,.pdf,.xml,.txt,.wav,.mp3,.ogg,.webm,.m4a,audio/mp4,video/mp4,video/webm';
export type MediaReview={reply:string;transcript?:string;job?:string;scan?:ScanResult;nauticalReview?:NauticalReview;reviewOnly:true};
async function submit(form:FormData){
 const r=await fetch('/api/mary/media',{method:'POST',body:form,cache:'no-store',signal:AbortSignal.timeout(55000)});
 if(!r.ok){const data=await r.json().catch(()=>null);throw Error(typeof data?.reply==='string'?data.reply:'Processamento indisponível.');}return r;
}
export async function reviewMaryFile(file:File,opts:{cloud:boolean;consent:boolean;inbox?:string;progress?:(label:string,pct:number)=>void}):Promise<MediaReview>{
 if(file.size<1||file.size>MAX_MEDIA_BYTES)throw Error('Selecione um arquivo de até 3,5 MB.');
 if(file.type.startsWith('video/')){
  if(!opts.consent)throw Error('Autorize a análise dos quadros do vídeo selecionado.');
  opts.progress?.('Amostrando seis quadros no dispositivo',10);
  const frames=await sampleVideo(file);
  const result=await reviewMaryFile(frames,{...opts,cloud:true});
  return {...result,reply:'Amostra visual de seis quadros · sem áudio. Eventos entre quadros podem não aparecer.\n\n'+result.reply};
 }
 const info=inspectMedia(new Uint8Array(await file.arrayBuffer()),file.name,file.type);
 const operation=mediaOperation(info,opts.cloud);const f=new FormData();f.set('operation',operation);if(opts.inbox)f.set('inbox',opts.inbox);
 if(operation==='local_scan'){
  opts.progress?.('Preparando leitura local',10);
  const {scanFile}=await import('../app/ui-preview/finance-ingest');
  const scan=await scanFile(file,(label,pct)=>opts.progress?.(label,pct));
  f.set('digest',scan.hash);f.set('bytes',String(file.size));
  const r=await submit(f);const meta=await r.json();
  const nauticalReview=extractNauticalReview(scan.source);
  // A recognized nautical document must not be surfaced as a finance draft.
  // Avoid copying raw document text/identifiers into Mary conversation history.
  if(nauticalReview)return {reply:nauticalReviewText(nauticalReview),nauticalReview,job:meta.job,reviewOnly:true};
  const text=scan.source.trim().slice(0,12000);
  const fields=scan.fields;const amount=fields.amount===null?'Não identificado':(fields.amount/100).toLocaleString('pt-BR',{style:'currency',currency:'BRL'});
  const summary=fields.type==='Outro'?'':[
   'Tipo identificado: '+fields.type,'Valor sugerido: '+amount,'Contraparte: '+(fields.party||'Não identificada'),
   'Emissão: '+(fields.issue||'Não identificada'),'Vencimento: '+(fields.due||'Não identificado'),'Referência: '+(fields.reference||'Não identificada'),...fields.warnings
  ].join('\n');
  return {reply:['Leitura local · '+scan.method,summary,text?'Texto extraído (até 12.000 caracteres):\n'+text:'Não foi possível obter texto.', 'Revise a fonte original. Não comprova autenticidade ou liquidação. Nenhuma operação executada.'].filter(Boolean).join('\n\n'),scan,job:meta.job,reviewOnly:true};
 }
 if(['vision','transcription'].includes(operation)&&!opts.consent)throw Error('Autorize explicitamente o processamento externo antes de continuar.');
 f.set('file',file);if(opts.consent)f.set('consent','true');
 opts.progress?.(operation==='transcription'?'Transcrevendo áudio':operation==='vision'?'Analisando imagem':'Lendo texto',30);
 const r=await submit(f);const data=await r.json();if(typeof data.reply!=='string'||data.reviewOnly!==true)throw Error('Resultado inválido.');
 opts.progress?.('Resultado para revisão',100);return data;
}
export async function generateMarySpeech(text:string){
 const form=new FormData();form.set('operation','speech');form.set('text',text);form.set('consent','true');
 const r=await submit(form);if(!r.headers.get('content-type')?.startsWith('audio/mpeg'))throw Error('Áudio indisponível.');return r.blob();
}
