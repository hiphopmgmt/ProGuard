import {departments} from './department-workspace.mjs';
import {parseLocal,intBetween} from './mary-sales.mjs';
import {cents,dateOnly,uuid} from './release-operations.mjs';
import {categories} from './mary-management-result.mjs';
import {alertInfo} from './ops-alerts.mjs';
import {releaseChecks,checkStates,validCheck} from './ops-admin.mjs';
import {preferenceInput,fields as preferenceFields} from './mary-customer.mjs';
const CRM=['admin','manager','operator'],FINANCE=['admin','finance'],MANAGE=['admin','manager'],ALL=['admin','manager','finance','operator'];
const RESERVED=new Set(['operações','operações da mary','criar despesa','criar conta a receber','preparar fechamento','criar pré-reserva']);
const KINDS=['lancha','restaurante','jetski','catamaran','pousada','evento','garagem','zeladoria'];
const PRICES=['hour','night','person','session','fixed','quote'];
const UNITS=['unit','pack','box','bottle','liter','kg'];
const PRIORITY=['low','normal','high','critical'];
export class MaryErpError extends Error{constructor(reply,status=400){super(reply);this.reply=reply;this.status=status;}}
const deny=()=>{throw new MaryErpError('Seu perfil não possui acesso a esta operação.',403);};
const allow=(role,roles)=>{if(!roles.includes(role))deny();};
const blank=v=>v==='-'?'':v;
const text=(v,min,max,label)=>{const s=blank(v);if(s.length<min||s.length>max)throw new MaryErpError('Confira '+label+'.');return s;};
const choice=(v,allowed,label)=>{if(!allowed.includes(v))throw new MaryErpError(label+' aceita: '+allowed.join(', ')+'.');return v;};
const id=(v,label='identificador')=>{if(!uuid(v))throw new MaryErpError('Informe o '+label+' exato (UUID) exibido no ERP.');return v;};
const day=v=>{try{return dateOnly(v);}catch{throw new MaryErpError('Use a data AAAA-MM-DD.');}};
const money=v=>{try{return cents(v);}catch{throw new MaryErpError('Informe o valor em reais, com ponto ou vírgula e sem separador de milhar.');}};
const count=(v,min,max,label)=>{try{return intBetween(v,min,max);}catch{throw new MaryErpError('Confira '+label+'.');}};
const version=v=>count(v,1,1000000,'a versão');
const optionalDay=v=>v==='-'?null:day(v);
const when=v=>{const local=parseLocal(v);if(local)return local;if(typeof v==='string'&&/(?:Z|[+-]\d\d:\d\d)$/.test(v)&&Number.isFinite(Date.parse(v)))return new Date(v).toISOString();throw new MaryErpError('Use AAAA-MM-DDTHH:MM, ou um instante ISO com fuso.');};
const optionalWhen=v=>v==='-'?null:when(v);
const need=(fields,n,help)=>{if(fields.length!==n||fields.some(v=>!v))throw new MaryErpError(help);return fields;};
const confirm=v=>{if(v!=='sim')throw new MaryErpError('Repita o comando terminando com sim para confirmar.');};
async function departmentId(db,raw){const r=await db.from('departments').select('id,name');if(r.error||!Array.isArray(r.data))throw new MaryErpError('Falha ao consultar departamentos.',503);const matches=r.data.filter(d=>d.id===raw||String(d.name).toLocaleLowerCase('pt-BR')===raw.toLocaleLowerCase('pt-BR'));if(matches.length!==1)throw new MaryErpError('Informe o nome exato ou ID de um departamento acessível.');return matches[0].id;}
async function read(q){const r=await q;if(r.error)throw new MaryErpError('Consulta indisponível ou fora do seu escopo.',403);return r.data;}
async function call(db,name,args){const r=await db.rpc(name,args);if(r.error?.code==='23505')throw new MaryErpError('Referência já utilizada com dados diferentes. Confira o registro no ERP antes de repetir.',409);if(r.error||r.data==null||r.data===false)throw new MaryErpError('O ERP recusou a operação. Confira permissão, versão, período e o estado na página do módulo.',409);return r.data;}
async function insert(q,label,path){const r=await q;if(r.error?.code==='23505')throw new MaryErpError('Registro duplicado. Confira o módulo antes de repetir.',409);if(r.error||!r.data?.id)throw new MaryErpError('O ERP recusou o registro. Confira os dados e a permissão.',403);return saved(r.data.id,label,path);}
const saved=(data,label,path)=>{const idValue=typeof data==='string'||typeof data==='number'?String(data):data?.id||data?.code;return {status:200,reply:label+(idValue&&idValue!=='true'?' ID '+idValue:'')+'\n\nAbra '+path+'.'};};
const clean=v=>String(v??'').replace(/[\r\n\u0000-\u001f]+/g,' ').trim();
const brief=row=>{
 if(!row||typeof row!=='object')return 'Registro';
 const amount=row.remaining_minor??row.amount_minor;
 const value=Number.isSafeInteger(amount)?(amount/100).toLocaleString('pt-BR',{style:'currency',currency:'BRL'}):'';
 const due=row.due_date||row.due_at||row.starts_at||row.start_at;
 const when=due&&Number.isFinite(Date.parse(due))?(due.length===10?due.split('-').reverse().join('/'):new Date(due).toLocaleString('pt-BR',{timeZone:'America/Fortaleza',dateStyle:'short',timeStyle:'short'})):'';
 return [row.title||row.name||row.code||row.description||row.operation||row.kind||row.label||row.department,
 row.status||row.stage||row.state,when,value,row.version!=null?'Versão '+row.version:'',row.id].map(clean).filter(Boolean).join(' · ');
};
function present(title,data,path){let lines=[];if(Array.isArray(data))lines=data.slice(0,20).map(row=>typeof row==='string'?row:brief(row));else if(data&&typeof data==='object'){const groups=Object.entries(data).filter(([,v])=>Array.isArray(v));if(groups.length)lines=groups.flatMap(([k,v])=>v.slice(0,8).map(row=>k+' · '+brief(row))).slice(0,20);else lines=Object.entries(data).slice(0,16).map(([k,v])=>k+': '+(typeof v==='object'?clean(JSON.stringify(v)).slice(0,80):clean(v)));}return {status:200,reply:title+'\n\n'+(lines.filter(Boolean).join('\n')||'Nenhum registro no seu escopo.')+'\n\nFonte: ERP. Abra '+path+'.'};}
const NAV=[['','Visão geral',ALL,'consultar | visão | início | fim'],['crm','CRM',CRM,'ajuda | clientes'],['vendas','Vendas',CRM,'ajuda | vendas'],['reservas','Reservas',CRM,'ajuda | reservas'],['calendario','Calendário',CRM,'consultar | agenda'],['inbox','Inbox',ALL,'ajuda | inbox'],['conhecimento','Base de conhecimento',CRM,'ajuda | conhecimento'],['catalogo','Catálogo e recursos',MANAGE,'ajuda | catálogo'],['marina','Marina',CRM,'consultar | departamento | marina'],['garagem','Garagem Náutica',CRM,'consultar | departamento | garagem'],['zeladoria','Zeladoria Náutica',CRM,'consultar | departamento | zeladoria'],['embarcacoes','Embarcações',CRM,'ferramentas náuticas'],['aluguel','Aluguel de Embarcações',CRM,'consultar | departamento | aluguel'],['venda-embarcacoes','Venda de Embarcações',CRM,'consultar | departamento | venda-embarcacoes'],['late-28','Restaurante Laté 28',CRM,'consultar | departamento | late-28'],['pousada','Pousada',CRM,'consultar | departamento | pousada'],['eventos','Eventos',CRM,'consultar | departamento | eventos'],['habilitacao','Habilitação Náutica',CRM,'consultar | departamento | habilitacao'],['financeiro','Financeiro',FINANCE,'ajuda | financeiro'],['contabilidade','Contabilidade',FINANCE,'Use resultado gerencial. Classificação: ajuda | contabilidade'],['compras','Compras',['admin','manager','operator','finance'],'ajuda | compras'],['estoque','Estoque',['admin','manager','operator','finance'],'ajuda | estoque'],['fornecedores','Fornecedores',['admin','manager','operator','finance'],'ajuda | fornecedores'],['parceiros','Parceiros',CRM,'ajuda | parceiros'],['rh','Recursos humanos',['admin'],'ajuda | equipe'],['marketing','Marketing',MANAGE,'ajuda | marketing'],['tarefas','Tarefas',CRM,'ajuda | tarefas'],['automacoes','Automações e alertas',ALL,'ajuda | alertas'],['ordens','Ordens de serviço',CRM,'ajuda | ordens'],['patrimonio','Patrimônio',CRM,'ajuda | patrimônio'],['manutencao','Manutenção',CRM,'ajuda | manutenção'],['documentos','Documentos e contratos',MANAGE,'ajuda | documentos'],['midias','Biblioteca de mídias',MANAGE,'consultar | mídias'],['relatorios','Relatórios e BI',MANAGE,'consultar | relatórios | início | fim'],['configuracoes','Configurações',['admin'],'ajuda | configurações'],['integracoes','Integrações',['admin'],'ajuda | integrações'],['autorizacoes-mary','Autorizações da Mary',['admin'],'ajuda | autorizações'],['autonomia-mary','Autonomia da Mary',['admin'],'ajuda | autonomia'],['auditoria','Auditoria',['admin'],'consultar | auditoria']];
const TOPICS={
clientes:`Criar cliente | departamento | nome | e-mail ou - | telefone ou -
Atualizar cliente | ID | departamento | nome | e-mail ou - | telefone ou -
Arquivar cliente | ID | sim
Registrar nota | ID cliente | texto
Registrar atividade | ID cliente | contact ou visit | canal | AAAA-MM-DDTHH:MM | nota | chave UUID
Salvar preferência | ID cliente | campo | valor ou - | dias | evidência
Registrar consentimento | ID cliente | canal | finalidade | granted, denied ou revoked | evidência | versão do aviso | origem | dias
Solicitar privacidade | ID cliente | access, correction, deletion, anonymization ou restriction | evidência
Revisar privacidade | ID solicitação
Vincular identidade | ID conversa | propose, verify, reject, shared ou revoke | ID cliente ou - | evidência
Consultar | clientes
Consultar | perfil | ID cliente`,
tarefas:`Criar tarefa | departamento | título | descrição ou - | vencimento ou -
Atualizar tarefa | ID | in_progress, done ou cancelled
Consultar | tarefas`,
conhecimento:`Criar conhecimento | departamento | título | resposta | fonte | internal ou external_review
Revisar conhecimento | ID | published ou retired
Consultar | conhecimento`,
'catálogo':`Criar serviço | departamento | nome | código | tipo | hour, night, person, session, fixed ou quote | minutos ou -
Criar recurso | departamento | nome | tipo
Vincular recurso | ID serviço | ID recurso
Publicar serviço | ID serviço
Aposentar serviço | ID serviço
Ativar recurso | ID recurso | sim
Definir preço | ID serviço | valor | início | fim ou -
Definir política comercial | ID serviço | yes ou no | depósito bps | pessoas | passo minutos | máximo minutos | horizonte dias | cotação minutos | termos
Consultar | serviços
Consultar | catálogo`,
reservas:`Os comandos já publicados continuam iguais: Criar pré-reserva e Disponibilidade.
Liberar pré-reserva | ID | versão
Avançar reserva | ID | versão | CHECK_IN, START, COMPLETE, NO_SHOW ou CANCEL | motivo
Definir condições | ID | versão | total | sinal | referência
Confirmar reserva paga | ID | versão
Criar espera | ID cliente | ID serviço | início | fim | pessoas | nota ou - | chave UUID
Cancelar espera | ID
Cotar espera | ID | ID recurso | chave UUID | sim
Criar proposta | ID cliente | ID serviço | ID recurso | início | fim | pessoas | chave UUID
Retirar proposta | ID
Converter proposta | ID | evidência
Aprovar termos da proposta | ID
Consultar | agenda
Consultar | espera
Consultar | propostas | ID cliente`,
financeiro:`Os comandos já publicados continuam iguais: Criar despesa, Criar conta a receber e Preparar fechamento.
Revisar rascunho | ID | approved ou rejected | motivo
Registrar liquidação | ID obrigação | valor | data | pix, card, cash, bank_transfer, voucher, wallet ou other | evidência | chave UUID
Revisar liquidação | ID | verified ou rejected | motivo
Revisar fechamento | ID | approved ou rejected | nota
Registrar extrato | departamento | conta | referência | data | payable ou receivable | valor
Propor conciliação | ID linha | ID movimento
Revisar conciliação | ID | approve ou reject | nota | sim
Consultar | cobranças
Consultar | conciliação
Cobrança com cartão permanece na página Financeiro > Cobranças. O chat não inicia pagamento.`,
contabilidade:`Classificar obrigação | ID obrigação | data | revenue, deduction, direct_cost, operating_expense, financial_income, financial_expense, income_tax ou non_result | evidência | sim
Revisar classificação | ID | approve ou reject | nota | sim
O demonstrativo continua no comando resultado gerencial.`,
compras:`Solicitar compra | ID fornecedor | ID item | quantidade | preço unitário | chave UUID
Revisar compra | ID | approved, rejected ou cancelled | motivo
Receber compra | ID | quantidade | referência | chave UUID
Consultar | compras`,
estoque:`Criar item | departamento | nome | SKU | unit, pack, box, bottle, liter ou kg | mínimo
Ajustar mínimo | ID | mínimo
Movimentar estoque | ID item | opening, issue, adjustment_in ou adjustment_out | quantidade | referência | chave UUID
Consultar | estoque`,
fornecedores:`Criar fornecedor | departamento | nome | documento ou - | contato ou -
Ativar fornecedor | ID | true ou false
Consultar | fornecedores`,
vendas:`Criar oportunidade | ID cliente | ID parceiro ou - | título | estimativa ou - | acompanhamento ou - | chave UUID
Avançar oportunidade | ID | versão | qualified, proposal, negotiation, won ou lost | nota | acompanhamento ou -
Consultar | vendas`,
parceiros:`Criar parceiro | departamento | nome | licensing, tourism, referral, service ou other | contato ou - | acordo ou -
Ativar parceiro | ID | true ou false
Consultar | parceiros`,
ordens:`Criar ordem | departamento | ID cliente ou - | ID bem ou - | título | descrição | low, normal, high ou critical | vencimento ou - | chave UUID
Avançar ordem | ID | versão | started, completed ou cancelled | nota
Consultar | ordens`,
'patrimônio':`Registrar bem | departamento | código | nome | vessel, equipment, vehicle, facility, furniture, it ou other | ID recurso ou -
Consultar | patrimônio`,
'manutenção':`Agendar manutenção | ID bem | título | preventive, corrective ou inspection | low, normal, high ou critical | início | fim | chave UUID
Avançar manutenção | ID | start, complete ou cancel | nota
Consultar | manutenção`,
documentos:`Registrar documento | departamento | título | contract, license, insurance, policy, certificate ou other | referência | emissão ou - | validade ou - | chave UUID
Revisar documento | ID | approved ou archived | nota
O anexo de arquivo permanece na página do documento.
Consultar | documentos`,
marketing:`Criar campanha | departamento | título | instagram, whatsapp, google, website, email ou other | objetivo | início | fim | orçamento | chave UUID
Revisar campanha | ID | approve, cancel ou complete | nota | sim
Registrar métrica | ID plano | data | gasto | impressões | cliques | conversões | evidência | sim
Consultar | marketing
O chat não publica campanha nem envia mensagem.`,
equipe:`Atribuir acesso | ID usuário | operator, manager ou finance | departamento | active ou inactive | estado esperado | evidência | sim
Consultar | equipe
Não concede administrador e não cria conta de autenticação.`,
alertas:`Tratar alerta | ID departamento | tipo | revisão | acknowledge, escalate ou task
Tipos: ${Object.keys(alertInfo).join(', ')}
Consultas em linguagem natural de alertas operacionais continuam iguais.`,
inbox:`Escalar mensagem | ID
Assumir conversa | ID conversa | takeover ou resume
Decidir revisão | ID | approved ou rejected
Consultar | inbox
Consultar | escalonamentos
Tratar escalonamento | ID | take, resolve ou release | nota ou - | sim
Consultar | triagem
O chat não envia mensagem para WhatsApp ou Instagram.`,
'configurações':`Registrar homologação | ${Object.keys(releaseChecks).join(', ')} | pending, passed ou failed | evidência
Consultar | configurações`,
'integrações':`Pausar canal | whatsapp ou instagram | departamento | sim
Consultar | integrações
Registrar conta Meta | whatsapp ou instagram | ID da conta no provedor | ID do destinatário | departamento | evidência | sim
Ajustar conta Meta | ID da conta | disabled, ingress ou outbound | evidência | sim
Registrar ativo Meta | ID da conta | template, image, audio, document ou video | referência | idioma ou - | rótulo | evidência | dias | sim
Ajustar ativo Meta | ID do ativo | enable ou disable | sim
FAQ automática | ID da conta | ID do conhecimento | enable ou disable | evidência | dias | sim
O token do provedor não entra no chat. Pausar só desliga a saída.`,
'autorizações':`Decidir autorização | ID | impressão digital de 64 hex | approve ou reject | nota | sim
Consultar | autorizações
A execução continua sujeita à regra já gravada no ERP.`,
autonomia:`Inscrever autonomia | ID usuário | ID conversa | ID template ou - | evidência | yes ou no | sim
Revogar autonomia | ID usuário | sim
Consultar | autonomia`,
'náutica':`Criar piloto | departamento | nome | owner, employee, contractor, guest ou other | chave UUID
Salvar habilitação | ID piloto | CHA, CIR, CERTIFICATE ou OTHER | categoria | número ou - | emissor ou - | emissão ou - | validade ou - | dated, unknown ou no_expiry_recorded | evidência | versão
Atribuir piloto | ID embarcação | ID piloto | versão
Consultar | triagem
Consultar | obrigações
Revisar checkout | ID | approve ou cancel | sim
Liquidar checkout | ID | sim
A liquidação só confirma o que o ERP já verificou no provedor. Sem chave configurada, o ERP recusa.`
};
function modulesFor(role){return NAV.filter(([, ,roles])=>roles.includes(role)).map(([slug,label,,hint])=>(slug?'/erp/'+slug:'/erp')+' · '+label+' · '+hint).join('\n');}
const fold=s=>String(s||'').normalize('NFD').replace(/\p{M}/gu,'').toLowerCase();
const folded=obj=>Object.fromEntries(Object.entries(obj).map(([k,v])=>[fold(k),v]));
function helpFor(role,topic){if(!topic)return 'Módulos disponíveis para o seu perfil. Peça ajuda | nome.\n\n'+Object.keys(TOPICS).join(', ');const body=TOPICS_F[fold(topic)];if(!body)throw new MaryErpError('Não há ajuda para esse módulo. Envie módulos para ver a lista.');return body+'\n\nCampos marcados com ou - aceitam hífen quando vazios. Chave UUID evita duplicar a mesma solicitação.';}
const CONSULT={
async clientes(ctx){allow(ctx.role,CRM);return present('Clientes',await read(ctx.db.from('customers').select('id,name,phone').is('archived_at',null).order('name').limit(30)),'/erp/crm');},
async perfil(ctx){allow(ctx.role,CRM);const [customer]=need(ctx.fields.slice(1),1,'Consultar | perfil | ID cliente');return present('Perfil e atividades',await call(ctx.db,'crm_directory',{p_customer:id(customer,'ID do cliente')}),'/erp/crm/'+customer);},
async tarefas(ctx){allow(ctx.role,CRM);return present('Tarefas',await read(ctx.db.from('operational_tasks').select('id,title,status,due_at').order('created_at',{ascending:false}).limit(30)),'/erp/tarefas');},
async conhecimento(ctx){allow(ctx.role,CRM);return present('Conhecimento',await read(ctx.db.from('mary_knowledge').select('id,title,status,audience').order('created_at',{ascending:false}).limit(30)),'/erp/conhecimento');},
async serviços(ctx){allow(ctx.role,CRM);return present('Serviços',await call(ctx.db,'list_staff_services'),'/erp/catalogo');},
async 'catálogo'(ctx){allow(ctx.role,MANAGE);return present('Catálogo',await call(ctx.db,'catalog_management_snapshot'),'/erp/catalogo');},
async agenda(ctx){allow(ctx.role,CRM);const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());const get=k=>parts.find(x=>x.type===k).value;const today=get('year')+'-'+get('month')+'-'+get('day');const from=new Date(today+'T00:00:00-03:00').toISOString();const to=new Date(Date.parse(from)+86400000).toISOString();return present('Agenda de hoje',await call(ctx.db,'list_staff_bookings',{p_from:from,p_to:to}),'/erp/calendario');},
async espera(ctx){allow(ctx.role,CRM);return present('Lista de espera',await call(ctx.db,'staff_booking_waitlist'),'/erp/reservas/espera');},
async propostas(ctx){allow(ctx.role,CRM);const [customer]=need(ctx.fields.slice(1),1,'Consultar | propostas | ID cliente');return present('Propostas',await call(ctx.db,'mary_sales_quotes_read',{p_customer:id(customer,'ID do cliente'),p_thread:null}),'/erp/reservas/comercial');},
async inbox(ctx){allow(ctx.role,ALL);const rows=await call(ctx.db,'staff_channel_inbox');const safe=Array.isArray(rows)?rows.map(r=>({id:r.id,title:r.channel,status:r.status})):[];return present('Inbox',safe,'/erp/inbox');},
async escalonamentos(ctx){allow(ctx.role,MANAGE);return present('Escalonamentos',await call(ctx.db,'staff_handoff_cases'),'/erp/inbox/escalonamentos');},
async compras(ctx){allow(ctx.role,['admin','manager','operator','finance']);return present('Compras',await read(ctx.db.from('purchase_orders').select('id,quantity,status,received_quantity').order('created_at',{ascending:false}).limit(30)),'/erp/compras');},
async estoque(ctx){allow(ctx.role,['admin','manager','operator','finance']);return present('Estoque',await read(ctx.db.from('inventory_items').select('id,sku,name,stock,minimum_stock,active').order('name').limit(30)),'/erp/estoque');},
async fornecedores(ctx){allow(ctx.role,['admin','manager','operator','finance']);return present('Fornecedores',await read(ctx.db.from('suppliers').select('id,name,active').order('name').limit(30)),'/erp/fornecedores');},
async vendas(ctx){allow(ctx.role,CRM);return present('Oportunidades',await read(ctx.db.from('sales_opportunities').select('id,title,stage,version').order('created_at',{ascending:false}).limit(30)),'/erp/vendas');},
async parceiros(ctx){allow(ctx.role,CRM);return present('Parceiros',await read(ctx.db.from('business_partners').select('id,name,category,active').order('name').limit(30)),'/erp/parceiros');},
async ordens(ctx){allow(ctx.role,CRM);return present('Ordens de serviço',await read(ctx.db.from('service_work_orders').select('id,title,status,priority,version').order('created_at',{ascending:false}).limit(30)),'/erp/ordens');},
async 'patrimônio'(ctx){allow(ctx.role,CRM);return present('Patrimônio',await read(ctx.db.from('company_assets').select('id,code,name,status').order('name').limit(30)),'/erp/patrimonio');},
async 'manutenção'(ctx){allow(ctx.role,CRM);return present('Manutenção',await read(ctx.db.from('maintenance_orders').select('id,title,status,kind').order('planned_start').limit(30)),'/erp/manutencao');},
async documentos(ctx){allow(ctx.role,MANAGE);return present('Documentos',await read(ctx.db.from('business_documents').select('id,title,status,category').order('created_at',{ascending:false}).limit(30)),'/erp/documentos');},
async marketing(ctx){allow(ctx.role,MANAGE);return present('Campanhas',await call(ctx.db,'staff_marketing_plans'),'/erp/marketing');},
async mídias(ctx){allow(ctx.role,MANAGE);return present('Mídias cadastradas',await call(ctx.db,'staff_media_inventory'),'/erp/midias');},
async equipe(ctx){allow(ctx.role,['admin']);const rows=await call(ctx.db,'admin_staff_memberships');const safe=Array.isArray(rows)?rows.map(r=>({id:r.user_id,title:r.role,status:r.active?'active':'inactive'})):[];return present('Equipe',safe,'/erp/rh');},
async auditoria(ctx){allow(ctx.role,['admin']);return present('Auditoria',await call(ctx.db,'admin_ops_audit'),'/erp/auditoria');},
async 'autorizações'(ctx){allow(ctx.role,['admin']);return present('Autorizações',await call(ctx.db,'mary_action_inbox'),'/erp/autorizacoes-mary');},
async autonomia(ctx){allow(ctx.role,['admin']);return present('Autonomia',await call(ctx.db,'mary_proactive_read'),'/erp/autonomia-mary');},
async triagem(ctx){allow(ctx.role,CRM);return present('Triagem',await call(ctx.db,'staff_mary_triage'),'/erp/inbox');},
async 'obrigações'(ctx){allow(ctx.role,FINANCE);return present('Obrigações',await call(ctx.db,'finance_obligation_balances'),'/erp/financeiro');},
async 'configurações'(ctx){allow(ctx.role,['admin']);return present('Homologação e filas',await call(ctx.db,'admin_ops_status'),'/erp/configuracoes');},
async 'integrações'(ctx){allow(ctx.role,['admin']);return present('Integrações',await call(ctx.db,'admin_ops_status'),'/erp/integracoes');},
async cobranças(ctx){allow(ctx.role,FINANCE);return present('Cobranças',await call(ctx.db,'staff_payment_checkouts'),'/erp/financeiro/cobrancas');},
async 'conciliação'(ctx){allow(ctx.role,FINANCE);return present('Conciliação',await call(ctx.db,'staff_bank_reconciliation'),'/erp/financeiro/conciliacao');},
async departamento(ctx){allow(ctx.role,CRM);const [slug]=need(ctx.fields.slice(1),1,'Consultar | departamento | '+Object.keys(departments).join(', '));const name=departments[slug];if(!name)throw new MaryErpError('Departamento: '+Object.keys(departments).join(', ')+'.');return present(name,await call(ctx.db,'department_workspace',{p_department:name}),'/erp/'+slug);},
async visão(ctx){allow(ctx.role,ALL);const [from,end]=need(ctx.fields.slice(1),2,'Consultar | visão | início AAAA-MM-DD | fim AAAA-MM-DD');if(day(end)<day(from))throw new MaryErpError('O fim precisa ser igual ou posterior ao início.');const until=new Date(Date.parse(day(end))+86400000).toISOString().slice(0,10);return present('Visão operacional',await call(ctx.db,'corporate_operational_summary',{p_from:day(from),p_to:until}),'/erp/relatorios');},
async 'relatórios'(ctx){return CONSULT.visão(ctx);}
};
const WRITE={
async 'criar cliente'(ctx){allow(ctx.role,CRM);const [dept,name,email,phone]=need(ctx.fields,4,TOPICS.clientes.split('\n')[0]);const mail=blank(email);if(mail&&(mail.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(mail)))throw new MaryErpError('Confira o e-mail.');return insert(ctx.db.from('customers').insert({department_id:await departmentId(ctx.db,dept),name:text(name,2,150,'o nome'),email:mail||null,phone:text(phone,0,30,'o telefone')||null}).select('id').single(),'Cliente registrado.','/erp/crm');},
async 'atualizar cliente'(ctx){allow(ctx.role,CRM);const [customer,dept,name,email,phone]=need(ctx.fields,5,TOPICS.clientes.split('\n')[1]);const mail=blank(email);if(mail&&(mail.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(mail)))throw new MaryErpError('Confira o e-mail.');return insert(ctx.db.from('customers').update({name:text(name,2,150,'o nome'),email:mail||null,phone:text(phone,0,30,'o telefone')||null}).eq('id',id(customer,'ID do cliente')).eq('department_id',await departmentId(ctx.db,dept)).is('archived_at',null).select('id').single(),'Cliente atualizado.','/erp/crm/'+customer);},
async 'arquivar cliente'(ctx){allow(ctx.role,CRM);const [customer,yes]=need(ctx.fields,2,'Arquivar cliente | ID | sim');confirm(yes);return insert(ctx.db.from('customers').update({archived_at:new Date().toISOString()}).eq('id',id(customer,'ID do cliente')).is('archived_at',null).select('id').single(),'Cliente arquivado.','/erp/crm');},
async 'registrar nota'(ctx){allow(ctx.role,CRM);const [customer,body]=need(ctx.fields,2,'Registrar nota | ID cliente | texto');return insert(ctx.db.from('crm_notes').insert({customer_id:id(customer,'ID do cliente'),body:text(body,1,4000,'a nota')}).select('id').single(),'Nota registrada.','/erp/crm/'+customer);},
async 'registrar atividade'(ctx){allow(ctx.role,CRM);const [customer,kind,channel,at,note,key]=need(ctx.fields,6,TOPICS.clientes.split('\n')[4]);const k=choice(kind,['contact','visit'],'Tipo');const ch=k==='visit'?'in_person':choice(channel,['whatsapp','instagram','email','phone','in_person','other'],'Canal');const stamp=when(at);if(Date.parse(stamp)>Date.now())throw new MaryErpError('A atividade não pode estar no futuro.');return saved(await call(ctx.db,'log_crm_activity',{p_customer:id(customer,'ID do cliente'),p_kind:k,p_channel:ch,p_at:stamp,p_note:text(note,2,500,'a nota'),p_key:id(key,'chave')}),'Atividade registrada.','/erp/crm/'+customer);},
async 'salvar preferência'(ctx){allow(ctx.role,CRM);const [customer,field,value,days,evidence]=need(ctx.fields,5,'Salvar preferência | ID cliente | campo | valor ou - | dias | evidência');if(!Object.hasOwn(preferenceFields,field))throw new MaryErpError('Campo: '+Object.keys(preferenceFields).join(', ')+'.');const span=count(days,1,365,'os dias');let stored=null;if(value!=='-'){try{stored=preferenceInput(field,value,span);}catch{throw new MaryErpError('Confira o valor da preferência.');}}return saved(await call(ctx.db,'mary_memory_write',{p_customer:id(customer,'ID do cliente'),p_field:field,p_value:stored,p_evidence:text(evidence,3,160,'a evidência'),p_days:span}),'Preferência registrada.','/erp/crm/'+customer);},
async 'registrar consentimento'(ctx){allow(ctx.role,CRM);const [customer,channel,purpose,status,evidence,versionName,source,days]=need(ctx.fields,8,TOPICS.clientes.split('\n')[6]);return saved(await call(ctx.db,'mary_consent_write',{p_customer:id(customer,'ID do cliente'),p_channel:choice(channel,['whatsapp','instagram','erp'],'Canal'),p_purpose:choice(purpose,['personalization','service_updates','marketing','accessibility'],'Finalidade'),p_status:choice(status,['granted','denied','revoked'],'Status'),p_evidence:text(evidence,3,160,'a evidência'),p_version:text(versionName,1,80,'a versão'),p_source:choice(source,['customer_request','signed_record','verified_channel','staff_record'],'Origem'),p_days:count(days,1,365,'os dias')}),'Consentimento registrado.','/erp/crm/'+customer);},
async 'solicitar privacidade'(ctx){allow(ctx.role,CRM);const [customer,kind,evidence]=need(ctx.fields,3,TOPICS.clientes.split('\n')[7]);return saved(await call(ctx.db,'mary_privacy_request',{p_customer:id(customer,'ID do cliente'),p_kind:choice(kind,['access','correction','deletion','anonymization','restriction'],'Tipo'),p_evidence:text(evidence,3,160,'a evidência')}),'Solicitação de privacidade registrada.','/erp/crm/'+customer);},
async 'revisar privacidade'(ctx){allow(ctx.role,CRM);const [request]=need(ctx.fields,1,'Revisar privacidade | ID solicitação');return saved(await call(ctx.db,'mary_review_privacy',{p_id:id(request,'ID da solicitação')}),'Revisão de privacidade registrada.','/erp/crm');},
async 'vincular identidade'(ctx){allow(ctx.role,CRM);const [thread,action,customer,evidence]=need(ctx.fields,4,TOPICS.clientes.split('\n')[9]);const act=choice(action,['propose','verify','reject','shared','revoke'],'Ação');return saved(await call(ctx.db,'mary_link_customer',{p_thread:id(thread,'ID da conversa'),p_customer:['propose','verify','reject'].includes(act)?id(customer,'ID do cliente'):null,p_action:act,p_evidence:text(evidence,3,160,'a evidência')}),'Identidade atualizada.','/erp/inbox/identity/'+thread);},
async 'criar tarefa'(ctx){allow(ctx.role,CRM);const [dept,title,description,due]=need(ctx.fields,4,TOPICS.tarefas.split('\n')[0]);return insert(ctx.db.from('operational_tasks').insert({department_id:await departmentId(ctx.db,dept),title:text(title,1,200,'o título'),description:blank(description).slice(0,4000)||null,due_at:optionalWhen(due)}).select('id').single(),'Tarefa registrada.','/erp/tarefas');},
async 'atualizar tarefa'(ctx){allow(ctx.role,CRM);const [task,status]=need(ctx.fields,2,TOPICS.tarefas.split('\n')[1]);return insert(ctx.db.from('operational_tasks').update({status:choice(status,['in_progress','done','cancelled'],'Status')}).eq('id',id(task,'ID da tarefa')).select('id').single(),'Tarefa atualizada.','/erp/tarefas');},
async 'criar conhecimento'(ctx){allow(ctx.role,CRM);const [dept,title,answer,source,audience]=need(ctx.fields,5,TOPICS.conhecimento.split('\n')[0]);return insert(ctx.db.from('mary_knowledge').insert({department_id:await departmentId(ctx.db,dept),title:text(title,1,160,'o título'),answer:text(answer,1,4000,'a resposta'),source_reference:text(source,1,500,'a fonte'),audience:choice(audience,['internal','external_review'],'Público')}).select('id').single(),'Rascunho de conhecimento registrado.','/erp/conhecimento');},
async 'revisar conhecimento'(ctx){allow(ctx.role,MANAGE);const [item,decision]=need(ctx.fields,2,TOPICS.conhecimento.split('\n')[1]);return saved(await call(ctx.db,'review_mary_knowledge',{p_id:id(item,'ID'),p_decision:choice(decision,['published','retired'],'Decisão')}),'Revisão do conhecimento registrada.','/erp/conhecimento');},
async 'criar serviço'(ctx){allow(ctx.role,MANAGE);const [dept,name,code,kind,unit,minutes]=need(ctx.fields,6,TOPICS['catálogo'].split('\n')[0]);const minimum=minutes==='-'?null:count(minutes,1,999999,'os minutos');const normalized=text(code,2,40,'o código').toUpperCase();if(!/^[A-Z0-9_-]{2,40}$/.test(normalized))throw new MaryErpError('O código aceita letras, números, hífen e sublinhado.');return saved(await call(ctx.db,'manage_catalog',{p_operation:'service',p_data:{department_id:await departmentId(ctx.db,dept),name:text(name,1,160,'o nome'),code:normalized,kind:choice(kind,KINDS,'Tipo'),pricing_unit:choice(unit,PRICES,'Unidade'),minimum_minutes:minimum}}),'Serviço registrado como rascunho.','/erp/catalogo');},
async 'criar recurso'(ctx){allow(ctx.role,MANAGE);const [dept,name,kind]=need(ctx.fields,3,TOPICS['catálogo'].split('\n')[1]);return saved(await call(ctx.db,'manage_catalog',{p_operation:'resource',p_data:{department_id:await departmentId(ctx.db,dept),name:text(name,1,160,'o nome'),kind:choice(kind,KINDS,'Tipo')}}),'Recurso registrado.','/erp/catalogo');},
async 'vincular recurso'(ctx){allow(ctx.role,MANAGE);const [service,resource]=need(ctx.fields,2,TOPICS['catálogo'].split('\n')[2]);return saved(await call(ctx.db,'manage_catalog',{p_operation:'link',p_data:{service_id:id(service,'ID do serviço'),resource_id:id(resource,'ID do recurso')}}),'Recurso vinculado.','/erp/catalogo');},
async 'publicar serviço'(ctx){allow(ctx.role,MANAGE);const [service]=need(ctx.fields,1,TOPICS['catálogo'].split('\n')[3]);return saved(await call(ctx.db,'manage_catalog',{p_operation:'publish',p_data:{service_id:id(service,'ID do serviço')}}),'Serviço publicado.','/erp/catalogo');},
async 'aposentar serviço'(ctx){allow(ctx.role,MANAGE);const [service]=need(ctx.fields,1,TOPICS['catálogo'].split('\n')[4]);return saved(await call(ctx.db,'manage_catalog',{p_operation:'retire',p_data:{service_id:id(service,'ID do serviço')}}),'Serviço aposentado.','/erp/catalogo');},
async 'definir preço'(ctx){allow(ctx.role,MANAGE);const [service,amount,start,end]=need(ctx.fields,4,TOPICS['catálogo'].split('\n')[5]);return saved(await call(ctx.db,'manage_catalog',{p_operation:'price',p_data:{service_id:id(service,'ID do serviço'),amount_minor:Number(money(amount)),valid_from:when(start),valid_until:end==='-'?null:when(end)}}),'Preço registrado.','/erp/catalogo');},
async 'liberar pré-reserva'(ctx){allow(ctx.role,CRM);const [booking,ver]=need(ctx.fields,2,TOPICS.reservas.split('\n')[1]);return saved(await call(ctx.db,'release_booking_hold',{p_id:id(booking,'ID'),p_version:version(ver)}),'Pré-reserva liberada.','/erp/reservas');},
async 'avançar reserva'(ctx){allow(ctx.role,CRM);const [booking,ver,event,reason]=need(ctx.fields,4,TOPICS.reservas.split('\n')[2]);return saved(await call(ctx.db,'advance_booking',{p_id:id(booking,'ID'),p_version:version(ver),p_event:choice(event,['CHECK_IN','START','COMPLETE','NO_SHOW','CANCEL'],'Evento'),p_reason:text(reason,1,500,'o motivo')}),'Reserva atualizada.','/erp/reservas');},
async 'definir condições'(ctx){allow(ctx.role,MANAGE);const [booking,ver,total,required,reference]=need(ctx.fields,5,TOPICS.reservas.split('\n')[3]);return saved(await call(ctx.db,'set_booking_terms',{p_id:id(booking,'ID'),p_version:version(ver),p_total:Number(money(total)),p_required:Number(money(required)),p_reference:text(reference,1,500,'a referência')}),'Condições registradas.','/erp/reservas');},
async 'confirmar reserva paga'(ctx){allow(ctx.role,MANAGE);const [booking,ver]=need(ctx.fields,2,TOPICS.reservas.split('\n')[4]);return saved(await call(ctx.db,'confirm_paid_booking',{p_id:id(booking,'ID'),p_version:version(ver)}),'Confirmação registrada.','/erp/reservas');},
async 'criar espera'(ctx){allow(ctx.role,CRM);const [customer,service,start,end,party,note,key]=need(ctx.fields,7,TOPICS.reservas.split('\n')[5]);const a=when(start),b=when(end);if(Date.parse(b)<=Date.parse(a))throw new MaryErpError('O fim precisa ser posterior ao início.');const noteText=blank(note);if(noteText.length>400)throw new MaryErpError('Confira a nota.');return saved(await call(ctx.db,'create_booking_waitlist',{p_customer:id(customer,'ID do cliente'),p_service:id(service,'ID do serviço'),p_start:a,p_end:b,p_party:count(party,1,500,'as pessoas'),p_note:noteText,p_key:id(key,'chave')}),'Espera registrada.','/erp/reservas/espera');},
async 'cancelar espera'(ctx){allow(ctx.role,CRM);const [item]=need(ctx.fields,1,TOPICS.reservas.split('\n')[6]);return saved(await call(ctx.db,'cancel_booking_waitlist',{p_id:id(item,'ID')}),'Espera cancelada.','/erp/reservas/espera');},
async 'cotar espera'(ctx){allow(ctx.role,CRM);const [item,resource,key,yes]=need(ctx.fields,4,TOPICS.reservas.split('\n')[7]);confirm(yes);return saved(await call(ctx.db,'quote_booking_waitlist',{p_id:id(item,'ID'),p_resource:id(resource,'ID do recurso'),p_key:id(key,'chave')}),'Proposta da espera registrada.','/erp/reservas/comercial');},
async 'criar proposta'(ctx){allow(ctx.role,CRM);const [customer,service,resource,start,end,party,key]=need(ctx.fields,7,TOPICS.reservas.split('\n')[8]);return saved(await call(ctx.db,'create_mary_quote',{p_customer:id(customer,'ID do cliente'),p_service:id(service,'ID do serviço'),p_resource:id(resource,'ID do recurso'),p_start:when(start),p_end:when(end),p_party:count(party,1,500,'as pessoas'),p_thread:null,p_key:id(key,'chave')}),'Proposta registrada.','/erp/reservas/comercial');},
async 'retirar proposta'(ctx){allow(ctx.role,CRM);const [item]=need(ctx.fields,1,TOPICS.reservas.split('\n')[9]);return saved(await call(ctx.db,'withdraw_mary_quote',{p_id:id(item,'ID')}),'Proposta retirada.','/erp/reservas/comercial');},
async 'converter proposta'(ctx){allow(ctx.role,CRM);const [item,evidence]=need(ctx.fields,2,TOPICS.reservas.split('\n')[10]);return saved(await call(ctx.db,'convert_mary_quote',{p_id:id(item,'ID'),p_evidence:text(evidence,3,160,'a evidência')}),'Proposta convertida.','/erp/reservas');},
async 'aprovar termos da proposta'(ctx){allow(ctx.role,MANAGE);const [item]=need(ctx.fields,1,TOPICS.reservas.split('\n')[11]);return saved(await call(ctx.db,'approve_mary_quote_terms',{p_id:id(item,'ID')}),'Termos aprovados.','/erp/reservas/comercial');},
async 'revisar rascunho'(ctx){allow(ctx.role,FINANCE);const [item,decision,reason]=need(ctx.fields,3,TOPICS.financeiro.split('\n')[1]);return saved(await call(ctx.db,'review_finance_draft',{p_id:id(item,'ID'),p_decision:choice(decision,['approved','rejected'],'Decisão'),p_reason:text(reason,1,1000,'o motivo')}),'Rascunho revisado.','/erp/financeiro');},
async 'registrar liquidação'(ctx){allow(ctx.role,FINANCE);const [obligation,amount,date,method,evidence,key]=need(ctx.fields,6,TOPICS.financeiro.split('\n')[2]);return saved(await call(ctx.db,'submit_settlement',{p_obligation:id(obligation,'ID da obrigação'),p_amount:Number(money(amount)),p_date:day(date),p_method:choice(method,['pix','card','cash','bank_transfer','voucher','wallet','other'],'Método'),p_evidence:text(evidence,1,500,'a evidência'),p_key:id(key,'chave')}),'Liquidação enviada para revisão.','/erp/financeiro');},
async 'revisar liquidação'(ctx){allow(ctx.role,FINANCE);const [item,decision,reason]=need(ctx.fields,3,TOPICS.financeiro.split('\n')[3]);return saved(await call(ctx.db,'review_settlement',{p_id:id(item,'ID'),p_decision:choice(decision,['verified','rejected'],'Decisão'),p_reason:text(reason,1,1000,'o motivo')}),'Liquidação revisada.','/erp/financeiro');},
async 'revisar fechamento'(ctx){allow(ctx.role,FINANCE);const [item,decision,note]=need(ctx.fields,3,TOPICS.financeiro.split('\n')[4]);return saved(await call(ctx.db,'review_finance_close',{p_id:id(item,'ID'),p_decision:choice(decision,['approved','rejected'],'Decisão'),p_note:text(note,3,500,'a nota')}),'Fechamento revisado.','/erp/financeiro/relatorios');},
async 'registrar extrato'(ctx){allow(ctx.role,FINANCE);const [dept,account,reference,date,direction,amount]=need(ctx.fields,6,TOPICS.financeiro.split('\n')[5]);return saved(await call(ctx.db,'record_bank_line',{p_dept:await departmentId(ctx.db,dept),p_account:text(account,3,80,'a conta'),p_ref:text(reference,3,160,'a referência'),p_date:day(date),p_direction:choice(direction,['payable','receivable'],'Direção'),p_amount:money(amount)}),'Linha de extrato registrada.','/erp/financeiro/conciliacao');},
async 'propor conciliação'(ctx){allow(ctx.role,FINANCE);const [line,movement]=need(ctx.fields,2,TOPICS.financeiro.split('\n')[6]);return saved(await call(ctx.db,'propose_bank_match',{p_line:id(line,'ID da linha'),p_movement:id(movement,'ID do movimento')}),'Conciliação proposta.','/erp/financeiro/conciliacao');},
async 'revisar conciliação'(ctx){allow(ctx.role,FINANCE);const [item,decision,note,yes]=need(ctx.fields,4,TOPICS.financeiro.split('\n')[7]);confirm(yes);return saved(await call(ctx.db,'review_bank_match',{p_id:id(item,'ID'),p_approve:choice(decision,['approve','reject'],'Decisão')==='approve',p_note:text(note,3,400,'a nota')}),'Conciliação revisada.','/erp/financeiro/conciliacao');},
async 'classificar obrigação'(ctx){allow(ctx.role,FINANCE);const [obligation,date,category,evidence,yes]=need(ctx.fields,5,TOPICS.contabilidade.split('\n')[0]);confirm(yes);if(!Object.hasOwn(categories,category))throw new MaryErpError('Categoria inválida. Veja ajuda | contabilidade.');return saved(await call(ctx.db,'request_finance_classification',{p_obligation:id(obligation,'ID da obrigação'),p_date:day(date),p_category:category,p_evidence:text(evidence,3,500,'a evidência')}),'Classificação enviada.','/erp/contabilidade');},
async 'revisar classificação'(ctx){allow(ctx.role,FINANCE);const [item,decision,note,yes]=need(ctx.fields,4,TOPICS.contabilidade.split('\n')[1]);confirm(yes);return saved(await call(ctx.db,'review_finance_classification',{p_id:id(item,'ID'),p_approve:choice(decision,['approve','reject'],'Decisão')==='approve',p_note:text(note,3,500,'a nota')}),'Classificação revisada.','/erp/contabilidade');},
async 'solicitar compra'(ctx){allow(ctx.role,CRM);const [supplier,item,quantity,price,key]=need(ctx.fields,5,TOPICS.compras.split('\n')[0]);return saved(await call(ctx.db,'request_purchase',{p_supplier:id(supplier,'ID do fornecedor'),p_item:id(item,'ID do item'),p_quantity:count(quantity,1,1000000,'a quantidade'),p_unit_minor:money(price),p_key:id(key,'chave')}),'Compra solicitada.','/erp/compras');},
async 'revisar compra'(ctx){allow(ctx.role,MANAGE);const [item,decision,reason]=need(ctx.fields,3,TOPICS.compras.split('\n')[1]);return saved(await call(ctx.db,'review_purchase',{p_id:id(item,'ID'),p_decision:choice(decision,['approved','rejected','cancelled'],'Decisão'),p_reason:text(reason,2,500,'o motivo')}),'Compra revisada.','/erp/compras');},
async 'receber compra'(ctx){allow(ctx.role,MANAGE);const [item,quantity,reference,key]=need(ctx.fields,4,TOPICS.compras.split('\n')[2]);return saved(await call(ctx.db,'receive_purchase',{p_id:id(item,'ID'),p_quantity:count(quantity,1,1000000,'a quantidade'),p_reference:text(reference,2,500,'a referência'),p_key:id(key,'chave')}),'Recebimento registrado.','/erp/compras');},
async 'criar item'(ctx){allow(ctx.role,MANAGE);const [dept,name,sku,unit,minimum]=need(ctx.fields,5,TOPICS.estoque.split('\n')[0]);return saved(await call(ctx.db,'procurement_master',{p_operation:'item',p_data:{department_id:await departmentId(ctx.db,dept),name:text(name,2,160,'o nome'),sku:text(sku,2,40,'o SKU'),unit:choice(unit,UNITS,'Unidade'),minimum_stock:count(minimum,0,100000000,'o mínimo')}}),'Item registrado.','/erp/estoque');},
async 'ajustar mínimo'(ctx){allow(ctx.role,MANAGE);const [item,minimum]=need(ctx.fields,2,TOPICS.estoque.split('\n')[1]);return saved(await call(ctx.db,'procurement_master',{p_operation:'item_minimum',p_data:{id:id(item,'ID do item'),minimum_stock:count(minimum,0,100000000,'o mínimo')}}),'Mínimo atualizado.','/erp/estoque');},
async 'movimentar estoque'(ctx){allow(ctx.role,MANAGE);const [item,kind,quantity,reference,key]=need(ctx.fields,5,TOPICS.estoque.split('\n')[2]);return saved(await call(ctx.db,'move_inventory',{p_item:id(item,'ID do item'),p_kind:choice(kind,['opening','issue','adjustment_in','adjustment_out'],'Tipo'),p_quantity:count(quantity,1,1000000,'a quantidade'),p_reference:text(reference,2,500,'a referência'),p_key:id(key,'chave')}),'Movimento registrado.','/erp/estoque');},
async 'criar fornecedor'(ctx){allow(ctx.role,MANAGE);const [dept,name,tax,contact]=need(ctx.fields,4,TOPICS.fornecedores.split('\n')[0]);return saved(await call(ctx.db,'procurement_master',{p_operation:'supplier',p_data:{department_id:await departmentId(ctx.db,dept),name:text(name,2,160,'o nome'),tax_id:blank(tax).replace(/[.\-/\s]/g,''),contact:blank(contact).slice(0,254)}}),'Fornecedor registrado.','/erp/fornecedores');},
async 'ativar fornecedor'(ctx){allow(ctx.role,MANAGE);const [item,active]=need(ctx.fields,2,TOPICS.fornecedores.split('\n')[1]);return saved(await call(ctx.db,'procurement_master',{p_operation:'supplier_active',p_data:{id:id(item,'ID'),active:choice(active,['true','false'],'Estado')==='true'}}),'Fornecedor atualizado.','/erp/fornecedores');},
async 'criar oportunidade'(ctx){allow(ctx.role,CRM);const [customer,partner,title,estimate,follow,key]=need(ctx.fields,6,TOPICS.vendas.split('\n')[0]);const amount=estimate==='-'?null:money(estimate);return saved(await call(ctx.db,'create_opportunity',{p_customer:id(customer,'ID do cliente'),p_partner:partner==='-'?null:id(partner,'ID do parceiro'),p_title:text(title,2,160,'o título'),p_estimate:amount,p_followup:optionalDay(follow),p_key:id(key,'chave')}),'Oportunidade registrada.','/erp/vendas');},
async 'avançar oportunidade'(ctx){allow(ctx.role,CRM);const [item,ver,stage,note,follow]=need(ctx.fields,5,TOPICS.vendas.split('\n')[1]);return saved(await call(ctx.db,'advance_opportunity',{p_id:id(item,'ID'),p_version:version(ver),p_stage:choice(stage,['qualified','proposal','negotiation','won','lost'],'Estágio'),p_note:text(note,2,1000,'a nota'),p_followup:optionalDay(follow)}),'Oportunidade atualizada.','/erp/vendas');},
async 'criar parceiro'(ctx){allow(ctx.role,MANAGE);const [dept,name,category,contact,agreement]=need(ctx.fields,5,TOPICS.parceiros.split('\n')[0]);return saved(await call(ctx.db,'manage_partner',{p_operation:'create',p_data:{department_id:await departmentId(ctx.db,dept),name:text(name,2,160,'o nome'),category:choice(category,['licensing','tourism','referral','service','other'],'Categoria'),contact:blank(contact),agreement_reference:blank(agreement)}}),'Parceiro registrado.','/erp/parceiros');},
async 'ativar parceiro'(ctx){allow(ctx.role,MANAGE);const [item,active]=need(ctx.fields,2,TOPICS.parceiros.split('\n')[1]);return saved(await call(ctx.db,'manage_partner',{p_operation:'active',p_data:{id:id(item,'ID'),active:choice(active,['true','false'],'Estado')==='true'}}),'Parceiro atualizado.','/erp/parceiros');},
async 'criar ordem'(ctx){allow(ctx.role,CRM);const [dept,customer,asset,title,description,priority,due,key]=need(ctx.fields,8,TOPICS.ordens.split('\n')[0]);return saved(await call(ctx.db,'create_work_order',{p_dept:await departmentId(ctx.db,dept),p_customer:customer==='-'?null:id(customer,'ID do cliente'),p_asset:asset==='-'?null:id(asset,'ID do bem'),p_title:text(title,2,160,'o título'),p_description:text(description,2,4000,'a descrição'),p_priority:choice(priority,PRIORITY,'Prioridade'),p_due:optionalWhen(due),p_key:id(key,'chave')}),'Ordem registrada.','/erp/ordens');},
async 'avançar ordem'(ctx){allow(ctx.role,CRM);const [item,ver,event,note]=need(ctx.fields,4,TOPICS.ordens.split('\n')[1]);return saved(await call(ctx.db,'advance_work_order',{p_id:id(item,'ID'),p_version:version(ver),p_event:choice(event,['started','completed','cancelled'],'Evento'),p_note:text(note,2,1000,'a nota')}),'Ordem atualizada.','/erp/ordens');},
async 'registrar bem'(ctx){allow(ctx.role,MANAGE);const [dept,code,name,category,resource]=need(ctx.fields,5,TOPICS['patrimônio']);return saved(await call(ctx.db,'register_asset',{p_dept:await departmentId(ctx.db,dept),p_code:text(code,2,40,'o código'),p_name:text(name,2,160,'o nome'),p_category:choice(category,['vessel','equipment','vehicle','facility','furniture','it','other'],'Categoria'),p_resource:resource==='-'?null:id(resource,'ID do recurso')}),'Bem registrado.','/erp/patrimonio');},
async 'agendar manutenção'(ctx){allow(ctx.role,MANAGE);const [asset,title,kind,priority,start,end,key]=need(ctx.fields,7,TOPICS['manutenção'].split('\n')[0]);return saved(await call(ctx.db,'schedule_maintenance',{p_asset:id(asset,'ID do bem'),p_title:text(title,2,160,'o título'),p_kind:choice(kind,['preventive','corrective','inspection'],'Tipo'),p_priority:choice(priority,PRIORITY,'Prioridade'),p_start:when(start),p_end:when(end),p_key:id(key,'chave')}),'Manutenção agendada.','/erp/manutencao');},
async 'avançar manutenção'(ctx){allow(ctx.role,MANAGE);const [item,event,note]=need(ctx.fields,3,TOPICS['manutenção'].split('\n')[1]);return saved(await call(ctx.db,'advance_maintenance',{p_id:id(item,'ID'),p_event:choice(event,['start','complete','cancel'],'Evento'),p_note:text(note,2,1000,'a nota')}),'Manutenção atualizada.','/erp/manutencao');},
async 'registrar documento'(ctx){allow(ctx.role,MANAGE);const [dept,title,category,reference,issued,expires,key]=need(ctx.fields,7,TOPICS.documentos.split('\n')[0]);return saved(await call(ctx.db,'register_business_document',{p_dept:await departmentId(ctx.db,dept),p_title:text(title,2,160,'o título'),p_category:choice(category,['contract','license','insurance','policy','certificate','other'],'Categoria'),p_reference:text(reference,2,500,'a referência'),p_issued:optionalDay(issued),p_expires:optionalDay(expires),p_key:id(key,'chave')}),'Documento registrado.','/erp/documentos');},
async 'revisar documento'(ctx){allow(ctx.role,MANAGE);const [item,decision,note]=need(ctx.fields,3,TOPICS.documentos.split('\n')[1]);return saved(await call(ctx.db,'review_business_document',{p_id:id(item,'ID'),p_decision:choice(decision,['approved','archived'],'Decisão'),p_note:text(note,2,1000,'a nota')}),'Documento revisado.','/erp/documentos');},
async 'criar campanha'(ctx){allow(ctx.role,MANAGE);const [dept,title,channel,objective,start,end,budget,key]=need(ctx.fields,8,TOPICS.marketing.split('\n')[0]);const amount=budget==='0'||/^0(?:[.,]0{1,2})?$/.test(budget)?'0':money(budget);return saved(await call(ctx.db,'create_marketing_plan',{p_dept:await departmentId(ctx.db,dept),p_title:text(title,3,160,'o título'),p_channel:choice(channel,['instagram','whatsapp','google','website','email','other'],'Canal'),p_objective:text(objective,3,400,'o objetivo'),p_start:day(start),p_end:day(end),p_budget:amount,p_key:id(key,'chave')}),'Campanha registrada.','/erp/marketing');},
async 'revisar campanha'(ctx){allow(ctx.role,MANAGE);const [item,decision,note,yes]=need(ctx.fields,4,TOPICS.marketing.split('\n')[1]);confirm(yes);return saved(await call(ctx.db,'review_marketing_plan',{p_id:id(item,'ID'),p_action:choice(decision,['approve','cancel','complete'],'Decisão'),p_note:text(note,3,400,'a nota')}),'Campanha revisada.','/erp/marketing');},
async 'registrar métrica'(ctx){allow(ctx.role,MANAGE);const [plan,date,spend,impressions,clicks,conversions,evidence,yes]=need(ctx.fields,8,TOPICS.marketing.split('\n')[2]);confirm(yes);const metric=v=>{if(!/^\d{1,13}$/.test(v)||BigInt(v)>1000000000000n)throw new MaryErpError('Confira o indicador.');return BigInt(v).toString();};const amount=spend==='0'||/^0(?:[.,]0{1,2})?$/.test(spend)?'0':money(spend);return saved(await call(ctx.db,'record_marketing_daily',{p_plan:id(plan,'ID do plano'),p_date:day(date),p_spend:amount,p_impressions:metric(impressions),p_clicks:metric(clicks),p_conversions:metric(conversions),p_evidence:text(evidence,3,400,'a evidência')}),'Métrica registrada.','/erp/marketing');},
async 'atribuir acesso'(ctx){allow(ctx.role,['admin']);const [user,role,dept,state,expected,evidence,yes]=need(ctx.fields,7,TOPICS.equipe.split('\n')[0]);confirm(yes);return saved(await call(ctx.db,'admin_assign_staff',{p_user:id(user,'ID do usuário'),p_role:choice(role,['operator','manager','finance'],'Papel'),p_dept:await departmentId(ctx.db,dept),p_active:choice(state,['active','inactive'],'Estado')==='active',p_expected:text(expected,1,100,'o estado esperado'),p_evidence:text(evidence,3,400,'a evidência')}),'Acesso atualizado.','/erp/rh');},
async 'tratar alerta'(ctx){allow(ctx.role,ALL);const [dept,kind,revision,action]=need(ctx.fields,4,TOPICS.alertas.split('\n')[0]);if(!Object.hasOwn(alertInfo,kind))throw new MaryErpError('Tipo de alerta inválido. Veja ajuda | alertas.');const args={p_dept:id(dept,'ID do departamento'),p_kind:kind,p_revision:version(revision)};const name=action==='task'?'create_ops_alert_task':'review_ops_alert';return saved(await call(ctx.db,name,action==='task'?args:{...args,p_action:choice(action,['acknowledge','escalate'],'Ação')}),'Alerta tratado.','/erp/automacoes');},
async 'escalar mensagem'(ctx){allow(ctx.role,CRM);const [item]=need(ctx.fields,1,TOPICS.inbox.split('\n')[0]);return saved(await call(ctx.db,'escalate_channel_message',{p_id:id(item,'ID')}),'Mensagem escalada.','/erp/inbox');},
async 'assumir conversa'(ctx){allow(ctx.role,CRM);const [thread,action]=need(ctx.fields,2,TOPICS.inbox.split('\n')[1]);return saved(await call(ctx.db,'change_mary_thread',{p_id:id(thread,'ID da conversa'),p_action:choice(action,['takeover','resume'],'Ação')}),'Conversa atualizada.','/erp/inbox');},
async 'decidir revisão'(ctx){allow(ctx.role,['admin','manager','finance']);const [item,decision]=need(ctx.fields,2,TOPICS.inbox.split('\n')[2]);return insert(ctx.db.from('mary_review_requests').update({status:choice(decision,['approved','rejected'],'Decisão')}).eq('id',id(item,'ID')).select('id').single(),'Revisão registrada.','/erp/inbox');},
async 'registrar homologação'(ctx){allow(ctx.role,['admin']);const [key,status,evidence]=need(ctx.fields,3,'Registrar homologação | chave | pending, passed ou failed | evidência');if(!validCheck(key,status,evidence))throw new MaryErpError('Confira a chave, o estado e a evidência. Veja ajuda | configurações.');return saved(await call(ctx.db,'record_ops_check',{p_key:key,p_status:choice(status,Object.keys(checkStates),'Estado'),p_evidence:text(evidence,3,500,'a evidência')}),'Homologação registrada.','/erp/configuracoes');},
async 'pausar canal'(ctx){allow(ctx.role,['admin']);const [channel,dept,yes]=need(ctx.fields,3,'Pausar canal | whatsapp ou instagram | departamento | sim');confirm(yes);return saved(await call(ctx.db,'pause_ops_channel',{p_channel:choice(channel,['whatsapp','instagram'],'Canal'),p_dept:await departmentId(ctx.db,dept)}),'Saída do canal pausada.','/erp/integracoes');},
async 'ativar recurso'(ctx){allow(ctx.role,MANAGE);const [resource,yes]=need(ctx.fields,2,'Ativar recurso | ID recurso | sim');confirm(yes);return saved(await call(ctx.db,'manage_catalog',{p_operation:'activate_resource',p_data:{resource_id:id(resource,'ID do recurso'),confirmed:true}}),'Recurso ativado.','/erp/catalogo');},
async 'definir política comercial'(ctx){allow(ctx.role,MANAGE);const [service,enabled,deposit,party,step,maxMinutes,horizon,quote,terms]=need(ctx.fields,9,TOPICS['catálogo'].split('\n')[6]);const n=(v,min,max,label)=>{try{return intBetween(v,min,max);}catch{throw new MaryErpError('Confira '+label+'.');}};return saved(await call(ctx.db,'manage_mary_sales_policy',{p_service:id(service,'ID do serviço'),p_enabled:choice(enabled,['yes','no'],'Estado')==='yes',p_deposit:n(deposit,1,10000,'o depósito'),p_party:n(party,1,500,'as pessoas'),p_step:n(step,1,1440,'o passo'),p_max:n(maxMinutes,1,43200,'o máximo'),p_horizon:n(horizon,1,365,'o horizonte'),p_quote:n(quote,5,120,'a cotação'),p_terms:text(terms,3,400,'os termos')}),'Política comercial registrada.','/erp/reservas/comercial');},
async 'tratar escalonamento'(ctx){allow(ctx.role,MANAGE);const [item,action,note,yes]=need(ctx.fields,4,TOPICS.inbox.split('\n')[5]);confirm(yes);const act=choice(action,['take','resolve','release'],'Ação');const body=note==='-'?'':text(note,act==='resolve'?3:0,400,'a nota');if(act==='resolve'&&body.length<3)throw new MaryErpError('A resolução precisa de uma nota.');return saved(await call(ctx.db,'act_handoff_case',{p_id:id(item,'ID'),p_action:act,p_note:body}),'Escalonamento atualizado.','/erp/inbox/escalonamentos');},
async 'criar piloto'(ctx){allow(ctx.role,MANAGE);const [dept,name,role,key]=need(ctx.fields,4,TOPICS['náutica'].split('\n')[0]);return saved(await call(ctx.db,'nautical_pilot_create',{p_department:await departmentId(ctx.db,dept),p_name:text(name,2,160,'o nome'),p_role:choice(role,['owner','employee','contractor','guest','other'],'Vínculo'),p_key:id(key,'chave')}),'Piloto registrado.','/erp/embarcacoes/insights');},
async 'salvar habilitação'(ctx){allow(ctx.role,MANAGE);const [pilot,kind,category,number,issuer,issued,expires,status,evidence,ver]=need(ctx.fields,10,TOPICS['náutica'].split('\n')[1]);const k=choice(kind,['CHA','CIR','CERTIFICATE','OTHER'],'Documento');const cats=['Arrais-Amador','Mestre-Amador','Capitão-Amador','Motonauta','Veleiro'];const cat=k==='CHA'?choice(category,cats,'Categoria'):text(category,1,100,'a categoria');const n=Number(ver);if(!/^\d+$/.test(ver)||!Number.isSafeInteger(n)||n<0||n>1000000)throw new MaryErpError('Confira a versão.');return saved(await call(ctx.db,'nautical_credential_save',{p_pilot:id(pilot,'ID do piloto'),p_kind:k,p_category:cat,p_number:blank(number)||null,p_issuer:blank(issuer)||null,p_issue:optionalDay(issued),p_expiry:optionalDay(expires),p_status:choice(status,['dated','unknown','no_expiry_recorded'],'Validade'),p_evidence:text(evidence,3,500,'a evidência'),p_version:n}),'Habilitação registrada.','/erp/embarcacoes/insights');},
async 'atribuir piloto'(ctx){allow(ctx.role,MANAGE);const [vessel,pilot,ver]=need(ctx.fields,3,TOPICS['náutica'].split('\n')[2]);return saved(await call(ctx.db,'nautical_assign_pilot',{p_vessel:id(vessel,'ID da embarcação'),p_pilot:id(pilot,'ID do piloto'),p_version:version(ver)}),'Piloto atribuído.','/erp/embarcacoes/insights');},
async 'decidir autorização'(ctx){allow(ctx.role,['admin']);const [item,fingerprint,decision,note,yes]=need(ctx.fields,5,TOPICS['autorizações'].split('\n')[0]);confirm(yes);if(!/^[0-9a-f]{64}$/i.test(fingerprint))throw new MaryErpError('A impressão digital precisa ter 64 caracteres hexadecimais.');return saved(await call(ctx.db,'mary_decide_action',{p_id:id(item,'ID'),p_fingerprint:fingerprint.toLowerCase(),p_decision:choice(decision,['approve','reject'],'Decisão'),p_note:text(note,3,500,'a nota')}),'Decisão de autorização registrada.','/erp/autorizacoes-mary');},
async 'inscrever autonomia'(ctx){allow(ctx.role,['admin']);const [staff,thread,template,evidence,ops,yes]=need(ctx.fields,6,TOPICS.autonomia.split('\n')[0]);confirm(yes);return saved(await call(ctx.db,'mary_proactive_enroll_access',{p_staff:id(staff,'ID do usuário'),p_thread:id(thread,'ID da conversa'),p_template:template==='-'?null:id(template,'ID do template'),p_consent:text(evidence,3,400,'a evidência'),p_active:true,p_ops_access:choice(ops,['yes','no'],'Acesso operacional')==='yes'}),'Autonomia inscrita.','/erp/autonomia-mary');},
async 'revogar autonomia'(ctx){allow(ctx.role,['admin']);const [staff,yes]=need(ctx.fields,2,TOPICS.autonomia.split('\n')[1]);confirm(yes);return saved(await call(ctx.db,'mary_proactive_enroll_access',{p_staff:id(staff,'ID do usuário'),p_thread:null,p_template:null,p_consent:'',p_active:false,p_ops_access:false}),'Autonomia revogada.','/erp/autonomia-mary');},
async 'revisar checkout'(ctx){allow(ctx.role,FINANCE);const [item,decision,yes]=need(ctx.fields,3,'Revisar checkout | ID | approve ou cancel | sim');confirm(yes);return saved(await call(ctx.db,'review_payment_checkout',{p_id:id(item,'ID'),p_approve:choice(decision,['approve','cancel'],'Decisão')==='approve'}),'Checkout revisado.','/erp/financeiro/cobrancas');},
async 'liquidar checkout'(ctx){allow(ctx.role,FINANCE);const [item,yes]=need(ctx.fields,2,'Liquidar checkout | ID | sim');confirm(yes);return saved(await call(ctx.db,'submit_checkout_settlement',{p_id:id(item,'ID')}),'Liquidação de checkout enviada.','/erp/financeiro/cobrancas');},
async 'registrar conta meta'(ctx){allow(ctx.role,['admin']);const [channel,account,recipient,dept,evidence,yes]=need(ctx.fields,6,TOPICS['integrações'].split('\n')[2]);confirm(yes);if(!/^\d{1,32}$/.test(account)||!/^\d{1,32}$/.test(recipient))throw new MaryErpError('Conta e destinatário aceitam de 1 a 32 dígitos.');return saved(await call(ctx.db,'admin_register_meta_account',{p_channel:choice(channel,['whatsapp','instagram'],'Canal'),p_account:account,p_recipient:recipient,p_dept:await departmentId(ctx.db,dept),p_evidence:text(evidence,3,400,'a evidência')}),'Conta Meta registrada no ERP.','/erp/integracoes/meta');},
async 'ajustar conta meta'(ctx){allow(ctx.role,['admin']);const [account,state,evidence,yes]=need(ctx.fields,4,TOPICS['integrações'].split('\n')[3]);confirm(yes);const mode=choice(state,['disabled','ingress','outbound'],'Estado');return saved(await call(ctx.db,'admin_set_meta_account',{p_id:id(account,'ID da conta'),p_ingress:mode!=='disabled',p_outbound:mode==='outbound',p_evidence:text(evidence,3,400,'a evidência')}),'Conta Meta atualizada.','/erp/integracoes/meta');},
async 'registrar ativo meta'(ctx){allow(ctx.role,['admin']);const [account,kind,ref,language,label,evidence,days,yes]=need(ctx.fields,8,TOPICS['integrações'].split('\n')[4]);confirm(yes);const k=choice(kind,['template','image','audio','document','video'],'Tipo');return saved(await call(ctx.db,'admin_register_meta_asset',{p_account_id:id(account,'ID da conta'),p_kind:k,p_ref:text(ref,1,200,'a referência'),p_language:k==='template'?text(language,2,16,'o idioma'):null,p_label:text(label,1,160,'o rótulo'),p_evidence:text(evidence,3,400,'a evidência'),p_days:count(days,1,30,'os dias')}),'Ativo Meta registrado.','/erp/integracoes/meta');},
async 'ajustar ativo meta'(ctx){allow(ctx.role,['admin']);const [asset,state,yes]=need(ctx.fields,3,TOPICS['integrações'].split('\n')[5]);confirm(yes);return saved(await call(ctx.db,'admin_set_meta_asset',{p_id:id(asset,'ID do ativo'),p_active:choice(state,['enable','disable'],'Estado')==='enable'}),'Ativo Meta atualizado.','/erp/integracoes/meta');},
async 'faq automática'(ctx){allow(ctx.role,['admin']);const [account,knowledge,state,evidence,days,yes]=need(ctx.fields,6,TOPICS['integrações'].split('\n')[6]);confirm(yes);return saved(await call(ctx.db,'admin_set_mary_auto_faq',{p_account:id(account,'ID da conta'),p_knowledge:id(knowledge,'ID do conhecimento'),p_enabled:choice(state,['enable','disable'],'Estado')==='enable',p_evidence:text(evidence,3,400,'a evidência'),p_days:count(days,1,30,'os dias')}),'FAQ automática atualizada.','/erp/integracoes/meta');}
};
const CONSULT_F=folded(CONSULT),WRITE_F=folded(WRITE),TOPICS_F=folded(TOPICS);
const RESERVED_F=new Set([...RESERVED].map(fold));
function parse(message){if(typeof message!=='string'||!message.trim()||message.length>2000)return null;const parts=message.split('|').map(v=>v.trim());let name=fold(parts[0]);let fields=parts.slice(1);if(parts.length===1){const words=parts[0].split(/\s+/);const head=fold(words[0]);if(head==='consultar'||head==='ajuda'){name=head;fields=words.slice(1);}if(head==='modulos')name='modulos';}if(RESERVED_F.has(name)||(name!=='consultar'&&name!=='ajuda'&&name!=='modulos'&&!WRITE_F[name]))return null;return {name,fields};}
export function maryErpHandled(message){return parse(message)!==null;}
export async function executeMaryErp(db,role,message){const parsed=parse(message);if(!parsed)return null;try{if(parsed.name==='modulos')return {status:200,reply:'Módulos do ERP no seu perfil. Comandos explícitos usam a sessão, a permissão e o serviço já existente de cada página.\n\n'+modulesFor(role)+'\n\nEnvie ajuda | módulo para o formato. Envio externo, pagamento com cartão e mensagem a cliente não saem por aqui.'};if(parsed.name==='ajuda')return {status:200,reply:helpFor(role,parsed.fields.join(' | '))};if(parsed.name==='consultar'){const fn=CONSULT_F[fold(parsed.fields[0])];if(!fn)throw new MaryErpError('Consulta não reconhecida. Envie módulos ou ajuda | módulo.\n\n'+Object.keys(CONSULT).join(', '));return await fn({db,role,fields:parsed.fields});}return await WRITE_F[parsed.name]({db,role,fields:parsed.fields});}catch(e){if(e instanceof MaryErpError)return {status:e.status,reply:e.reply};return {status:503,reply:'Não foi possível concluir a operação no ERP. Nenhuma conclusão foi confirmada.'};}}

