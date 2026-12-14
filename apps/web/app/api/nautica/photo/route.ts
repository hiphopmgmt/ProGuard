import {supabase} from '../../../../lib/supabase';
export const dynamic='force-dynamic';
export async function GET(request:Request){
 const id=new URL(request.url).searchParams.get('id')||'';if(!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id))return new Response(null,{status:404});
 const db=await supabase();const auth=await db.auth.getUser();if(auth.error||!auth.data.user)return new Response(null,{status:401});
 const r=await db.rpc('nautical_photo_read',{p_vessel:id});const p=r.data;if(r.error||!p||!['image/jpeg','image/png'].includes(p.mime)||typeof p.base64!=='string'||p.base64.length>480000)return new Response(null,{status:404});
 return new Response(new Uint8Array(Buffer.from(p.base64,'base64')),{headers:{'Content-Type':p.mime,'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Content-Security-Policy':"default-src 'none'"}});
}
