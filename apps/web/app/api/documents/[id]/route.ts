import {NextResponse} from 'next/server';
import {supabase,configured} from '../../../../lib/supabase';
import {readBounded} from '../../../../lib/mary-media-policy.mjs';
import {DOCUMENT_BUCKET,DOCUMENT_MAX,documentInfo,documentPath,verifyDocument} from '../../../../lib/document-file.mjs';
export const runtime='nodejs';export const dynamic='force-dynamic';export const maxDuration=30;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status:number)=>NextResponse.json({reply:'Documento indisponível. Confira configuração, permissões, formato, tamanho e integridade.'},{status,headers});
const valid=(id:string)=>/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id);
async function context(req:Request,id:string){if(!configured()||process.env.DOCUMENT_STORAGE_ENABLED!=='true'||!valid(id)||req.headers.get('origin')!==new URL(req.url).origin||req.headers.get('x-document-review')!=='yes')throw Error('Unavailable');const db=await supabase();const {data,error}=await db.auth.getUser();if(error||!data.user)throw Error('Unauthorized');return db;}
export async function POST(req:Request,{params}:{params:Promise<{id:string}>}){
 try{const {id}=await params;const db=await context(req,id);const action=req.headers.get('x-document-action');
 const bucket=db.storage.from(DOCUMENT_BUCKET);
 if(action==='upload'){
 const ct=req.headers.get('content-type')||'';if(!ct.startsWith('multipart/form-data;'))return fail(400);
 const raw=await readBounded(req.body,DOCUMENT_MAX+100000);const form=await new Response(raw.buffer,{headers:{'Content-Type':ct}}).formData();if(Array.from(form.keys()).join(',')!=='file')return fail(400);
 const f=form.get('file');if(!(f instanceof File)||f.size>DOCUMENT_MAX||f.size<1)return fail(400);const bytes=new Uint8Array(await f.arrayBuffer());const info=documentInfo(bytes,f.name,f.type);
 const reserve=await db.rpc('reserve_document_file',{p_document:id,p_mime:info.mime,p_bytes:info.bytes,p_sha:info.sha});if(reserve.error||!documentPath(reserve.data,id,info.mime))return fail(403);
 const path=reserve.data as string;
 const u=await bucket.upload(path,bytes,{contentType:info.mime,upsert:false,cacheControl:'0'});
 // If a response was lost, only finalize the exact same immutable bytes.
 if(u.error){const previous=await bucket.download(path);if(previous.error||!previous.data||previous.data.size!==info.bytes)return fail(503);verifyDocument(new Uint8Array(await previous.data.arrayBuffer()),{path,mime:info.mime,byte_count:info.bytes,sha256:info.sha},id);}
 const done=await db.rpc('finalize_document_file',{p_document:id});if(done.error||done.data!==true)return fail(503);
 return NextResponse.json({reply:'Anexo privado registrado para revisão.'},{headers});
 }
 if(action==='download'){
 const m=await db.rpc('staff_document_file',{p_document:id});if(m.error||!m.data||m.data.status!=='uploaded'||!documentPath(m.data.path,id,m.data.mime))return fail(403);
 const d=await bucket.download(m.data.path);if(d.error||!d.data||d.data.size>DOCUMENT_MAX)return fail(503);const bytes=new Uint8Array(await d.data.arrayBuffer());const info=verifyDocument(bytes,m.data,id);
 return new Response(bytes.buffer,{headers:{...headers,'Content-Type':'application/octet-stream','Content-Disposition':'attachment; filename="'+info.filename+'"','X-Document-Filename':info.filename}});
 }
 return fail(400);
 }catch{return fail(503);}
}
