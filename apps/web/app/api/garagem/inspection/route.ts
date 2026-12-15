import {access} from '../../../../lib/access';
export const dynamic = 'force-dynamic';
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export async function GET(request: Request) {
 const id = new URL(request.url).searchParams.get('id') || '';
 if (!uuid.test(id)) return new Response(null, {status:404});
 const {db,membership}=await access();
 if (!membership || !['admin','manager','operator'].includes(membership.role)) return new Response(null, {status:403});
 const result = await db.rpc('garage_inspection_read', {p_id:id});
 const photo = result.data && typeof result.data === 'object' ? result.data as {mime?:unknown; base64?:unknown} : null;
 const mime = photo?.mime;
 const base64 = photo?.base64;
 if (result.error || (mime !== 'image/jpeg' && mime !== 'image/png') || typeof base64 !== 'string' || base64.length > 480000) return new Response(null, {status:404});
 return new Response(new Uint8Array(Buffer.from(base64, 'base64')), {headers:{'Content-Type':mime, 'Cache-Control':'private, no-store', 'X-Content-Type-Options':'nosniff', 'Content-Security-Policy':"default-src 'none'"}});
}