// Read aliases only. Never infer a mutation from free text.
const readTargets = {
 crm:'clientes', calendario:'agenda', reservas:'agenda', rh:'equipe', financeiro:'obrigações',
 contabilidade:'conciliação', automacoes:'resumo alertas', catalogo:'catálogo',midias:'mídias',
 patrimonio:'patrimônio', manutencao:'manutenção', configuracoes:'configurações',integracoes:'integrações',
 'autorizacoes-mary':'autorizações','autonomia-mary':'autonomia',embarcacoes:'kanban náutico',
 '':'resumo operacional',relatorios:'relatórios'
};
export function maryModules(role){
 return NAV.filter(([, ,roles])=>roles.includes(role)).map(([slug,label,,hint])=>{
   const target=readTargets[slug]??slug;
   const read=hint.startsWith('consultar | departamento')?hint:
     target.startsWith('resumo ')||target==='kanban náutico'?target:
     slug==='relatorios'?'consultar | relatórios | início | fim':'consultar | '+target;
   return {slug,label,read};
 });
}
export function maryReadAlias(message,role){
 if(message.includes('|'))return message;
 const query=fold(message.trim()).replace(/^mary[, :]+/,'').replace(/[?!.]+$/,'')
   .replace(/^(?:por favor[, ]+)?(?:me )?(?:mostre|mostrar|liste|listar|ver|consultar|consulte|quais sao|como estao|como esta)(?: (?:meus|minhas|as|os|a|o))? /,'');
 const key=({'clientes':'crm','agenda':'calendario','equipe':'rh','ordens':'ordens','documentos':'documentos','midias':'midias','alertas':'automacoes','embarcacoes':'embarcacoes','jets':'garagem','jet skis':'garagem'})[query]??query;
 if(['jets','jet skis'].includes(query))return 'jet skis na garagem';
 const lookup=/^(?:buscar|busque|encontre|procure|pesquisar) (?:o |a )?(cliente|fornecedor|parceiro|item|patrimonio|embarcacao) (.{2,160})$/.exec(query);
 if(lookup){
  const name=message.trim().replace(/^mary[, :]+/i,'').replace(/[?!.]+$/,'').split(/\s+/).slice(-lookup[2].split(/\s+/).length).join(' ');
  return (lookup[1]==='embarcacao'?'embarcação':'buscar '+lookup[1])+' | '+name;
 }
 const found=maryModules(role).find(m=>fold(m.label)===key||m.slug===key);
 if(!found||!key||found.slug==='relatorios')return message;
 return found.read;
}
