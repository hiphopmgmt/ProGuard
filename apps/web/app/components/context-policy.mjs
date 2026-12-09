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

export function erpSubItems(section,role='admin'){
 const root=section?'/erp/'+section:'/erp';
 const overview={label:'Visão geral',url:root};
 const sub={
 crm:[{label:'Cadastros',url:root+'#cadastros'},{label:'Novo cliente',url:root+'#novo-cliente'}],
 reservas:[overview,{label:'Disponibilidade',url:root+'#disponibilidade'},{label:'Departamentos e recursos',url:root+'#recursos'},{label:'Central comercial',url:root+'/comercial'},{label:'Lista de espera',url:root+'/espera'}],
 financeiro:[overview,{label:'Cobranças',url:root+'/cobrancas'},{label:'Conciliação',url:root+'/conciliacao'},{label:'Relatórios financeiros',url:root+'/relatorios'}],
 inbox:[overview,{label:'Escalonamentos',url:root+'/escalonamentos'}],
 integracoes:[overview,{label:'Contas Meta',url:root+'/meta'}]
 };
 if(section==='financeiro'&&!['admin','finance'].includes(role)||section==='integracoes'&&role!=='admin'||section==='inbox'&&!['admin','manager'].includes(role))return [overview];
 return sub[section]||[overview];
}
export function hasSecondaryNav(links){return links.length>1;}
