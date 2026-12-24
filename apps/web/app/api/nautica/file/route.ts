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
 if(r.error||!file||!file.mime||!base64)return new Response(null,{status:404});
 if(!['image/jpeg','image/png','application/pdf'].includes(file.mime))return new Response(null,{status:404});
 const filename=String(file.filename||'documento').replace(/[\r\n"\\]/g,'').slice(0,120)||'documento';
 return new Response(new Uint8Array(Buffer.from(base64,'base64')),{headers:{'Content-Type':file.mime,'Content-Disposition':'inline; filename="'+filename+'"; filename*=UTF-8\'\''+encodeURIComponent(filename),'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Content-Security-Policy':"default-src 'none'"}});
}
export async function POST(request:Request){
 const db=await supabase();
 const auth=await db.auth.getUser();
 if(auth.error||!auth.data.user)return Response.json({ok:false,message:'Entre novamente para anexar o arquivo.'},{status:401});
 const form=await request.formData();
 const vessel=String(form.get('vessel_id')||'');
 const kind=String(form.get('kind')||'');
 const name=String(form.get('name')||'').replace(/[\u0000-\u001f\u007f]/g,'').trim().slice(0,120);
 const file=form.get('file');
 if(!uuid.test(vessel)||(kind!=='document'&&kind!=='photo')||name.length<1||!(file instanceof File)||file.size<16)return Response.json({ok:false,message:'Arquivo inválido.'},{status:400});
 const bytes=new Uint8Array(await file.arrayBuffer());
 const {inspectBytes}=await import('../../../../lib/nautical-sheet.mjs');
 const scan=inspectBytes(bytes);
 if(!scan.ok)return Response.json({ok:false,message:scan.message},{status:400});
 const mime=scan.kind==='pdf'?'application/pdf':scan.kind==='png'?'image/png':'image/jpeg';
 if(scan.kind==='webp')return Response.json({ok:false,message:'Envie a imagem em JPG ou PNG.'},{status:400});
 let binary='';
 for(let i=0;i<bytes.length;i+=0x8000)binary+=String.fromCharCode(...bytes.subarray(i,i+0x8000));
 const r=await db.rpc('nautical_file_put',{p_vessel:vessel,p_kind:kind,p_name:name,p_mime:mime,p_base64:btoa(binary)});
 if(r.error||!r.data)return Response.json({ok:false,message:r.error?.code==='23514'?'Esta embarcação já tem o máximo de arquivos.':r.error?.code==='42501'?'Sem permissão para anexar neste departamento.':'Não foi possível anexar o arquivo.'},{status:400});
 return Response.json({ok:true,message:'Arquivo anexado.'});
}
