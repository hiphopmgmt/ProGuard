import Link from 'next/link';
import {randomUUID} from 'node:crypto';
import {access} from '../../../../lib/access';
import {runStaffOperation} from '../../sprint04-actions';
import {PendingSubmit} from '../../pending-submit';

type Review={inbox_id:string;thread_id:string;vessel_id:string;reviewed_inbox:string;name:string;
 version:number;capacity:number|null;may_fuel:boolean;cleared:boolean;expires_at:string};
type Fuel={cycle_id:string;vessel_id:string;name:string;version:number;stage:string;fuel:string;fuel_liters:number|null};

export default async function LaunchReviews({searchParams}:{searchParams:Promise<{thread?:string;result?:string}>}){
 const {db,membership}=await access();
 if(!membership||!['admin','manager','operator'].includes(membership.role))return <p>Sem acesso à revisão de descidas.</p>;
 const {thread,result}=await searchParams;
 const {data,error}=await db.rpc('mary_launch_reviews',{p_thread:thread||null});
 return <>
  <Link href="/erp/embarcacoes">Voltar para embarcações</Link>
  <h1>Revisar descidas</h1>
  {result&&<p role="status">{result==='saved'?'Operação registrada.':'Não foi possível registrar. Confira as condições e atualize a solicitação.'}</p>}
  {error?<p role="alert">Não foi possível consultar as solicitações.</p>:<>
   <section className="panel">
    <h2>Solicitações da Mary</h2>
    {!data?.pending?.length&&<p>Nenhuma solicitação disponível.</p>}
    {(data?.pending as Review[]??[]).map(row=><article key={row.inbox_id}>
     <h3>{row.name}</h3>
     <p>Revisar até {new Date(row.expires_at).toLocaleTimeString('pt-BR',{timeZone:'America/Fortaleza',hour:'2-digit',minute:'2-digit'})}</p>
     <Link href={'/erp/mary?thread='+row.thread_id}>Conferir conversa</Link>
     {row.cleared&&row.capacity?<form action={runStaffOperation} className="form-grid">
      {Object.entries({action:'launch',key:randomUUID(),vessel_id:row.vessel_id,version:row.version,
       thread_id:row.thread_id,inbox_id:row.inbox_id,reviewed_inbox:row.reviewed_inbox}).map(([name,v])=><input key={name} type="hidden" name={name} value={v}/>)}
      <label>Saída prevista (Fortaleza)<input name="planned_departure" type="datetime-local" required/></label>
      <label>Retorno previsto (Fortaleza)<input name="planned_return" type="datetime-local" required/></label>
      <label>Ocupantes<input name="occupancy" type="number" required min={1} max={row.capacity}/></label>
      <label>Responsável<input name="responsible" required maxLength={160}/></label>
      <label>Destino<input name="destination" required maxLength={240}/></label>
      <label>Abastecimento<select name="fuel"><option value="none">Nenhum</option>{row.may_fuel&&<>
       <option value="full">Completar tanque</option><option value="liters">Quantidade autorizada</option>
      </>}</select></label>
      {row.may_fuel&&<label>Litros, quando aplicável<input name="fuel_liters" type="number" min={0.01} step={0.01}/></label>}
      <label><input name="confirmed" type="checkbox" required/> Conferi os dados e a autorização do cliente</label>
      <PendingSubmit className="primary">Registrar solicitação</PendingSubmit>
     </form>:<p>O cadastro, a capacidade ou a situação financeira exige revisão.</p>}
    </article>)}
   </section>
   <section className="panel">
    <h2>Abastecimentos solicitados</h2>
    {!data?.fuel?.length&&<p>Nenhum abastecimento em aberto.</p>}
    {(data?.fuel as Fuel[]??[]).map(row=><article key={row.cycle_id}>
     <h3>{row.name}</h3>
     <p>{row.fuel==='full'?'Completar tanque':row.fuel_liters+' L solicitados'}</p>
     {row.stage==='preparing'?<form action={runStaffOperation} className="form-grid">
      {Object.entries({action:'fuel',key:randomUUID(),vessel_id:row.vessel_id,version:row.version,cycle_id:row.cycle_id}).map(([name,v])=><input key={name} type="hidden" name={name} value={v}/>)}
      {row.fuel==='liters'&&<label>Volume medido ao concluir (L)<input name="meter_liters" type="number" min={0.01} step={0.01} required/></label>}
      <label>Referência da execução<input name="evidence" minLength={3} maxLength={160} required/></label>
      <label><input name="confirmed" type="checkbox" required/> Conferi a execução física</label>
      <PendingSubmit className="primary">Registrar abastecimento</PendingSubmit>
     </form>:<p>Inicie a preparação no painel da embarcação.</p>}
    </article>)}
   </section>
  </>}
 </>;
}
