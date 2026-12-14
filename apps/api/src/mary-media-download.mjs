import {createHash,timingSafeEqual} from 'node:crypto';
import {MAX_MEDIA_BYTES,readBounded,inspectMedia,inspectVideo} from './mary-media-policy.mjs';
const numeric=v=>typeof v==='string'&&/^\d{1,32}$/.test(v);
const supported={
 'video/mp4':['mp4','video'],
 'image/jpeg':['jpg','image'],'image/png':['png','image'],'image/webp':['webp','image'],
 'audio/ogg':['ogg','audio'],'audio/mpeg':['mp3','audio'],'audio/mp4':['m4a','audio'],'audio/wav':['wav','audio'],
 'application/pdf':['pdf','document'],'text/plain':['txt','document']
};
const baseMime=v=>typeof v==='string'?v.toLowerCase().split(';')[0].trim():'';
export function downloadConfig(env){
 if(env.META_MEDIA_DOWNLOAD_ENABLED!=='true'||env.META_MEDIA_PRIVACY_APPROVED!=='true')return null;
 const account=env.META_MEDIA_WABA_ID,recipient=env.META_MEDIA_PHONE_NUMBER_ID,token=env.META_MEDIA_ACCESS_TOKEN,version=env.META_MEDIA_GRAPH_VERSION;
 if(!numeric(account)||!numeric(recipient)||typeof token!=='string'||!token||!/^v\d{1,2}\.0$/.test(version||''))throw Error('Media not configured');
 return {account,recipient,token,version};
}
function metadataUrl(meta,config){
 if(!meta||meta.account!==config.account||meta.recipient!==config.recipient||!numeric(meta.media)||!['audio','image','document','video'].includes(meta.kind)||!numeric(config.recipient)||!/^v\d{1,2}\.0$/.test(config.version))throw Error('Account mismatch');
 return 'https://graph.facebook.com/'+config.version+'/'+meta.media+'?phone_number_id='+config.recipient;
}
export function validateMediaMetadata(value,ref){
 if(!value||value.id!==ref.media||value.messaging_product!=='whatsapp'||typeof value.url!=='string'||value.url.length>4096)throw Error('Invalid provider metadata');
 const u=new URL(value.url);
 if(u.protocol!=='https:'||u.hostname!=='lookaside.fbsbx.com'||u.port||u.username||u.password||u.hash||!u.pathname.startsWith('/whatsapp_business/'))throw Error('Unapproved media origin');
 const mime=baseMime(value.mime_type),spec=supported[mime];
 if(!spec||spec[1]!==ref.kind)throw Error('Unsupported media');
 const size=typeof value.file_size==='string'&&/^\d{1,10}$/.test(value.file_size)?Number(value.file_size):value.file_size;
 if(!Number.isSafeInteger(size)||size<1||size>MAX_MEDIA_BYTES)throw Error('Unsupported media size');
 const digest=value.sha256;
 if(typeof digest!=='string'||!(/^[a-f0-9]{64}$/i.test(digest)||/^[a-zA-Z0-9+/]{43}=$/.test(digest)))throw Error('Provider digest missing');
 const hash=digest.length===64?digest.toLowerCase():Buffer.from(digest,'base64').toString('hex');
 return {url:u.toString(),mime,size,hash,name:'whatsapp-media.'+spec[0]};
}
export async function retrieveWhatsAppMedia(ref,config,fetcher=fetch){
 const url=metadataUrl(ref,config),headers={Authorization:'Bearer '+config.token};
 const request={headers,redirect:'error',signal:AbortSignal.timeout(12000),cache:'no-store'};
 const mr=await fetcher(url,request);if(!mr.ok)throw Error('Metadata unavailable');
 const meta=validateMediaMetadata(JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(await readBounded(mr.body,16384))),ref);
 const r=await fetcher(meta.url,{...request,signal:AbortSignal.timeout(20000)});
 if(!r.ok||baseMime(r.headers.get('content-type'))!==meta.mime)throw Error('Media unavailable');
 const bytes=await readBounded(r.body,MAX_MEDIA_BYTES);
 if(bytes.length!==meta.size||!timingSafeEqual(createHash('sha256').update(bytes).digest(),Buffer.from(meta.hash,'hex')))throw Error('Media integrity mismatch');
 if(ref.kind==='video'){
  try { inspectVideo(bytes,meta.mime); } catch { throw Error('Invalid MP4'); }
  return {bytes,mime:meta.mime,name:meta.name};
 }
 const info=inspectMedia(bytes,meta.name,meta.mime);if(info.kind!==ref.kind&&!(ref.kind==='document'&&info.kind==='text'))throw Error('Media kind mismatch');
 return {bytes,mime:meta.mime,name:meta.name};
}
