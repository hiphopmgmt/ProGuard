'use server';
import { access } from '../../../lib/access';
import { validCenterRequest, roles, globalActions, type CenterRequest, type CenterResult, type Snapshot } from '../../../lib/mary-center';

// Server Actions provide origin checking. RPCs recheck auth, department, MFA,
// consent and current ownership under lock for every decision.
export async function centerAction(input:CenterRequest):Promise<CenterResult>{
 const {db,user,membership}=await access();
 const denied='Seu acesso à central mudou. Verifique a sessão e o departamento.';
 if(!membership || !Object.hasOwn(roles,membership.role))return {data:null,problem:denied};
 try {
   if(!validCenterRequest(input))return {data:null,problem:'Solicitação inválida. Atualize a central.'};
   let problem:string|undefined;
   const d=input.decision;
   if(d){
     const {data,error}=await db.rpc('mary_center_decide',{
       p_verb:d.verb,p_thread:globalActions.has(d.verb)?null:input.thread,p_version:d.version,p_request:d.request,p_input:d.input,
     });
     if(error||data!==true) {
       problem=error?.code==='42501'?'Ação não autorizada. Confira o vínculo, o consentimento e a sua permissão.':
         error?.code==='40001'||error?.code==='55P03'?'Outra pessoa atualizou este atendimento. Confira os dados antes de continuar.':
         'Não foi possível confirmar a ação. Verifique o estado atual antes de tentar de novo.';
     }
   }
   const {data,error}=await db.rpc('mary_center_read',{p_thread:input.thread,p_page:input.page});
   if(error||!data ||data.actor!==user.id ||data.role!==membership.role || !Array.isArray(data.queue) ||
      !data.settings || !data.metrics || !Array.isArray(data.knowledge) || !Array.isArray(data.trail)) {
     return {data:null,problem:error?.code==='42501'?denied:'Não foi possível atualizar a central. Confira o atendimento antes de repetir qualquer ação.'};
   }
   if(input.thread && data.detail?.id!==input.thread)
     return {data:null,problem:'A conversa não está disponível nesta página ou no seu departamento.'};
   const snapshot=data as Snapshot;
   const thread=snapshot.detail?.id;
   if(!thread)return {data:snapshot,problem};
   const [launch,media]=await Promise.all([
     db.rpc('mary_launch_notes',{p_thread:thread}),
     db.rpc('mary_media_read',{p_thread:thread}),
   ]);
   return {data:snapshot,problem,
     launchNote:!launch.error&&typeof launch.data?.reply==='string'?launch.data.reply:undefined,
     mediaReviews:!media.error&&Array.isArray(media.data)
       ?media.data.filter(r=>typeof r?.summary==='string'&&typeof r.clarification==='string'):undefined};
 }catch{
   return {data:null,problem:'Não foi possível confirmar a comunicação com o ERP. Atualize a central para consultar o estado atual.'};
 }
}
