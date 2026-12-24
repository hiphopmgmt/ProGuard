'use server';
import {GARAGE_JET_ONLY,technicalFields,vesselClass} from '../../../lib/nautical-technical-fields';
import {berthIntent,inspectBytes,validBerth,validDocument} from '../../../lib/nautical-sheet.mjs';
import {access} from '../../../lib/access';
import {revalidatePath} from 'next/cache';
const uuid=(s:string)=>/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(s);
const val=(f:FormData,k:string)=>String(f.get(k)??'').trim();
const optional=(f:FormData,k:string)=>val(f,k)||null;
function timestamp(f:FormData,k:string){const v=val(f,k);if(!v)return null;if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(v))throw Error('Horário inválido');const d=new Date(v+':00-03:00');if(!Number.isFinite(d.valueOf())||new Date(d.valueOf()-10800000).toISOString().slice(0,16)!==v)throw Error('Horário inválido');return d.toISOString();}
function number(f:FormData,k:string){const v=val(f,k).replace(/,/g,'.');if(!v)return null;if(!/^\d+(?:\.\d{1,2})?$/.test(v)||!Number.isFinite(Number(v)))throw Error('Número inválido');return Number(v);}
const version=(f:FormData)=>{const n=Number(val(f,'version'));if(!Number.isSafeInteger(n)||n<1)throw Error('Versão inválida');return n;};
function berthError(error?:{message?:string}|null){
 const message=error?.message??'';
 if(message.includes('blocks A and B'))return GARAGE_JET_ONLY;
 if(message.includes('Incompatible berth'))return 'Vaga incompatível. Confira tipo, dimensões, peso e reboque.';
 if(message.includes('Occupied berth'))return 'Vaga ocupada. Escolha outra vaga.';
 if(/Unknown berth|Unknown block|Berth block mismatch|Invalid berth/.test(message))return 'Confira o bloco e a vaga no mapa da garagem.';
 return '';
}
export type NauticalResult={ok:boolean;message:string;id?:string;version?:number};
export async function nauticalForm(f:FormData):Promise<NauticalResult>{
 try{
  const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))return {ok:false,message:'Acesso restrito.'};
  const operation=val(f,'operation'),key=val(f,'key'),vessel=val(f,'vessel_id');if(!uuid(key)||operation!=='register'&&!uuid(vessel))throw Error('Referência inválida');
  if(operation==='photo'){
   const file=f.get('photo');if(!(file instanceof File)||file.size<16||file.size>350000||!['image/jpeg','image/png'].includes(file.type))return {ok:false,message:'Use uma foto JPEG ou PNG de até 350 KB.'};
   const current=version(f);
   const r=await db.rpc('nautical_photo_put',{p_vessel:vessel,p_mime:file.type,p_base64:Buffer.from(await file.arrayBuffer()).toString('base64'),p_version:current});
   if(r.error||r.data!==true)throw Error('Não foi possível salvar a foto. Confira a versão e o formato.');
   revalidatePath('/erp/embarcacoes');return {ok:true,message:'Foto atualizada.',id:vessel,version:current+1};
  }else if(operation==='message'){
   const body=val(f,'body');if(body.length<1||body.length>1000)throw Error('Mensagem inválida');
   const r=await db.rpc('nautical_send_customer',{p_vessel:vessel,p_body:body,p_key:key});if(r.error||!r.data)throw Error('Não foi possível enviar. É necessária uma conversa WhatsApp verificada do proprietário com janela ativa.');
   revalidatePath('/erp/inbox');return {ok:true,message:'Mensagem enfileirada para envio ao WhatsApp do proprietário. Acompanhe a confirmação de entrega no Inbox.'};
  }else{
   const data:Record<string,unknown>=operation==='register'?{department_id:val(f,'department_id'),owner_id:val(f,'owner_id')}:operation==='link_finance'?{vessel_id:vessel}:{vessel_id:vessel,version:version(f)};
   let profile:Record<string,string|null>={};
   let berth:{ok:boolean;block:string;code:string}|null=null;
   if(operation==='register'||operation==='edit'){
    if(f.has('name'))data.name=val(f,'name');if(f.has('registration'))data.registration=val(f,'registration');
    if(f.has('owner_id'))data.owner_id=val(f,'owner_id');
    for(const k of ['capacity','fuel_liters','fuel_percent','engine_interval_days','fuel_warning_percent'])if(f.has(k))data[k]=number(f,k);
    if(f.has('trailer'))data.trailer=val(f,'trailer');if(f.has('notes'))data.notes=val(f,'notes');
    profile={};for(const field of technicalFields){const k='tech:'+field.key;if(f.has(k)){const raw=field.kind==='decimal'?val(f,k).replace(/,/g,'.'):val(f,k);profile[field.key]=raw||null;}}
    const maxYear=new Date().getFullYear()+2;
    for(const field of technicalFields)if(field.kind==='year'&&profile[field.key]&&(!/^\d{4}$/.test(profile[field.key]!)||Number(profile[field.key])<1800||Number(profile[field.key])>maxYear))throw Error('Ano inválido. Use um ano entre 1800 e '+maxYear+'.');
    if(Object.keys(profile).length)data.technical_profile=profile;
    if(operation==='register'){
     if(!profile.insurance_company||!profile.insurance_policy)throw Error('Informe a seguradora e a apólice. O seguro da embarcação é obrigatório.');
     if(vesselClass(profile.vessel_type)==='jet'&&!profile.garage_plan)throw Error('Escolha o plano de garagem do jet ski: avulso (R$ 600,00) ou anual (R$ 420,00 por mês).');
    }
    berth=berthIntent(profile.berth_block||'',profile.storage_slot||'');
    if(berth&&!berth.ok)throw Error('Confira o bloco e a vaga. A vaga começa com a letra do bloco, como A1 ou B10.');
    if(operation==='register'&&berth?.ok&&berth.code&&(berth.block==='A'||berth.block==='B')&&vesselClass(profile.vessel_type)!=='jet')throw Error(GARAGE_JET_ONLY);
    const departments=f.getAll('department_ids').map(item=>String(item));
    if(departments.length){if(departments.length>8||departments.some(item=>!uuid(item)))throw Error('Departamentos inválidos.');data.department_ids=[...new Set(departments)];}
   }
   if(['register','edit','request'].includes(operation)){
    for(const k of ['planned_departure','planned_return'])if(f.has(k))data[k]=timestamp(f,k);
    if(f.has('occupancy'))data.occupancy=number(f,'occupancy');
    for(const k of ['responsible','destination'])if(f.has(k))data[k]=optional(f,k);
   }
   if(operation==='advance'||operation==='engine_turn'){data.confirmed=f.get('confirmed')==='yes';data.evidence=val(f,'evidence');if(operation==='advance')data.event=val(f,'event');}
   if(operation==='link_finance'){if(membership.role!=='admin'||f.get('confirmed')!=='yes')throw Error('Super Admin deve conferir o vínculo.');data.obligation_id=val(f,'obligation_id');data.evidence=val(f,'evidence');}
   if(!['register','edit','request','advance','engine_turn','link_finance'].includes(operation))throw Error('Operação inválida');
   const r=await db.rpc('nautical_action',{p_operation:operation,p_data:data,p_key:key,p_source:'erp'});
   if(r.error||!r.data?.id){const exact=berthError(r.error);const pending=String(r.error?.message??'').includes('Pagamento pendente');const msg=exact||(pending?'A descida só pode ser concluída depois do pagamento.':r.error?.code==='23505'?'Registro ou referência já existente.':r.error?.code==='23514'?'Confira a etapa, a versão, a capacidade e os dados obrigatórios.':r.error?.code==='42501'?'Acesso ou vínculo não autorizado.':r.error?.code==='22023'?'Confira os departamentos e os dados informados.':'Não foi possível confirmar o registro.');return {ok:false,message:msg};}
   revalidatePath('/erp/embarcacoes');
   const saved=r.data as {id?:string;version?:number;notice?:{queued?:boolean;pix?:boolean;pending?:boolean}};
   const savedId=typeof saved.id==='string'?saved.id:undefined;
   const notice=saved.notice;
   const sent=notice?.queued?(notice.pix?' Mensagem e código Pix enfileirados para o WhatsApp do proprietário.':' Mensagem enfileirada para o WhatsApp do proprietário.'):notice?' A mensagem ao proprietário não saiu: falta uma conversa WhatsApp verificada com janela ativa.':'';
   const message=(operation==='register'?'Embarcação cadastrada.':operation==='request'?'Descida solicitada.':operation==='advance'?'Movimentação registrada.':operation==='engine_turn'?'Giro Motor registrado.':'Registro atualizado.')+sent;
   if(savedId&&(operation==='register'||operation==='edit')&&('storage_slot' in profile||'berth_block' in profile))revalidatePath('/erp/garagem');
   return {ok:true,message,id:savedId,version:typeof saved.version==='number'?saved.version:undefined};
  }
 }catch(e){return {ok:false,message:e instanceof Error?e.message:'Não foi possível confirmar a operação.'};}
}

