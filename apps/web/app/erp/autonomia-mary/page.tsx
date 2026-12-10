import {access} from '../../../lib/access';
import {PendingSubmit} from '../pending-submit';
import {enrollMaryContact} from './actions';
type Job={id:string;department:string;kind:string;state:string;task_id:string|null;created_at:string;delivery:string};
type Contact={staff_user:string;thread_id:string;template_id:string|null;active:boolean;expires_at:string};
type Staff={user_id:string;role:string;department:string|null};
type Thread={id:string;suffix:string;updated_at:string};
type Template={id:string;label:string;provider_ref:string};
const topics:Record<string,string>={booking_upcoming:'Próximas reservas',payment_pending:'Pagamento pendente',quote_expiring:'Cotação a vencer',quote_expired:'Cotação expirada',maintenance_overdue:'Manutenção atrasada',inbox_waiting:'Atendimento pendente',delivery_uncertain:'Entrega de mensagem incerta',finance_overdue:'Obrigação vencida',settlement_pending:'Liquidação a verificar'};
const deliveries:Record<string,string>={waiting_contact_or_window:'Aguardando contato verificado ou janela permitida',queued:'Na fila',sending:'Enviando',accepted:'Aceita pelo provedor',sent:'Enviada',delivered:'Entregue',read:'Lida',failed:'Falhou',cancelled:'Cancelada',uncertain:'Entrega incerta'};
const dt=(s:string)=>new Date(s).toLocaleString('pt-BR',{timeZone:'America/Fortaleza'});
export default async function Autonomy({searchParams}:{searchParams:Promise<{saved?:string;error?:string}>}){
 const {db,membership}=await access();if(!membership)return <p role="alert">Acesso restrito.</p>;
 const r=await db.rpc('mary_proactive_read');if(r.error||!r.data||!Array.isArray(r.data.jobs))return <p role="alert">Central de autonomia indisponível.</p>;
 const {jobs,contacts,staff,threads,templates}=r.data as {jobs:Job[];contacts:Contact[];staff:Staff[];threads:Thread[];templates:Template[]};const params=await searchParams;
 return <><small>MARY · OPERAÇÃO AUTÔNOMA</small><h1>Central de Autonomia da Mary</h1><p>Eventos reais do ERP geram iniciativas operacionais, tarefas e notificações. Nenhuma ação financeira, destrutiva ou de segurança é autorizada por um alerta.</p><p><a href="/erp/autorizacoes-mary">Central de autorizações sensíveis</a> · <a href="/erp/tarefas">Tarefas</a></p>
 {params.saved&&<p role="status">Configuração registrada.</p>}{params.error&&<p role="alert">Não foi possível confirmar a configuração. Confira a identidade, a autorização e o contato.</p>}
 <section className="panel"><h2>{jobs.filter(j=>j.state==='open').length} iniciativa(s) aberta(s)</h2><p>{jobs.filter(j=>j.task_id).length} iniciativa(s) com tarefa vinculada no escopo disponível.</p>
 <div className="table-scroll"><table><thead><tr><th>Departamento</th><th>Iniciativa</th><th>Status</th><th>Comunicação</th><th>Tarefa</th></tr></thead><tbody>{jobs.map(j=><tr key={j.id}><td>{j.department}</td><td>{topics[j.kind]||j.kind}<br/><small>{dt(j.created_at)}</small></td><td>{j.state==='open'?'Aberta':'Resolvida'}</td><td>{deliveries[j.delivery]||j.delivery}</td><td>{j.task_id?<a href="/erp/tarefas">Ver tarefas</a>:'—'}</td></tr>)}</tbody></table></div>{!jobs.length&&<p>Nenhuma iniciativa no seu escopo.</p>}</section>
 {membership.role==='admin'&&<><section className="panel"><h2>Contatos internos verificados</h2><p>Cadastre apenas colaboradores que autorizaram notificações operacionais pelo WhatsApp. Confirme a identidade por um canal independente antes de vincular. O colaborador deve enviar uma mensagem à Mary para aparecer como conversa disponível. Os contatos são separados dos clientes.</p>
 <form className="form-grid" action={enrollMaryContact}><input type="hidden" name="operation" value="enroll"/><label>Colaborador<select required name="staff" defaultValue=""><option value="" disabled>Selecionar colaborador</option>{staff.map(s=><option value={s.user_id} key={s.user_id}>{s.role} · {s.department||'Global'} · {s.user_id.slice(0,8)}</option>)}</select></label>
 <label>Conversa WhatsApp verificada<select required name="thread" defaultValue=""><option value="" disabled>Selecionar conversa</option>{threads.map(t=><option value={t.id} key={t.id}>Final {t.suffix} · {dt(t.updated_at)} · {t.id.slice(0,8)}</option>)}</select></label>
 <label>Template de aviso operacional aprovado pela Meta<select name="template" defaultValue=""><option value="">Nenhum — somente dentro da janela de atendimento</option>{templates.map(t=><option value={t.id} key={t.id}>{t.label} · {t.provider_ref}</option>)}</select></label>
 <label>Referência da confirmação de identidade e consentimento<input required minLength={3} maxLength={400} name="consent" placeholder="Registro real da autorização"/></label>
 <label><input type="checkbox" name="confirmed" required value="yes"/> Verifiquei a identidade e o consentimento do colaborador, e o template selecionado é apropriado a avisos operacionais sem informações privadas.</label>
 <PendingSubmit className="primary" disabled={!staff.length||!threads.length}>Autorizar contato interno</PendingSubmit></form>
 {!templates.length&&<p>Não existem templates ativos. Fora da janela de atendimento, a comunicação aguarda um template aprovado pela Meta.</p>}</section>
 <section className="panel"><h2>Autorizações de contato existentes</h2>{!contacts.length?<p>Nenhum contato interno autorizado.</p>:contacts.map(c=><article key={c.staff_user}><p>{staff.find(s=>s.user_id===c.staff_user)?.role||'Colaborador'} · {c.staff_user.slice(0,8)} · {c.active?'Ativo':'Revogado'} · Expira {dt(c.expires_at)}</p>{c.active&&<form action={enrollMaryContact}><input type="hidden" name="operation" value="revoke"/><input type="hidden" name="staff" value={c.staff_user}/><label><input type="checkbox" name="confirmed" required value="yes"/> Confirmo a revogação</label><PendingSubmit>Revogar contato</PendingSubmit></form>}</article>)}</section></>}
 </>;
}
