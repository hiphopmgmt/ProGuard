import Link from 'next/link';
import {slugForDepartment} from '../../lib/department-workspace.mjs';
import {access} from '../../lib/access';
import {ReportSummary} from './financeiro/report-summary';
import {validateReport} from '../../lib/mary-finance.mjs';
import {LiveFinanceBento} from '../../components/ui/live-finance-bento';
import {selectedRange,bookingCounts} from '../../components/ui/live-bento-data.mjs';
export default async function Dashboard({searchParams}:{searchParams:Promise<{period?:string;start?:string;end?:string}>}){
 const {db,membership}=await access();if(!membership)return null;
 const crm=['admin','manager','operator'].includes(membership.role),finance=['admin','finance'].includes(membership.role);
 const selected=selectedRange(await searchParams,'today');const {range}=selected;
 const [b,t,f,financial,ownDept]=await Promise.all([
 crm?db.rpc('staff_booking_summary',{p_from:range.from+'T03:00:00.000Z',p_to:range.to+'T03:00:00.000Z'}):Promise.resolve({data:null,error:null}),
 crm?db.from('operational_tasks').select('id',{count:'exact',head:true}).in('status',['open','in_progress']):Promise.resolve({count:null,error:null}),
 finance?db.from('finance_drafts').select('id',{count:'exact',head:true}).eq('status','draft'):Promise.resolve({count:null,error:null}),
 finance?db.rpc('finance_report',{p_dept:null,p_from:range.from,p_to:range.to}):Promise.resolve({data:null,error:null}),
 crm&&membership.department_id?db.from('departments').select('name').eq('id',membership.department_id).maybeSingle():Promise.resolve({data:null,error:null})
 ]);let report=null;try{if(finance&&!financial.error)report=validateReport(financial.data)}catch{}
 const ownSlug=slugForDepartment(ownDept.data?.name);
 return <><small>BUSINESS OPERATING SYSTEM</small><h1>Visão geral</h1><p>Indicadores reais no seu escopo de acesso.</p>{ownSlug&&<Link href={'/erp/'+ownSlug}>Abrir meu departamento</Link>}
 <LiveFinanceBento variant="overview" selected={selected} report={report} finance={finance} crm={crm} bookings={crm&&!b.error?bookingCounts(b.data):null} tasks={t.error?null:t.count} drafts={f.error?null:f.count}/>
 <Link href="/erp/inbox">Inbox e revisões humanas</Link><section className="panel"><h2>Monitoramento operacional</h2><p>Consulte as pendências detectadas pela Mary, com estado e horário da última varredura.</p><Link href="/erp/automacoes">Automações e alertas</Link></section>{finance&&report&&<ReportSummary report={report} compact alertsOnly/>}</>;
}