// Same authenticated CRM write path, with a stable client-generated ID for safe retries.
export async function nauticalCreateOwner(input:{id:string;department_id:string;name:string;phone:string;email:string;document:string;address:string;first_payment:boolean;pay_method:'boleto'|'pix';pay_day:number;photo_mime?:'image/jpeg'|'image/png';photo_base64?:string}):Promise<{ok:boolean;message:string;owner?:{id:string;name:string;department_id:string}}>{
 try{
 const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))throw Error('Acesso restrito.');
 const id=input.id,department_id=input.department_id,name=input.name.trim(),phone=input.phone.trim(),email=input.email.trim(),address=input.address.trim();
 const document=input.document.replace(/\D/g,'');
 if(!uuid(id)||!uuid(department_id)||name.length<2||name.length>150||phone.length>30||email.length>254||email&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))throw Error('Confira os dados do proprietário.');
 if(!validDocument(document))throw Error('Informe um CPF ou CNPJ válido.');
 if(address.length<5||address.length>300)throw Error('Informe o endereço do proprietário.');
 if(input.pay_method!=='boleto'&&input.pay_method!=='pix')throw Error('Escolha boleto ou Pix.');
 if(!Number.isInteger(input.pay_day)||input.pay_day<1||input.pay_day>28)throw Error('O dia de pagamento fica entre 1 e 28.');
 if(phone&&(phone.replace(/\D/g,'').length<7||!/^[+]?[0-9 ()-]{7,30}$/.test(phone)))throw Error('Confira o telefone. Use números, espaços, parênteses ou hífen, com pelo menos 7 dígitos.');
 const scope=await db.rpc('nautical_board');if(scope.error||!Array.isArray(scope.data?.departments)||!scope.data.departments.some((d:{id:string})=>d.id===department_id))throw Error('Departamento não autorizado.');
 const previous=await db.from('customers').select('id,name,department_id,phone,email').eq('id',id).is('archived_at',null).maybeSingle();
 if(previous.error)throw Error('Não foi possível validar o cadastro.');
 const owner={id,name,department_id};
 if(previous.data){
  if(previous.data.name!==name||previous.data.department_id!==department_id||(previous.data.phone??'')!==phone||(previous.data.email??'')!==email)throw Error('Referência já utilizada com outros dados.');
 }else{
  const result=await db.from('customers').insert({id,department_id,name,phone:phone||null,email:email||null}).select('id,name,department_id').single();
  if(result.error||!result.data)throw Error(result.error?.code==='23514'?'Confira o telefone e o e-mail. O telefone precisa ter pelo menos 7 dígitos.':result.error?.code==='42501'?'Sem permissão para cadastrar proprietário neste departamento.':'Não foi possível cadastrar o proprietário. Confira as permissões e dados.');
 }
 const bill=await db.rpc('nautical_owner_billing_put',{p_customer:id,p_document:document,p_address:address,p_first:input.first_payment===true,p_method:input.pay_method,p_day:input.pay_day});
 if(bill.error)return {ok:false,message:'O proprietário entrou no CRM, mas a cobrança não foi salva. Salve novamente com os mesmos dados.',owner};
 if(input.photo_base64&&(input.photo_mime==='image/jpeg'||input.photo_mime==='image/png')){const photo=await db.rpc('customer_photo_put',{p_customer:id,p_mime:input.photo_mime,p_base64:input.photo_base64});if(photo.error)return {ok:true,message:'Proprietário cadastrado no CRM. A foto da carteira não foi gravada.',owner};}
 revalidatePath('/erp/crm');revalidatePath('/erp/embarcacoes');return {ok:true,message:'Proprietário cadastrado no CRM.',owner};
 }catch(e){return {ok:false,message:e instanceof Error?e.message:'Cadastro não confirmado.'};}
}
export async function nauticalStoreFile(input:{vessel_id:string;kind:'document'|'photo';name:string;mime:string;base64:string}):Promise<{ok:boolean;message:string}>{
 try{
  const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))return {ok:false,message:'Acesso restrito.'};
  const name=input.name.replace(/[\u0000-\u001f\u007f]/g,'').trim().slice(0,120);
  if(!uuid(input.vessel_id)||(input.kind!=='document'&&input.kind!=='photo')||!['image/jpeg','image/png','application/pdf'].includes(input.mime)||name.length<1||typeof input.base64!=='string'||input.base64.length<16||input.base64.length>900000)return {ok:false,message:'Arquivo inválido.'};
  const scan=inspectBytes(Buffer.from(input.base64,'base64'));
  if(!scan.ok)return {ok:false,message:scan.message};
  const r=await db.rpc('nautical_file_put',{p_vessel:input.vessel_id,p_kind:input.kind,p_name:name,p_mime:input.mime,p_base64:input.base64});
  if(r.error||!r.data)return {ok:false,message:r.error?.code==='23514'?'Esta embarcação já tem o máximo de 6 arquivos.':r.error?.code==='42501'?'Sem permissão para anexar neste departamento.':'Não foi possível anexar o arquivo.'};
  revalidatePath('/erp/embarcacoes');return {ok:true,message:'Arquivo anexado.'};
 }catch(e){return {ok:false,message:e instanceof Error?e.message:'Não foi possível anexar o arquivo.'};}
}
export async function nauticalRequestFuel(input:{department_id:string;vessel_name:string}):Promise<{ok:boolean;message:string}>{
 try{
  const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))return {ok:false,message:'Acesso restrito.'};
  const name=input.vessel_name.trim().slice(0,120)||'embarcação';
  if(!uuid(input.department_id))return {ok:false,message:'Escolha o departamento principal.'};
  const scope=await db.rpc('nautical_board');
  if(scope.error||!Array.isArray(scope.data?.departments)||!scope.data.departments.some((d:{id:string})=>d.id===input.department_id))return {ok:false,message:'Departamento não autorizado.'};
  const created=await db.from('operational_tasks').insert({department_id:input.department_id,title:`Abastecer ${name}`.slice(0,200),description:'Solicitação de abastecimento registrada no cadastro da embarcação.'}).select('id').single();
  if(created.error)return {ok:false,message:'Não foi possível abrir a solicitação de abastecimento.'};
  revalidatePath('/erp/tarefas');return {ok:true,message:'Abastecimento solicitado para a equipe.'};
 }catch(e){return {ok:false,message:e instanceof Error?e.message:'Não foi possível solicitar o abastecimento.'};}
}
export async function nauticalAddBlock(code:string):Promise<{ok:boolean;message:string;code?:string}>{
 try{
  const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))return {ok:false,message:'Acesso restrito.'};
  const name=code.trim().replace(/\s+/g,' ');
  if(name.length<1||name.length>40)return {ok:false,message:'Dê um nome de até 40 caracteres para o bloco.'};
  const created=await db.rpc('nautical_berth_add_block',{p_code:name});
  if(created.error||typeof created.data!=='string')return {ok:false,message:created.error?.code==='42501'?'Sem acesso à garagem náutica.':created.error?.code==='22023'?'Use letras ou números no nome do bloco.':'Não foi possível criar o bloco.'};
  revalidatePath('/erp/garagem');revalidatePath('/erp/embarcacoes');return {ok:true,message:'Bloco '+created.data+' disponível na garagem.',code:created.data};
 }catch(e){return {ok:false,message:e instanceof Error?e.message:'Não foi possível criar o bloco.'};}
}
export async function nauticalAddSlip(block:string,code:string):Promise<{ok:boolean;message:string;code?:string}>{
 try{
  const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))return {ok:false,message:'Acesso restrito.'};
  const berth=validBerth(block,code);
  if(!berth.ok||!berth.block||!berth.code)return {ok:false,message:/^[A-Z]$/.test(berth.block)?'A vaga do bloco '+berth.block+' começa com essa letra, como '+berth.block+'1.':'Informe o bloco e o código da vaga.'};
  const created=await db.rpc('nautical_slip_add',{p_block:berth.block,p_code:berth.code});
  if(created.error||typeof created.data!=='string')return {ok:false,message:created.error?.code==='23505'?'Essa vaga já existe.':created.error?.code==='42501'?'Sem acesso à garagem náutica.':'Não foi possível criar a vaga.'};
  revalidatePath('/erp/garagem');revalidatePath('/erp/embarcacoes');return {ok:true,message:'Vaga '+created.data+' criada.',code:created.data};
 }catch(e){return {ok:false,message:e instanceof Error?e.message:'Não foi possível criar a vaga.'};}
}
