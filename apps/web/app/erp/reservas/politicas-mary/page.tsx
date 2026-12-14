import Link from 'next/link';
import {randomUUID} from 'node:crypto';
import {access} from '../../../../lib/access';
import {runStaffOperation} from '../../sprint04-actions';
import {PendingSubmit} from '../../pending-submit';

type Service={service_id:string;name:string;active:boolean;version:number;price_count:number;
 payment_method?:string;terms_reference?:string;resources:{id:string;name:string}[];
 shifts:{id:string;resource_id:string;starts_at:string;ends_at:string;capacity:number}[]} & Record<string,unknown>;
const fields=[
 ['deposit_bps','Sinal em pontos-base',0,10000],
 ['max_party','Capacidade máxima',1,500],
 ['duration_step','Intervalo mínimo em minutos',1,1440],
 ['max_minutes','Duração máxima em minutos',1,43200],
 ['horizon_days','Antecedência máxima em dias',1,365],
 ['quote_minutes','Validade da proposta em minutos',5,120],
 ['cancellation_minutes','Antecedência para cancelar (min)',0,525600],
 ['reschedule_minutes','Antecedência para reagendar (min)',0,525600],
] as const;
export default async function MaryPolicies({searchParams}:{searchParams:Promise<{result?:string}>}){
 const {db,membership}=await access();
 if(!membership||!['admin','manager'].includes(membership.role))return <p>Sem acesso à gestão de políticas.</p>;
 const {result}=await searchParams;
 const {data,error}=await db.rpc('mary_service_readiness');
 function fieldsFor(action:string,s:Service){
  return Object.entries({action,key:randomUUID(),service_id:s.service_id,version:s.version})
   .map(([name,value])=><input key={name} type="hidden" name={name} value={value}/>);
 }
 return <>
  <Link href="/erp/reservas/comercial">Voltar à central comercial</Link>
  <h1>Políticas e escalas da Mary</h1>
  {result&&<p role="status">{result==='saved'?'Registro atualizado.':'A atualização foi recusada. Confira os dados e a versão atual.'}</p>}
  {error?<p role="alert">Não foi possível consultar o catálogo.</p>:<>
   {!data?.length&&<p>Nenhum serviço no escopo.</p>}
   {(data as Service[]??[]).map(service=><section key={service.service_id} className="panel">
    <h2>{service.name}</h2>
    <p>{service.active?'Ativo':'Rascunho'} · {service.price_count} tarifa(s) vigente(s) · {service.shifts.length} escala(s)</p>
    {service.active&&<details><summary>Editar política aprovada</summary>
     <form action={runStaffOperation} className="form-grid">
      {fieldsFor('policy',service)}
      <label>Pagamento<select name="payment_method" defaultValue={service.payment_method??'advance'}><option value="advance">Sinal antecipado</option><option value="pix_onsite">Pix no local</option></select></label>
      {fields.map(([name,label,min,max])=><label key={name}>{label}<input name={name} type="number" defaultValue={typeof service[name]==='number'?Number(service[name]):undefined} min={min} max={max} required={name!=='deposit_bps'}/></label>)}
      <label>Referência dos termos aprovados<input name="terms_reference" defaultValue={service.terms_reference??''} minLength={3} maxLength={400} required/></label>
      <label><input name="confirmed" type="checkbox" required/> Conferi os termos comerciais</label>
      <PendingSubmit>Salvar política</PendingSubmit>
     </form>
    </details>}
    {service.version>0&&service.resources.length>0&&<details><summary>Registrar escala aprovada</summary>
     <form action={runStaffOperation} className="form-grid">
      {fieldsFor('shift',service)}
      <label>Recurso<select name="resource_id" required>{service.resources.map(r=><option key={r.id} value={r.id}>{r.name}</option>)}</select></label>
      <label>Início (Fortaleza)<input type="datetime-local" name="starts_at" required/></label>
      <label>Fim (Fortaleza)<input type="datetime-local" name="ends_at" required/></label>
      <label>Capacidade<input name="capacity" type="number" min={1} max={500} required/></label>
      <label>Referência da escala<input name="staffing_ref" required minLength={3} maxLength={160}/></label>
      <label><input name="confirmed" type="checkbox" required/> Conferi o recurso e a escala</label>
      <PendingSubmit>Salvar escala</PendingSubmit>
     </form>
    </details>}
   </section>)}
  </>}
 </>;
}
