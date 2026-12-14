import {PendingSubmit} from '../../pending-submit';
import {runStaffOperation} from '../../sprint04-actions';
import Link from 'next/link';import {randomUUID} from 'node:crypto';import {access} from '../../../../lib/access';import {Result,displayTime} from '../../operational-ui';import {parseLocal,intBetween,reasonLabels,quoteLabels,moneyMinor} from '../../../../lib/mary-sales.mjs';import {createQuote,convertQuote,approveQuoteTerms,withdrawQuote} from './actions';
type Service={id:string;name:string;code:string;department_id:string;pricing_unit:string};
type Quote={id:string;customer_id:string;customer_name:string;thread_id:string|null;service_name:string;resource_name:string;service_start:string;service_end:string;party_size:number;total_minor:number;required_minor:number;terms_reference:string;status:string;expires_at:string;booking_id:string|null;booking_version:number|null;booking_status:string|null;hold_expires_at:string|null;booking_code:string|null;payment_terms_registered:boolean;created_at:string;can_manage:boolean};
type Candidate={status:string;reason?:string;resources?:{id:string;name:string}[];total_minor?:number;required_minor?:number;checked_at?:string;terms_reference?:string};
const uuid=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
const bookingLabels:Record<string,string>={HELD:'Bloqueio temporário',PENDING_PAYMENT:'Aguardando pagamento',CONFIRMED:'Confirmada',EXPIRED:'Expirada',CANCELLED:'Cancelada',NEEDS_RECONCILIATION:'Conciliação necessária',CHECKED_IN:'Check-in',IN_PROGRESS:'Em andamento',COMPLETED:'Concluída',NO_SHOW:'Não compareceu'};
type Params={service?:string;start?:string;end?:string;party?:string;customer?:string;thread?:string;result?:string;saved?:string;error?:string};
export default async function Sales({searchParams}:{searchParams:Promise<Params>}){
 const p=await searchParams;const {db,membership}=await access();if(!membership||!['admin','manager','operator'].includes(membership.role))return <p role="alert">Sem acesso comercial.</p>;
 const manager=['admin','manager'].includes(membership.role);
 const customer=uuid(p.customer)?p.customer:null,thread=uuid(p.thread)?p.thread:null;
 const [catalog,customers,quotes,policies,identity]=await Promise.all([db.rpc('list_staff_services'),db.from('customers').select('id,name,department_id').is('archived_at',null).order('name').limit(100),db.rpc('mary_sales_quotes_read',{p_customer:customer,p_thread:thread}),manager?db.rpc('mary_sales_policies_read'):Promise.resolve({data:[],error:null}),thread?db.rpc('mary_thread_identity',{p_thread:thread}):Promise.resolve({data:null,error:null})]);
 const identityOk=!thread||(!identity.error&&identity.data?.state==='verified'&&identity.data?.customer_id===customer);
 const services=(catalog.data||[]) as Service[];const s=services.find(v=>v.id===p.service);const start=parseLocal(p.start),end=parseLocal(p.end);let party=0;try{party=intBetween(p.party||'',1,500)}catch{}
 const candidate=identityOk&&s&&start&&end&&Date.parse(end)>Date.parse(start)&&party?await db.rpc('mary_sales_availability',{p_service:s.id,p_start:start,p_end:end,p_party:party}):null;
 const v=candidate?.data as Candidate|undefined;
 const eligible=((customers.data||[]) as {id:string;name:string;department_id:string}[]).filter(c=>c.department_id===s?.department_id&&(!customer||c.id===customer));
 const rows=(quotes.data||[]) as Quote[];
 return <div className="mary-sales"><Link href="/erp/reservas">Voltar às reservas</Link><h1>Central comercial da Mary</h1>{manager&&<Link href="/erp/reservas/politicas-mary">Políticas e escalas</Link>}{p.result&&<p role="status">{p.result==='saved'?'Registro atualizado.':'A operação foi recusada. Confira os dados da reserva.'}</p>}<p>Disponibilidade consultada diretamente no ERP, propostas com condições publicadas e conversão mediante aceite registrado. Nenhum envio externo.</p><Result status={p}/>{!identityOk&&<p role="alert">O vínculo da conversa precisa ser verificado e vigente. Retorne ao Inbox.</p>}
 <section className="panel"><h2 id="nova-proposta">Consultar e propor</h2>{catalog.error?<p role="alert">Catálogo indisponível.</p>:!services.length?<p>Nenhum serviço ativo. Cadastre serviços, recursos e preços reais no catálogo.</p>:<form className="form-grid" method="get">{customer&&<input type="hidden" name="customer" value={customer}/>}{thread&&<input type="hidden" name="thread" value={thread}/>}<label>Serviço<select name="service" required defaultValue={p.service||''}><option value="" disabled>Selecionar</option>{services.map(x=><option key={x.id} value={x.id}>{x.code} · {x.name}</option>)}</select></label><label>Início (Fortaleza)<input type="datetime-local" name="start" required defaultValue={p.start}/></label><label>Fim (Fortaleza)<input type="datetime-local" name="end" required defaultValue={p.end}/></label><label>Pessoas<input type="number" name="party" min={1} max={500} required defaultValue={p.party}/></label><PendingSubmit className="primary" disabled={!identityOk}>Consultar disponibilidade e preço</PendingSubmit></form>}
 {p.service&&!candidate&&<p>Selecione um intervalo válido e quantidade de pessoas.</p>}{candidate?.error&&<p role="alert">Consulta indisponível ou fora do escopo.</p>}{v?.status==='manual_review'&&<p role="status">{reasonLabels[v.reason||'']||'Condição comercial requer revisão humana.'}</p>}{v?.status==='unavailable'&&<p>Nenhum recurso candidato. Altere o intervalo.</p>}
 {v?.status==='candidate'&&s&&<div className="mary-sales-result"><div className="mary-sales-totals"><div><small>Total</small><h2>{moneyMinor(v.total_minor)}</h2></div><div><small>Sinal exigido</small><h2>{moneyMinor(v.required_minor)}</h2></div></div><p>Condição: {v.terms_reference} · Consultado {displayTime(v.checked_at||null)}</p><p>Proposta não bloqueia inventário. A conversão verifica novamente o preço, política e conflitos.</p><form action={createQuote} className="form-grid"><input type="hidden" name="service" value={s.id}/><input type="hidden" name="start" value={p.start}/><input type="hidden" name="end" value={p.end}/><input type="hidden" name="party" value={party}/><input type="hidden" name="key" value={randomUUID()}/>{thread&&<input type="hidden" name="thread" value={thread}/>}<label>Cliente<select name="customer" required defaultValue={customer||''}><option value="" disabled>Selecionar</option>{eligible.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></label><label>Recurso<select name="resource" required defaultValue=""><option value="" disabled>Selecionar</option>{(v.resources||[]).map(r=><option key={r.id} value={r.id}>{r.name}</option>)}</select></label><PendingSubmit className="primary" disabled={!eligible.length||!identityOk}>Emitir proposta interna</PendingSubmit></form><details><summary>Consultar este intervalo pelo chat da Mary</summary><code className="mary360-code">disponibilidade {s.id} {p.start} {p.end} {party}</code></details></div>}</section>
 <section className="panel"><h2>Pipeline de propostas</h2>{(customer||thread)&&<Link href="/erp/reservas/comercial">Ver todas no meu escopo</Link>}{quotes.error?<p role="alert">Propostas indisponíveis.</p>:!rows.length?<p>Nenhuma proposta no escopo.</p>:rows.map(q=><article key={q.id} className="mary-sales-offer"><div className="mary-sales-offer-head"><h3>{q.service_name} · {q.resource_name}</h3><span className="mary-sales-badge">{quoteLabels[q.status]||q.status}</span></div><p><Link href={'/erp/crm/'+q.customer_id}>{q.customer_name}</Link> · {q.party_size} pessoa(s) · {displayTime(q.service_start)} a {displayTime(q.service_end)}</p><div className="mary-sales-totals"><div><small>Total</small><strong>{moneyMinor(q.total_minor)}</strong></div><div><small>Sinal exigido</small><strong>{moneyMinor(q.required_minor)}</strong></div></div><small>Condição: {q.terms_reference} · validade {displayTime(q.expires_at)}</small>{q.booking_id&&<p>{q.booking_code||q.booking_id} · {bookingLabels[q.booking_status||'']||q.booking_status} {q.hold_expires_at&&q.booking_status==='HELD'&&' · até '+displayTime(q.hold_expires_at)}</p>}
 {q.status==='offered'&&<><form action={convertQuote} className="form-grid"><input type="hidden" name="quote" value={q.id}/><label>Referência do aceite do cliente<input name="evidence" minLength={3} maxLength={160} required/></label><label className="mary-media-check"><input type="checkbox" name="confirmed" value="yes" required/>Conferi o aceite e as condições. Autorizo o bloqueio temporário.</label><PendingSubmit className="primary">Registrar aceite e bloquear</PendingSubmit></form><form action={withdrawQuote}><input type="hidden" name="quote" value={q.id}/><PendingSubmit>Retirar proposta</PendingSubmit></form></>}
 {q.status==='converted'&&q.booking_status==='HELD'&&q.required_minor>0&&q.can_manage&&!q.payment_terms_registered&&<form action={approveQuoteTerms}><input type="hidden" name="quote" value={q.id}/><PendingSubmit className="primary">Aprovar condições e gerar rascunho financeiro</PendingSubmit></form>}{q.status==='converted'&&q.booking_status==='HELD'&&q.required_minor===0&&q.can_manage&&
 <form action={runStaffOperation} className="form-grid">
  <input type="hidden" name="action" value="confirm_onsite"/><input type="hidden" name="id" value={q.booking_id??''}/>
  <input type="hidden" name="version" value={q.booking_version??''}/><input type="hidden" name="key" value={randomUUID()}/>
  <label>Referência da conferência de elegibilidade<input name="evidence" required minLength={3} maxLength={160}/></label>
  <label>Elegibilidade válida até<input name="valid_through" type="date" required/></label>
  <label><input name="confirmed" type="checkbox" required/> Conferi a elegibilidade e o Pix no local</label>
  <PendingSubmit className="primary">Confirmar com Pix no local</PendingSubmit>
 </form>}
 {q.can_manage&&q.booking_id&&['HELD','PENDING_PAYMENT','CONFIRMED'].includes(q.booking_status??'')&&
 <form action={runStaffOperation} className="form-grid">
  <input type="hidden" name="action" value="reschedule"/><input type="hidden" name="id" value={q.booking_id}/>
  <input type="hidden" name="version" value={q.booking_version??''}/><input type="hidden" name="key" value={randomUUID()}/>
  <label>Nova saída (Fortaleza)<input type="datetime-local" name="start" required/></label>
  <PendingSubmit>Solicitar revisão do horário</PendingSubmit>
 </form>}
 {q.can_manage&&q.booking_id&&q.booking_status==='CONFIRMED'&&q.required_minor===0&&
 <form action={runStaffOperation} className="form-grid">
  <input type="hidden" name="action" value="reschedule_onsite"/><input type="hidden" name="id" value={q.booking_id}/>
  <input type="hidden" name="version" value={q.booking_version??''}/><input type="hidden" name="key" value={randomUUID()}/>
  <label>Nova saída (Fortaleza)<input type="datetime-local" name="start" required/></label>
  <label>Referência do aceite do cliente<input name="reason" minLength={3} maxLength={160} required/></label>
  <label><input name="confirmed" type="checkbox" required/> Conferi o aceite e a nova saída</label>
  <PendingSubmit>Reagendar mantendo os termos</PendingSubmit>
 </form>}
 {q.can_manage&&q.booking_id&&q.booking_status==='COMPLETED'&&q.required_minor===0&&
 <form action={runStaffOperation}>
  <input type="hidden" name="action" value="onsite_collection"/><input type="hidden" name="id" value={q.booking_id}/>
  <input type="hidden" name="version" value={q.booking_version??''}/><input type="hidden" name="key" value={randomUUID()}/>
  <PendingSubmit>Registrar cobrança do serviço concluído</PendingSubmit>
 </form>}
 {q.can_manage&&q.booking_id&&q.booking_status==='CONFIRMED'&&
 <form action={runStaffOperation} className="form-grid">
  <input type="hidden" name="action" value="cancel"/><input type="hidden" name="id" value={q.booking_id}/>
  <input type="hidden" name="version" value={q.booking_version??''}/><input type="hidden" name="key" value={randomUUID()}/>
  <label>Motivo do cancelamento<input name="reason" minLength={2} maxLength={500} required/></label>
  <PendingSubmit>Cancelar reserva</PendingSubmit>
 </form>}
 {q.payment_terms_registered&&<p>Condições registradas. A aprovação financeira e a liquidação verificada seguem em <Link href="/erp/financeiro">Financeiro</Link>. Confirmação em <Link href="/erp/reservas">Reservas</Link>.</p>}</article>)}<small>Até 100 propostas recentes. Os estados de reserva são lidos do ERP.</small></section>
 </div>;
}
