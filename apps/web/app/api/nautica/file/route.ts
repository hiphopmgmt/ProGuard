import {supabase} from '../../../../lib/supabase';
export const dynamic='force-dynamic';
const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export async function GET(request:Request){
 const id=new URL(request.url).searchParams.get('id')||'';
 if(!uuid.test(id))return new Response(null,{status:404});
 const db=await supabase();
 const auth=await db.auth.getUser();
 if(auth.error||!auth.data.user)return new Response(null,{status:401});
 const r=await db.rpc('nautical_file_read',{p_file:id});
 const file=r.data as {mime?:string;filename?:string;base64?:string}|null;
 const base64=file?.base64?.replace(/\s/g,'')||'';
 if(r.error||!file||!file.mime||!base64||base64.length>950000)return new Response(null,{status:404});
 if(!['image/jpeg','image/png','application/pdf'].includes(file.mime))return new Response(null,{status:404});
 const filename=String(file.filename||'documento').replace(/[\r\n"\\]/g,'').slice(0,120)||'documento';
 return new Response(new Uint8Array(Buffer.from(base64,'base64')),{headers:{'Content-Type':file.mime,'Content-Disposition':'inline; filename="'+filename+'"; filename*=UTF-8\'\''+encodeURIComponent(filename),'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Content-Security-Policy':"default-src 'none'"}});
}
