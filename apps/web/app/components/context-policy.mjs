const SMALL=new Set(['a','o','as','os','de','da','do','das','dos','e','em','no','na','nos','nas','por','para','com','sem','ao','aos','à','às']);
export function titleCase(s){return s.split(/(\s+)/).map((w,i)=>{if(!w.trim()||/^[A-Z0-9#-]{2,}$/.test(w))return w;const lower=w.toLocaleLowerCase('pt-BR');return i>0&&SMALL.has(lower)?lower:w.charAt(0).toLocaleUpperCase('pt-BR')+w.slice(1)}).join('')}
export function normalize(s){return String(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim()}
export function dateKey(value,year=2026){const s=String(value||'').trim();let m=s.match(/^(\d{4})-(\d{2})-(\d{2})(?:$|\s|T)/);let y,mo,d;if(m){[,y,mo,d]=m.map(Number)}else{m=s.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?(?:$|\s|·)/);if(!m)return null;d=Number(m[1]);mo=Number(m[2]);y=Number(m[3]||year)}const dt=new Date(Date.UTC(y,mo-1,d));if(dt.getUTCFullYear()!==y||dt.getUTCMonth()!==mo-1||dt.getUTCDate()!==d)return null;return dt.toISOString().slice(0,10)}
export function monthShift(date,dir){const d=new Date(date+'T12:00:00Z');return new Date(Date.UTC(d.getUTCFullYear(),d.getUTCMonth()+dir,1)).toISOString().slice(0,10)}
export function swipeDirection(dx,dy){return Math.abs(dx)>55&&Math.abs(dx)>Math.abs(dy)*1.5?(dx<0?1:-1):0}
export function contextualActions(id,views){
 const a=(module,view,label,desc,kind='record')=>({module,view,label,desc,kind});
 const common=[a('bookings','Todas as reservas','Reserva','Cliente e serviço','booking'),a('crm','Clientes','Cliente','Cadastrar contato'),a('finance','Contas a receber','Receita','Registrar entrada'),a('finance','Contas a pagar','Despesa','Registrar saída'),a('finance','Escanear documentos','Escanear Documento','Abrir câmera','scan')];
 const map={
 calendar:[a('calendar','Agenda geral','Compromisso','Agendar na data selecionada'),a('bookings','Todas as reservas','Reserva','Nova reserva na agenda','booking'),a('bookings','Bloqueios','Bloqueio','Bloquear recurso e horário')],
 bookings:[common[0],a('bookings','Bloqueios','Bloqueio','Bloquear recurso'),a('bookings','Lista de espera','Lista de Espera','Registrar solicitação')],
 crm:[common[1],a('crm','Leads','Lead','Cadastrar oportunidade'),a('crm','Relacionamento','Interação','Registrar acompanhamento')],
 finance:[common[2],common[3],common[4]],
 inbox:[a('inbox','Conversas','Conversa','Registrar atendimento local'),a('crm','Relacionamento','Follow-up','Registrar retorno'),a('crm','Clientes','Cliente','Cadastrar contato')],
 rental:[a('bookings','Todas as reservas','Reserva de Aluguel','Agendar embarcação','booking'),a('rental','Catálogo','Embarcação','Cadastrar recurso'),a('rental','Tarifas','Tarifa','Registrar condição')],
 hotel:[a('bookings','Todas as reservas','Reserva de Hospedagem','Agendar acomodação','booking'),a('hotel','Acomodações','Acomodação','Cadastrar quarto'),a('hotel','Governança','Governança','Registrar serviço')],
 restaurant:[a('restaurant','Reservas de mesa','Reserva de Mesa','Agendar mesa'),a('restaurant','Comandas','Comanda','Registrar pedido'),a('restaurant','Cardápio','Item do Cardápio','Cadastrar produto')]
 };
 const readonly=new Set(['audit','reports','overview','settings','integrations']);
 const own=map[id]||(!readonly.has(id)?views.filter(v=>!/visão|disponibilidade|histórico|desempenho|alertas|inteligência/i.test(v)).slice(0,3).map(v=>a(id,v,titleCase(v),'Criar registro nesta seção')):[]);
 const seen=new Set();return [...own,...common].filter(x=>{const k=x.module+'|'+x.view;if(seen.has(k))return false;seen.add(k);return true}).slice(0,8)
}
export function exactCustomerRows(rows,index,name){return rows.filter(r=>normalize(r.cells[index])===normalize(name))}


const C=['admin','manager','operator'],M=['admin','manager'],F=['admin','finance'],A=['admin'],S=['admin','manager','operator','finance'];
const item=(label,url,roles=C)=>({label,url,roles});
const act=(label,url,description,roles=C,icon='record')=>({label,url,description,roles,icon});
const catalog={
 embarcacoes:{links:[item('Kanban de embarcações','/erp/embarcacoes'),item('Insights Náuticos','/erp/embarcacoes/insights'),item('Garagem náutica','/erp/garagem'),item('Zeladoria náutica','/erp/zeladoria')],actions:[act('Nova embarcação','/erp/embarcacoes?create=1','Cadastrar embarcação e abrir solicitação',C,'booking')]},
 crm:{links:[item('Clientes','/erp/crm'),item('Kanban','/erp/crm?view=kanban'),item('Oportunidades','/erp/vendas')],actions:[act('Novo cliente','/erp/crm?create=1','Cadastrar perfil e relacionamento',C,'customer'),act('Nova oportunidade','/erp/vendas#nova-oportunidade','Registrar negociação',C,'sales')]},
 reservas:{links:[item('Visão geral','/erp/reservas'),item('Disponibilidade','/erp/reservas#disponibilidade'),item('Agenda de reservas','/erp/reservas#recursos'),item('Central comercial','/erp/reservas/comercial'),item('Lista de espera','/erp/reservas/espera'),item('Calendário','/erp/calendario')],actions:[act('Nova reserva','/erp/reservas#disponibilidade','Consultar recurso e criar bloqueio',C,'booking'),act('Nova proposta','/erp/reservas/comercial#nova-proposta','Consultar preço e disponibilidade',C,'sales'),act('Lista de espera','/erp/reservas/espera#nova-solicitacao','Registrar interesse',C,'booking')]},
 calendario:{links:[item('Calendário','/erp/calendario'),item('Reservas','/erp/reservas')],actions:[act('Nova reserva','/erp/reservas#disponibilidade','Consultar horários e recursos',C,'booking'),act('Nova tarefa','/erp/tarefas#nova-tarefa','Registrar atividade',C,'task')]},
 financeiro:{links:[item('Visão geral','/erp/financeiro',F),item('Contas e rascunhos','/erp/financeiro#rascunhos',F),item('Liquidações','/erp/financeiro#liquidacoes',F),item('Cobranças','/erp/financeiro/cobrancas',F),item('Conciliação','/erp/financeiro/conciliacao',F),item('Relatórios financeiros','/erp/financeiro/relatorios',F)],actions:[act('Novo lançamento','/erp/financeiro#novo-rascunho','Registrar rascunho a pagar ou receber',F,'finance'),act('Escanear documento','/erp/financeiro#escanear','Extrair campos de comprovantes',F,'scan'),act('Registrar liquidação','/erp/financeiro#nova-liquidacao','Submeter pagamento para revisão',F,'finance'),act('Nova cobrança','/erp/financeiro/cobrancas#nova-cobranca','Solicitar checkout',F,'finance')]},
 inbox:{links:[item('Mensagens','/erp/inbox#mensagens'),item('Revisões humanas','/erp/inbox#revisoes',S),item('Escalonamentos','/erp/inbox/escalonamentos',M)],actions:[act('Novo cliente','/erp/crm?create=1','Cadastrar contato manualmente',C,'customer'),act('Nova tarefa','/erp/tarefas#nova-tarefa','Registrar acompanhamento',C,'task')]},
 integracoes:{links:[item('Visão geral','/erp/integracoes',A),item('Contas Meta','/erp/integracoes/meta',A)],actions:[]},
 vendas:{links:[item('Pipeline','/erp/vendas#pipeline'),item('Clientes','/erp/crm')],actions:[act('Nova oportunidade','/erp/vendas#nova-oportunidade','Registrar negociação',C,'sales'),act('Novo cliente','/erp/crm?create=1','Cadastrar contato',C,'customer')]},
 tarefas:{links:[item('Tarefas','/erp/tarefas#registros'),item('Ordens de serviço','/erp/ordens')],actions:[act('Nova tarefa','/erp/tarefas#nova-tarefa','Criar tarefa operacional',C,'task')]},
 compras:{links:[item('Pedidos','/erp/compras#pedidos',S),item('Fornecedores','/erp/fornecedores',S),item('Estoque','/erp/estoque',S)],actions:[act('Solicitar compra','/erp/compras#nova-compra','Criar solicitação para aprovação'),act('Novo fornecedor','/erp/fornecedores#novo-fornecedor','Cadastrar fornecedor',M)]},
 estoque:{links:[item('Saldo por item','/erp/estoque#saldo',S),item('Movimentações','/erp/estoque#movimentacoes',S),item('Compras','/erp/compras',S)],actions:[act('Novo item','/erp/estoque#novo-item','Cadastrar SKU',M),act('Movimentar estoque','/erp/estoque#nova-movimentacao','Entrada, saída ou ajuste',M)]},
 fornecedores:{links:[item('Fornecedores','/erp/fornecedores#cadastros',S),item('Compras','/erp/compras',S)],actions:[act('Novo fornecedor','/erp/fornecedores#novo-fornecedor','Cadastrar fornecedor',M)]},
 parceiros:{links:[item('Parceiros','/erp/parceiros#cadastros'),item('Oportunidades','/erp/vendas')],actions:[act('Novo parceiro','/erp/parceiros#novo-parceiro','Cadastrar parceiro comercial',M)]},
 patrimonio:{links:[item('Bens cadastrados','/erp/patrimonio#bens'),item('Manutenção','/erp/manutencao')],actions:[act('Novo bem','/erp/patrimonio#novo-bem','Cadastrar patrimônio',M),act('Agendar manutenção','/erp/manutencao#nova-manutencao','Programar inspeção ou reparo',M)]},
 manutencao:{links:[item('Ordens de manutenção','/erp/manutencao#ordens'),item('Patrimônio','/erp/patrimonio')],actions:[act('Agendar manutenção','/erp/manutencao#nova-manutencao','Programar intervenção',M)]},
 ordens:{links:[item('Ordens registradas','/erp/ordens#registros'),item('Tarefas','/erp/tarefas')],actions:[act('Nova ordem de serviço','/erp/ordens#nova-ordem','Registrar serviço e prazo',C,'task')]},
 documentos:{links:[item('Registros','/erp/documentos#registros',M),item('Relatórios','/erp/relatorios',M)],actions:[act('Novo documento','/erp/documentos#novo-documento','Registrar referência e validade',M)]},
 conhecimento:{links:[item('Conteúdos','/erp/conhecimento#conteudos'),item('Inbox','/erp/inbox')],actions:[act('Novo conteúdo','/erp/conhecimento#novo-conteudo','Criar rascunho para revisão')]},
 catalogo:{links:[item('Serviços','/erp/catalogo#servicos',M),item('Recursos','/erp/catalogo#novo-recurso',M),item('Preços','/erp/catalogo#preco',M)],actions:[act('Novo serviço','/erp/catalogo#novo-servico','Cadastrar serviço',M),act('Novo recurso','/erp/catalogo#novo-recurso','Cadastrar recurso exclusivo',M)]},
 rh:{links:[item('Equipe','/erp/rh#equipe',A),item('Configurações','/erp/configuracoes',A)],actions:[act('Atribuir acesso','/erp/rh#atribuir-acesso','Vincular conta confirmada',A)]},
 marketing:{links:[item('Campanhas','/erp/marketing#campanhas',M),item('Relatórios','/erp/relatorios',M)],actions:[act('Nova campanha','/erp/marketing#nova-campanha','Planejar campanha',M)]}
};
const deps=new Set(['marina','garagem','zeladoria','aluguel','venda-embarcacoes','late-28','pousada','eventos','habilitacao']);
const scoped=(list,role)=>list.filter(x=>x.roles.includes(role)).map(({roles,...x})=>x);
export function erpSubItems(section,role='admin'){
 const root=section?'/erp/'+section:'/erp',overview={label:'Visão geral',url:root};
 if(deps.has(section)&&C.includes(role))return [overview,...(['marina','garagem','zeladoria','aluguel','venda-embarcacoes'].includes(section)?[{label:'Operação de embarcações',url:'/erp/embarcacoes'}]:[]),{label:'Reservas e serviços',url:root+'#servicos'},{label:'Agenda departamental',url:root+'#agenda'},{label:'Tarefas do departamento',url:root+'#tarefas'}];
 const links=scoped(catalog[section]?.links||[],role);return links.length?links:[overview];
}
export function erpContextActions(path,role='admin'){
 const parts=String(path).split('?')[0].split('/'),s=parts[2]||'',d=parts[3]||'';
 if(s==='crm'&&/^[a-f0-9-]{36}$/i.test(d)&&C.includes(role))return [{label:'Registrar interação',url:'/erp/crm/'+d+'?activity=1',description:'Registrar contato ou visita',icon:'customer'},{label:'Editar cliente',url:'/erp/crm/'+d+'?edit=1',description:'Atualizar perfil e relacionamento',icon:'customer'},{label:'Nova proposta',url:'/erp/reservas/comercial?customer='+d,description:'Consultar serviços para este cliente',icon:'booking'}];
 if(s==='reservas'&&d==='comercial')return scoped([catalog.reservas.actions[1],catalog.reservas.actions[0],catalog.reservas.actions[2]],role);
 if(s==='reservas'&&d==='espera')return scoped([catalog.reservas.actions[2],catalog.reservas.actions[1]],role);
 if(s==='financeiro'&&d==='cobrancas')return scoped([catalog.financeiro.actions[3],catalog.financeiro.actions[0]],role);
 if(s==='financeiro'&&d==='conciliacao')return scoped([act('Registrar linha do extrato','/erp/financeiro/conciliacao#nova-linha','Preparar conciliação',F,'finance'),catalog.financeiro.actions[2]],role);
 if(s==='financeiro'&&d==='relatorios')return scoped([act('Novo fechamento','/erp/financeiro/relatorios#novo-fechamento','Preparar fechamento gerencial',F,'finance')],role);
 if(deps.has(s))return scoped([act('Nova reserva','/erp/reservas#disponibilidade','Consultar serviço e recurso',C,'booking'),act('Nova ordem de serviço','/erp/ordens#nova-ordem','Selecionar departamento e registrar serviço',C,'task'),act('Nova tarefa','/erp/tarefas#nova-tarefa','Selecionar departamento e registrar tarefa',C,'task')],role);
 if(!s)return scoped([catalog.crm.actions[0],catalog.reservas.actions[0],catalog.tarefas.actions[0],catalog.financeiro.actions[0],catalog.financeiro.actions[1]],role);
 return scoped(catalog[s]?.actions||[],role);
}
export function hasSecondaryNav(links){return links.length>1;}
