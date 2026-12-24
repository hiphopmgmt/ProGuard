import {supabase} from '../../../../lib/supabase';
export const dynamic='force-dynamic';
export async function GET(request:Request){
 const id=new URL(request.url).searchParams.get('id')||'';
 if(!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id))return new Response(null,{status:404});
 const db=await supabase();
 const auth=await db.auth.getUser();
 if(auth.error||!auth.data.user)return new Response(null,{status:401});
 const r=await db.rpc('customer_photo_read',{p_customer:id});
 const photo=r.data as {mime?:string;base64?:string}|null;
 if(r.error||!photo||!['image/jpeg','image/png'].includes(photo.mime||'')||typeof photo.base64!=='string'||photo.base64.length>480000)return new Response(null,{status:404});
 return new Response(new Uint8Array(Buffer.from(photo.base64,'base64')),{headers:{'Content-Type':photo.mime!,'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Content-Security-Policy':"default-src 'none'"}});
}
