export const MAX_MEDIA_BYTES=3500000;
export const MAX_REQUEST_BYTES=3700000;
const ascii=(b,i,n)=>String.fromCharCode(...b.subarray(i,i+n));
const eq=(b,i,a)=>a.every((v,j)=>b[i+j]===v);
const imageSize=(b,mime)=>{
 const v=new DataView(b.buffer,b.byteOffset,b.byteLength);
 if(mime==='image/png'){if(b.length<24||ascii(b,12,4)!=='IHDR')throw Error('Invalid PNG');return [v.getUint32(16),v.getUint32(20)];}
 if(mime==='image/jpeg'){
  let i=2;while(i+4<=b.length){if(b[i++]!==255)break;while(b[i]===255)i++;const marker=b[i++];if(marker===217||marker===218)break;if(marker===1||marker>=208&&marker<=215)continue;if(i+2>b.length)break;const len=v.getUint16(i);if(len<2||i+len>b.length)break;
   if([192,193,194,195,197,198,199,201,202,203,205,206,207].includes(marker)&&len>=8)return [v.getUint16(i+5),v.getUint16(i+3)];i+=len;
  }throw Error('Invalid JPEG dimensions');
 }
 if(mime==='image/webp'){
  if(b.length<30)throw Error('Invalid WebP');const type=ascii(b,12,4);
  if(type==='VP8X')return [1+b[24]+(b[25]<<8)+(b[26]<<16),1+b[27]+(b[28]<<8)+(b[29]<<16)];
  if(type==='VP8L'&&b[20]===47){const n=v.getUint32(21,true);return [(n&16383)+1,((n>>>14)&16383)+1];}
  if(type==='VP8 '&&eq(b,23,[157,1,42]))return [v.getUint16(26,true)&16383,v.getUint16(28,true)&16383];
  throw Error('Invalid WebP dimensions');
 }
 throw Error('Unsupported image');
};
const specs={
 png:['image/png','image',b=>eq(b,0,[137,80,78,71,13,10,26,10])],
 jpg:['image/jpeg','image',b=>eq(b,0,[255,216,255])],
 jpeg:['image/jpeg','image',b=>eq(b,0,[255,216,255])],
 webp:['image/webp','image',b=>ascii(b,0,4)==='RIFF'&&ascii(b,8,4)==='WEBP'],
 pdf:['application/pdf','document',b=>ascii(b,0,5)==='%PDF-'],
 xml:['application/xml','document',b=>/^\s*(?:<\?xml[^>]*\?>\s*)?<(?:[\w-]+:)?(?:nfeProc|NFe)(?:[\s>])/.test(new TextDecoder().decode(b.subarray(0,4096)))],
 txt:['text/plain','text',b=>{try{decodeText(b);return true}catch{return false}}],
 wav:['audio/wav','audio',b=>ascii(b,0,4)==='RIFF'&&ascii(b,8,4)==='WAVE'],
 mp3:['audio/mpeg','audio',b=>ascii(b,0,3)==='ID3'||(b[0]===255&&(b[1]&224)===224)],
 opus:['audio/ogg','audio',b=>ascii(b,0,4)==='OggS'],
 ogg:['audio/ogg','audio',b=>ascii(b,0,4)==='OggS'],
 webm:['audio/webm','audio',b=>eq(b,0,[26,69,223,163])],
 m4a:['audio/mp4','audio',b=>ascii(b,4,4)==='ftyp'],
 mp4:['audio/mp4','audio',b=>ascii(b,4,4)==='ftyp']
};
export function decodeText(bytes){
 if(bytes.length>MAX_MEDIA_BYTES)throw Error('Arquivo excede o limite.');
 const s=new TextDecoder('utf-8',{fatal:true}).decode(bytes);
 if(!s.trim()||/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(s))throw Error('Texto inválido.');
 return s.slice(0,12000);
}
export function inspectMedia(bytes,name,declaredType=''){
 if(!(bytes instanceof Uint8Array)||bytes.length<1||bytes.length>MAX_MEDIA_BYTES||typeof name!=='string'||name.length>255)throw Error('Arquivo inválido ou acima de 3,5 MB.');
 const ext=name.toLowerCase().split('.').pop();const spec=Object.hasOwn(specs,ext)?specs[ext]:null;
 if(!spec||!spec[2](bytes))throw Error('Formato ou assinatura de arquivo inválida.');
 const [mime,kind]=spec;const declared=declaredType.toLowerCase().split(';')[0].trim();
 const aliases=mime==='audio/ogg'?['application/ogg','audio/opus']:mime==='audio/wav'?['audio/x-wav','audio/wave']:mime==='audio/mp4'?['audio/x-m4a','audio/m4a']:mime==='application/xml'?['text/xml']:mime==='audio/mpeg'?['audio/mp3']:[];
 // Video containers are accepted only when explicitly provided as audio, not as video.
 if(declared&&declared!=='application/octet-stream'&&declared!==mime&&!aliases.includes(declared))throw Error('Tipo de arquivo incompatível.');
 if((ext==='mp4'||ext==='webm')&&!declared.startsWith('audio/'))throw Error('Selecione um arquivo de áudio, não vídeo.');
 if(kind==='image'){const [w,h]=imageSize(bytes,mime);if(!w||!h||w>4096||h>4096||w*h>12000000)throw Error('Imagem acima do limite de resolução (12 MP, lado até 4096 px).');}
 return {kind,mime,extension:ext};
}
export function mediaOperation(info,cloud=false){
 if(info.kind==='audio')return 'transcription';
 if(info.kind==='text')return 'text';
 if(info.kind==='image'&&cloud)return 'vision';
 if(info.kind==='image'||info.kind==='document')return 'local_scan';
 throw Error('Formato não suportado.');
}
export function cleanOutput(value,max){
 if(typeof value!=='string'||value.length>max||!value.trim())throw Error('Invalid provider output');
 return value.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g,'').trim();
}
export async function readBounded(stream,max){
 if(!stream)throw Error('Empty body');const reader=stream.getReader();let count=0;const chunks=[];
 try{for(;;){const {done,value}=await reader.read();if(done)break;count+=value.byteLength;if(count>max){await reader.cancel();throw Error('Body exceeds limit');}chunks.push(value);}}finally{reader.releaseLock();}
 const out=new Uint8Array(count);let offset=0;for(const c of chunks){out.set(c,offset);offset+=c.length;}return out;
}
export function validDate(v){
 if(v===null)return true;if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v))return false;const d=new Date(v+'T00:00:00Z');return Number.isFinite(d.valueOf())&&d.toISOString().slice(0,10)===v;
}
export function validateVision(v){
 const keys=['description','visible_text','document_type','amount_minor','currency','party','issue_date','due_date','reference','warnings'];
 if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).length!==keys.length||keys.some(k=>!Object.hasOwn(v,k)))throw Error('Invalid vision schema');
 const str=(x,max)=>x===null||typeof x==='string'&&x.length<=max&&!/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(x);
 if(!str(v.description,2000)||!str(v.visible_text,6000)||!str(v.party,160)||!str(v.reference,100)||!['invoice','receipt','payment_proof','boleto','other','none'].includes(v.document_type)||!(v.amount_minor===null||Number.isSafeInteger(v.amount_minor)&&v.amount_minor>0&&v.amount_minor<=1000000000000)||!(v.currency===null||v.currency==='BRL')||(v.amount_minor!==null&&v.currency!=='BRL')||!validDate(v.issue_date)||!validDate(v.due_date)||!Array.isArray(v.warnings)||v.warnings.length>8||v.warnings.some(w=>typeof w!=='string'||!str(w,240)))throw Error('Invalid vision fields');
 return v;
}
export function visionText(v){
 const x=validateVision(v);const money=x.amount_minor===null?'Não identificado':(x.amount_minor/100).toLocaleString('pt-BR',{style:'currency',currency:'BRL'});
 const labels={invoice:'Fatura / nota fiscal',receipt:'Recibo',payment_proof:'Comprovante',boleto:'Boleto',other:'Outro',none:'Não identificado'};
 return ['Análise preliminar · revisar antes de utilizar',x.description||'',x.visible_text?'Texto visível:\n'+x.visible_text:'',x.document_type!=='none'?['Tipo: '+labels[x.document_type],'Valor: '+money,'Contraparte: '+(x.party||'Não identificada'),'Emissão: '+(x.issue_date||'Não identificada'),'Vencimento: '+(x.due_date||'Não identificado'),'Referência: '+(x.reference||'Não identificada')].join('\n'):'',...x.warnings,'A análise não comprova autenticidade, liquidação ou autorização. Nenhuma operação executada.'].filter(Boolean).join('\n\n');
}

// Video needs an explicit video pathway to avoid treating an arbitrary
// MP4/WebM as speech. Native decoding verifies dimensions and actual streams.
export function inspectVideo(bytes, mime) {
 if (!(bytes instanceof Uint8Array) || bytes.length < 16 || bytes.length > MAX_MEDIA_BYTES)
   throw Error('Vídeo inválido ou acima de 3,5 MB.');
 if (mime === 'video/mp4' && ascii(bytes,4,4) === 'ftyp' && ['isom','iso2','mp41','mp42','avc1'].includes(ascii(bytes,8,4)))
   return {kind:'video',mime,extension:'mp4'};
 if (mime === 'video/webm' && eq(bytes,0,[26,69,223,163]))
   return {kind:'video',mime,extension:'webm'};
 throw Error('Use vídeo MP4 ou WebM.');
}
