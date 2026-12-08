import {NextResponse} from 'next/server';
import {supabase,configured} from '../../../lib/supabase';
import {maryReadIntent,bookingReadReply,financeReadReply} from '../../../lib/mary-read.mjs';
export const dynamic='force-dynamic';
const response=(reply:string,status=200)=>NextResponse.json({reply},{status,headers:{'Cache-Control':'no-store'}});
export async function POST(request:Request){
 try{
  if(!configured())return response('ERP indisponível.',503);
  const origin=request.headers.get('origin');if(origin&&origin!==new URL(request.url).origin)return response('Origem inválida.',403);
  if(Number(request.headers.get('content-length')||0)>10000)return response('Mensagem muito longa.',413);
  const raw=await request.text();if(raw.length>10000)return response('Mensagem muito longa.',413);
  const payload=JSON.parse(raw);if(!payload||typeof payload.message!=='string'||Object.keys(payload).some(k=>k!=='message')||payload.message.length>2000)return response('Mensagem inválida.',400);
  const db=await supabase();const {data:auth,error:authError}=await db.auth.getUser();if(authError||!auth.user)return response('Sessão inválida.',401);
  const {data:m,error}=await db.from('memberships').select('role,active').eq('user_id',auth.user.id).eq('active',true).maybeSingle();if(error||!m||!['admin','manager','finance','operator'].includes(m.role))return response('Acesso negado.',403);
  if(m.role!=='operator'){const {data:aal,error:ae}=await db.auth.mfa.getAuthenticatorAssuranceLevel();if(ae||aal?.currentLevel!=='aal2')return response('Validação MFA necessária.',403);}
  const q=maryReadIntent(payload.message);
  if(!q)return response('Nesta versão de desenvolvimento, consulto dados autorizados em modo somente leitura. Experimente: reservas hoje, reservas últimos 7 dias ou rascunhos financeiros hoje. Não executo pagamentos ou confirmo reservas.');
  if(q.intent==='bookings'){
   if(!['admin','manager','operator'].includes(m.role))return response('Seu perfil não tem acesso às reservas.',403);
   const {data,error}=await db.rpc('staff_booking_summary',{p_from:q.fromUtc,p_to:q.toUtc});if(error)return response('Não foi possível consultar as reservas.',503);return response(bookingReadReply(data||[],q));
  }
  if(!['admin','finance'].includes(m.role))return response('Seu perfil não tem acesso ao financeiro.',403);
  const {data,error:fe}=await db.rpc('finance_draft_summary',{p_from:q.from,p_to:q.to});if(fe)return response('Não foi possível consultar o financeiro.',503);return response(financeReadReply(data||[],q));
 }catch{return response('Não foi possível processar a consulta.',400);}
}
