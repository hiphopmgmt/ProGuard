import {PendingSubmit} from '../pending-submit';
import {FinanceScanPanel} from './scan-panel';
import {ReportSummary} from './report-summary';
import {validateReport} from '../../../lib/mary-finance.mjs';
import {LiveFinanceBento} from '../../../components/ui/live-finance-bento';
import {selectedRange} from '../../../components/ui/live-bento-data.mjs';
import {access} from '../../../lib/access';
import {randomUUID} from 'node:crypto';
import {createFinanceDraft,reviewFinance,submitSettlement,reviewSettlement} from '../operational-actions';
import {Departments,scopedDepartments,Result,money} from '../operational-ui';
import {DateField} from "../../../components/ui/date-field";
import {emptyCompanyReport,financeCompanies,resolveFinanceCompany} from '../../../lib/finance-companies.mjs';
import Link from 'next/link';

type Draft={id:string;direction:string;amount_minor:number;description:string;due_date:string|null;status:string;created_by:string;company_id?:string};
type Obligation={id:string;direction:string;amount_minor:number;description:string;due_date:string|null;settled_minor:string;remaining_minor:string;company_id?:string};
type Settlement={id:string;obligation_id:string;amount_minor:number;settlement_date:string;method:string;evidence_reference:string;status:string;created_by:string;company_id?:string};

