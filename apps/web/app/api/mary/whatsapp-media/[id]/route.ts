import {NextResponse} from 'next/server';
import {supabase,configured} from '../../../../../lib/supabase';
import {downloadConfig,retrieveWhatsAppMedia} from '../../../../../lib/meta-media-download.mjs';
export const runtime='nodejs';export const dynamic='force-dynamic';export const maxDuration=40;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status:number)=>NextResponse.json({reply:'Mídia original indisponível ou não autorizada. Utilize o arquivo original autorizado pela equipe.'},{status,headers});
export async function POST(req:Request,{params}:{params:Promise<{id:string}>}){
 try{
  if(!configured())return fail(503);
  const origin=req.headers.get('origin');if(origin!==new URL(req.url).origin)return fail(403);
  if(req.headers.get('x-mary-media-review')!=='yes')return fail(403);
  const {id}=await params;if(!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id))return fail(400);
  const db=await supabase();const {data,error}=await db.auth.getUser();if(error||!data.user)return fail(401);
  const c=downloadConfig(process.env);if(!c)return fail(503);
  const a=await db.rpc('authorize_wa_media',{p_inbox:id});if(a.error)return fail(a.error.code==='42501'?403:503);if(!a.data)return fail(429);
  const r=await retrieveWhatsAppMedia(a.data,c);
  return new Response(r.bytes.buffer,{headers:{...headers,'Content-Type':r.mime,'Content-Disposition':'attachment; filename="'+r.name+'"','X-Mary-Filename':r.name}});
 }catch{return fail(503);}
}