export default async function Finance({searchParams}:{searchParams:Promise<{saved?:string;error?:string;period?:string;start?:string;end?:string;empresa?:string}>}){
 const {db,membership,user}=await access();
 if(!membership||!['admin','finance'].includes(membership.role))return <p role="alert">Sem acesso financeiro.</p>;
 const status=await searchParams;
 const company=resolveFinanceCompany(status.empresa);
 const companyRows=await db.from('finance_companies').select('id,slug,name').order('sort_order');
 const companies=companyRows.error||!companyRows.data?.length?financeCompanies:financeCompanies.map(item=>{
  const row=(companyRows.data as {id:string;slug:string;name:string}[]).find(entry=>entry.slug===item.slug);
  return row?{...item,id:row.id,name:row.name}:item;
 });
 const selectedCompany=companies.find(item=>item.slug===company.slug)||company;
 const scoped=Boolean(!companyRows.error&&companyRows.data?.length);
 const pendingCompany=!scoped&&selectedCompany.slug!=='proguard';
 const [drafts,obligations,depts,settlements]=await Promise.all([
  scoped?db.from('finance_drafts').select('id,direction,amount_minor,description,due_date,status,created_by,company_id').eq('company_id',selectedCompany.id).order('created_at',{ascending:false}).limit(100):db.from('finance_drafts').select('id,direction,amount_minor,description,due_date,status,created_by').order('created_at',{ascending:false}).limit(100),
  scoped?db.rpc('finance_obligation_balances',{p_company:selectedCompany.id}):db.rpc('finance_obligation_balances'),
  scopedDepartments(db,membership),
  scoped?db.from('finance_settlement_requests').select('id,obligation_id,amount_minor,settlement_date,method,evidence_reference,status,created_by,company_id').eq('company_id',selectedCompany.id).order('created_at',{ascending:false}).limit(100):db.from('finance_settlement_requests').select('id,obligation_id,amount_minor,settlement_date,method,evidence_reference,status,created_by').order('created_at',{ascending:false}).limit(100)
 ]);
 const selected=selectedRange(status,'last30');
 const {range}=selected;
 const financial=await db.rpc('finance_report',scoped?{p_dept:null,p_from:range.from,p_to:range.to,p_company:selectedCompany.id}:{p_dept:null,p_from:range.from,p_to:range.to});
 let report=null;
 try{if(!financial.error)report=validateReport(financial.data)}catch{}
 if(pendingCompany)report=emptyCompanyReport(report);
 const draftRows=pendingCompany?[]:((drafts.data||[]) as Draft[]).filter(row=>!scoped||row.company_id===selectedCompany.id);
 const balances=pendingCompany?[]:((obligations.data||[]) as Obligation[]).filter(row=>!scoped||!row.company_id||row.company_id===selectedCompany.id);
 const settlementRows=pendingCompany?[]:((settlements.data||[]) as Settlement[]).filter(row=>!scoped||row.company_id===selectedCompany.id);
 const canWrite=scoped||selectedCompany.slug==='proguard';
 const companyHref=(slug:string)=>{const params=new URLSearchParams();if(slug!=='proguard')params.set('empresa',slug);if(status.period)params.set('period',status.period);if(status.period==='custom'&&status.start&&status.end){params.set('start',status.start);params.set('end',status.end);}const query=params.toString();return '/erp/financeiro'+(query?'?'+query:'');};
 return <>
  <h1>Financeiro</h1>
  <a href="/erp/financeiro/cobrancas">Checkout e cobranças</a> · <a href="/erp/financeiro/conciliacao">Conciliação de extratos</a> · <a href="/erp/contabilidade">Demonstrativo gerencial</a>
  <p>Rascunhos e obrigações aprovadas. Não representam caixa ou pagamentos liquidados.</p>
  <nav className="finance-companies" aria-label="Empresa do financeiro">{companies.map(item=><Link key={item.slug} href={companyHref(item.slug)} aria-current={item.slug===selectedCompany.slug?'page':undefined}>{item.name}{item.slug==='proguard'?' · padrão':''}</Link>)}</nav>
  <p className="finance-company-note">Painel de {selectedCompany.name}. Os lançamentos já existentes permanecem em ProGuard até serem registrados em outra empresa.</p>
  {pendingCompany&&<p role="status">Esta empresa ainda não tem lançamentos separados no banco. O painel fica zerado até a atualização financeira ser aplicada.</p>}
  <LiveFinanceBento variant="finance" selected={selected} report={report} finance company={selectedCompany.slug} companyName={selectedCompany.name}/>
  {report&&<ReportSummary report={report} compact alertsOnly/>}
  <Result status={status}/>
  {canWrite&&<FinanceScanPanel departments={depts} companyId={scoped?selectedCompany.id:undefined} companySlug={selectedCompany.slug}/>}
  <section className="panel"><h2 id="novo-rascunho">Novo rascunho</h2>{canWrite?<form className="form-grid" action={createFinanceDraft}><input type="hidden" name="empresa" value={selectedCompany.slug}/>{scoped&&<input type="hidden" name="company_id" value={selectedCompany.id}/>}<p>Empresa: {selectedCompany.name}</p><Departments rows={depts}/><label>Tipo<select name="direction"><option value="payable">A pagar</option><option value="receivable">A receber</option></select></label><label>Descrição<input name="description" required maxLength={500}/></label><label>Valor em reais<input name="amount" required inputMode="decimal" placeholder="0,00"/></label><label>Vencimento<DateField mode="date" name="due_date"/></label><PendingSubmit className="primary" disabled={!depts.length}>Registrar rascunho</PendingSubmit></form>:<p>Os lançamentos de {selectedCompany.name} ficam disponíveis depois da atualização do banco financeiro.</p>}</section>
  <section className="panel"><h2 id="rascunhos">Rascunhos</h2>{drafts.error&&!pendingCompany?<p role="alert">Consulta indisponível.</p>:!draftRows.length?<p>Nenhum rascunho em {selectedCompany.name}.</p>:<div className="table-scroll"><table><thead><tr><th>Descrição</th><th>Valor</th><th>Tipo</th><th>Status</th><th>Revisão</th></tr></thead><tbody>{draftRows.map(d=><tr key={d.id}><td>{d.description}</td><td>{money(d.amount_minor)}</td><td>{d.direction==='payable'?'A pagar':'A receber'}</td><td>{d.status}</td><td>{d.created_by!==user.id&&['draft','review_required'].includes(d.status)&&<form action={reviewFinance}><input type="hidden" name="empresa" value={selectedCompany.slug}/><input type="hidden" name="id" value={d.id}/><select name="decision" aria-label="Decisão"><option value="approved">Aprovar</option><option value="rejected">Rejeitar</option></select><input name="reason" required maxLength={1000} placeholder="Motivo" aria-label="Motivo"/><PendingSubmit>Registrar decisão</PendingSubmit></form>}</td></tr>)}</tbody></table></div>}</section>
  <section className="panel"><h2>Obrigações aprovadas</h2>{obligations.error&&!pendingCompany?<p role="alert">Consulta indisponível.</p>:!balances.length?<p>Nenhuma obrigação aprovada em {selectedCompany.name}.</p>:<div className="table-scroll"><table><thead><tr><th>Descrição</th><th>Tipo</th><th>Valor</th><th>Verificado</th><th>Restante</th><th>Vencimento</th></tr></thead><tbody>{balances.map(o=><tr key={o.id}><td>{o.description}</td><td>{o.direction==='payable'?'A pagar':'A receber'}</td><td>{money(o.amount_minor)}</td><td>{money(o.settled_minor)}</td><td>{money(o.remaining_minor)}</td><td>{o.due_date||'—'}</td></tr>)}</tbody></table></div>}</section>
  <section className="panel"><h2 id="nova-liquidacao">Registrar liquidação para revisão</h2><p>Confirme o recebedor, valor e data na fonte original. Este formulário registra um pedido de verificação, não executa pagamento.</p><form className="form-grid" action={submitSettlement}><input type="hidden" name="key" value={randomUUID()}/><input type="hidden" name="empresa" value={selectedCompany.slug}/><label>Obrigação<select name="obligation_id" required defaultValue=""><option value="" disabled>Selecionar</option>{balances.filter(o=>Number(o.remaining_minor)>0).map(o=><option key={o.id} value={o.id}>{o.description} · restante {money(o.remaining_minor)}</option>)}</select></label><label>Valor em reais<input name="amount" inputMode="decimal" required/></label><label>Data da liquidação<DateField mode="date" name="settlement_date" required/></label><label>Meio<select name="method">{['pix','card','cash','bank_transfer','voucher','wallet','other'].map(k=><option key={k}>{k}</option>)}</select></label><label>Referência do comprovante ou extrato<input name="evidence_reference" required maxLength={500}/></label><PendingSubmit className="primary" disabled={!balances.some(o=>Number(o.remaining_minor)>0)}>Solicitar verificação</PendingSubmit></form></section>
  <section className="panel"><h2 id="liquidacoes">Liquidações e decisões</h2>{settlements.error&&!pendingCompany?<p role="alert">Consulta indisponível.</p>:!settlementRows.length?<p>Nenhuma liquidação registrada em {selectedCompany.name}.</p>:settlementRows.map(s=><article key={s.id}><h3>{money(s.amount_minor)} · {s.method}</h3><p>{s.settlement_date} · {s.status} · referência: {s.evidence_reference}</p>{s.status==='pending'&&s.created_by!==user.id&&<form className="form-grid" action={reviewSettlement}><input type="hidden" name="empresa" value={selectedCompany.slug}/><input type="hidden" name="id" value={s.id}/><select name="decision" aria-label="Decisão"><option value="verified">Verificação independente concluída</option><option value="rejected">Rejeitar</option></select><input name="reason" required maxLength={1000} placeholder="Como verificou a evidência?" aria-label="Motivo"/><PendingSubmit>Registrar decisão</PendingSubmit></form>}</article>)}</section>
 </>;
}