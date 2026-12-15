'use client';
import {useState} from 'react';
import {useRouter} from 'next/navigation';
import {ArrowLeft,CalendarClock,ShieldAlert,Users,Wrench,Search} from 'lucide-react';
import {fuelPriority} from '../../../../lib/nautical-sheet.mjs';
type Alert={department_id:string;department:string;entity_type:'vessel'|'pilot';entity_id:string;entity_name:string;category:string;code:string;label:string;severity:'critical'|'warning'|'info';due_date:string|null;days_left:number|null;detail:string};
type Credential={id:string;kind:string;category:string;issued_on:string|null;expires_on:string|null;expiry_status:string;version:number;document_number:string|null;issuer:string|null;evidence:string|null};
type Pilot={id:string;name:string;department:string;department_id:string;role_label:string;can_manage:boolean;credentials:Credential[]};
type Dept={id:string;name:string;can_manage:boolean};
type Data={days:number;as_of:string;alerts:Alert[];counts:Record<string,number>;pilots:Pilot[];departments:Dept[]};
export type IdleRow={id:string;name:string;registration:string;days:number};
export type UsedRow={id:string;name:string;registration:string;trips:number};
export type FailureRow={id:string;name:string;registration:string;failures:number;last:string|null};
export type FuelRow={id:string;name:string;registration:string;percent:number|null;liters:number|null;tank:number|null;trips90:number;requested:boolean};
export type ExpiryRow={id:string;name:string;registration:string;label:string;due:string|null;days_left:number|null;entity:string};
export type Usage={idle:IdleRow[];used:UsedRow[];failures:FailureRow[];fuel:FuelRow[];expiries:ExpiryRow[];lifejackets_undated:number};
const cat:Record<string,string>={document:'Documentação',pilot:'Habilitações',maintenance:'Manutenção e segurança',operation:'Operação'};
const severity={critical:'Crítico',warning:'Atenção',info:'Conferir'};
const date=(s:string|null)=>s?s.split('-').reverse().join('/'):'—';
const due=(n:number|null)=>n===null?'Sem data':n<0?'Vencido há '+(-n)+' dia(s)':n===0?'Vence hoje':'Em '+n+' dia(s)';
const norm=(s:string)=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
const text=(v:unknown)=>typeof v==='string'?v:'';
const num=(v:unknown)=>typeof v==='number'&&Number.isFinite(v)?v:typeof v==='string'&&v.trim()&&Number.isFinite(Number(v))?Number(v):null;
const whole=(v:unknown)=>{const n=num(v);return n==null?0:Math.trunc(n);};
function rows(value:unknown){return Array.isArray(value)?value:[];}
export function usageFrom(data:unknown):Usage|null{
 if(!data||typeof data!=='object')return null;
 const row=data as Record<string,unknown>;
 const idle=rows(row.idle).flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const entry=item as Record<string,unknown>;
  const id=text(entry.id),name=text(entry.name);
  if(!id||!name)return [];
  return [{id,name,registration:text(entry.registration),days:whole(entry.days)}];
 });
 const used=rows(row.used).flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const entry=item as Record<string,unknown>;
  const id=text(entry.id),name=text(entry.name);
  if(!id||!name)return [];
  return [{id,name,registration:text(entry.registration),trips:whole(entry.trips)}];
 });
 const failures=rows(row.failures).flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const entry=item as Record<string,unknown>;
  const id=text(entry.id),name=text(entry.name);
  if(!id||!name)return [];
  return [{id,name,registration:text(entry.registration),failures:whole(entry.failures),last:text(entry.last)||null}];
 });
 const fuel=rows(row.fuel).flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const entry=item as Record<string,unknown>;
  const id=text(entry.id),name=text(entry.name);
  if(!id||!name)return [];
  return [{id,name,registration:text(entry.registration),percent:num(entry.percent),liters:num(entry.liters),tank:num(entry.tank),trips90:whole(entry.trips90),requested:entry.requested===true}];
 });
 const expiries=rows(row.expiries).flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const entry=item as Record<string,unknown>;
  const id=text(entry.id),name=text(entry.name),label=text(entry.label);
  if(!id||!name||!label)return [];
  return [{id,name,registration:text(entry.registration),label,due:text(entry.due)||null,days_left:entry.days_left==null?null:whole(entry.days_left),entity:text(entry.entity)||'vessel'}];
 });
 return {idle,used,failures,fuel,expiries,lifejackets_undated:whole(row.lifejackets_undated)};
}
const fuelRank:Record<string,number>={'Comprar agora':0,'Comprar neste mês':1,'Acompanhar':2,'Sem nível registrado':3,'Sem registro':4,'Estoque confortável':5};
function fuelLine(row:FuelRow){
 const bits:string[]=[];
 if(row.percent!=null)bits.push(row.percent+'%');
 if(row.liters!=null)bits.push(row.liters+' L registrados');
 if(row.tank!=null)bits.push('tanque de '+row.tank+' L');
 bits.push(row.trips90+' saída(s) em 90 dias');
 if(row.requested)bits.push('abastecimento solicitado');
 return bits.join(' · ');
}
export function InsightsWorkspace({data,usage}:{data:Data;usage:Usage|null}){
 const router=useRouter(),[filter,setFilter]=useState('all'),[department,setDepartment]=useState('all'),[query,setQuery]=useState('');
 const alerts=data.alerts.filter(a=>(department==='all'||a.department_id===department)&&(filter==='all'||filter===a.category||filter===a.severity)&&norm([a.entity_name,a.label,a.detail].join(' ')).includes(norm(query)));
 const counts=data.counts;
 const fuel=[...(usage?.fuel??[])].sort((a,b)=>(fuelRank[fuelPriority(a.percent,a.trips90,a.requested)]??9)-(fuelRank[fuelPriority(b.percent,b.trips90,b.requested)]??9));
 return <div className="nt-workspace"><a href="/erp/embarcacoes" className="nt-secondary"><ArrowLeft size={15}/> Kanban de embarcações</a><div className="nt-heading"><div><small>MARINA · INTELIGÊNCIA OPERACIONAL</small><h1>Insights Náuticos</h1><p>Uso, paradas, falhas, combustível e vencimentos registrados no ERP.</p></div><select aria-label="Janela de vencimento" value={data.days} onChange={e=>router.push('/erp/embarcacoes/insights?days='+e.target.value)}>{[7,15,30,60,90].map(n=><option value={n} key={n}>Próximos {n} dias</option>)}</select></div>
 <div className="nt-stats">{[['Embarcações com vencimentos',counts.vessels_expired],['Embarcações a vencer',counts.vessels_soon],['Pilotos com habilitação vencida',counts.pilots_expired],['Pilotos com habilitação a vencer',counts.pilots_soon]].map(([l,n])=><div key={String(l)}><small>{l}</small><strong>{n??0}</strong></div>)}</div>
 <p className="nt-helper">Contagens por pessoa ou embarcação, não por documento. Datas registradas, não certificação automática da Marinha. Atualizado em {date(data.as_of)}.</p>
 {!usage&&<section className="nt-insight-panel"><h2>Indicadores de uso</h2><p className="nt-helper">Não foi possível consultar saídas, falhas e vencimentos. A central de alertas continua abaixo.</p></section>}
 {usage&&<div className="nt-insight-grid">
  <section className="nt-insight-panel"><h2>Embarcações paradas há mais tempo</h2><p className="nt-helper">Dias desde o último retorno à garagem. Sem retorno registrado, a conta começa no cadastro. Embarcações em saída ficam de fora.</p>{usage.idle.length?<ol className="nt-rank">{usage.idle.map(row=><li key={row.id}><strong>{row.name}</strong><small>{row.registration||'Sem registro'} · {row.days} dia(s) parada</small></li>)}</ol>:<p className="nt-helper">Nenhuma embarcação parada no escopo disponível.</p>}</section>
  <section className="nt-insight-panel"><h2>Embarcações mais usadas</h2><p className="nt-helper">Saídas em que a embarcação chegou a navegar ou já retornou. O histórico recente da ficha não entra nessa conta.</p>{usage.used.length?<ol className="nt-rank">{usage.used.map(row=><li key={row.id}><strong>{row.name}</strong><small>{row.registration||'Sem registro'} · {row.trips} saída(s)</small></li>)}</ol>:<p className="nt-helper">Nenhuma embarcação no escopo disponível.</p>}</section>
  <section className="nt-insight-panel"><h2>Recorrência de falhas</h2><p className="nt-helper">Ordens corretivas do ativo com o mesmo nome da embarcação. Sem esse vínculo, a falha não aparece aqui.</p>{usage.failures.length?<ol className="nt-rank">{usage.failures.map(row=><li key={row.id}><strong>{row.name}</strong><small>{row.registration||'Sem registro'} · {row.failures} ordem(ns){row.last?' · última em '+date(row.last):''}</small></li>)}</ol>:<p className="nt-helper">Nenhuma falha corretiva vinculada ao nome da embarcação.</p>}</section>
  <section className="nt-insight-panel"><h2>Previsão de compra de combustível</h2><p className="nt-helper">A prioridade junta o nível registrado, o pedido de abastecimento e as saídas dos últimos 90 dias. Sem consumo medido por saída, não há data de compra calculada.</p>{fuel.length?<ol className="nt-rank">{fuel.map(row=>{const priority=fuelPriority(row.percent,row.trips90,row.requested);return <li key={row.id}><strong>{row.name} · {priority}</strong><small>{row.registration||'Sem registro'} · {fuelLine(row)}</small></li>;})}</ol>:<p className="nt-helper">Nenhum nível, volume ou pedido de abastecimento registrado.</p>}</section>
  <section className="nt-insight-panel" id="vencimentos"><h2>Vencimentos próximos</h2><p className="nt-helper">TIE, DPEM, habilitação, extintores, coletes, seguro, sinalizadores e vistoria, dentro da janela selecionada. {usage.lifejackets_undated>0?usage.lifejackets_undated+' embarcação(ões) têm coletes sem data de validade.':'Coletes só entram quando a validade está preenchida na ficha.'}</p>{usage.expiries.length?<ol className="nt-rank">{usage.expiries.map(row=><li key={row.entity+row.id+row.label}><strong>{row.name} · {row.label}</strong><small>{row.entity==='pilot'?'Habilitação':row.registration||'Embarcação'}{row.due?' · '+date(row.due):''} · {due(row.days_left)}{row.entity==='vessel'?' · ':''}{row.entity==='vessel'?<a href={'/erp/embarcacoes?view='+row.id}>Abrir ficha</a>:null}</small></li>)}</ol>:<p className="nt-helper">Nenhum vencimento registrado nesta janela.</p>}</section>
 </div>}
 <div className="nt-toolbar"><label className="nt-search"><Search size={16}/><input value={query} onChange={e=>setQuery(e.target.value)} placeholder="Buscar embarcação, piloto ou alerta..."/></label><select value={department} onChange={e=>setDepartment(e.target.value)} aria-label="Departamento"><option value="all">Todos os departamentos</option>{data.departments.map(d=><option value={d.id} key={d.id}>{d.name}</option>)}</select><select value={filter} onChange={e=>setFilter(e.target.value)} aria-label="Tipo de alerta"><option value="all">Todos os insights</option>{Object.entries(cat).map(([k,l])=><option value={k} key={k}>{l}</option>)}<option value="critical">Críticos</option><option value="warning">Atenção</option><option value="info">Dados a conferir</option></select></div>
 <section className="nt-insight-panel"><h2>Central de alertas <small>{alerts.length} exibidos de {counts.total??0}</small></h2><div className="nt-alerts">{alerts.map((a,i)=><article key={a.entity_id+a.code+i} className="nt-alert"><div className={'nt-alert-icon '+(a.severity==='critical'?'nt-danger':a.severity==='warning'?'nt-warning':'nt-muted')}>{a.category==='pilot'?<Users size={18}/>:a.category==='maintenance'?<Wrench size={18}/>:a.severity==='critical'?<ShieldAlert size={18}/>:<CalendarClock size={18}/>}</div><div><strong>{a.entity_name} · {a.label}</strong><small>{a.department} · {cat[a.category]}{a.due_date?' · '+date(a.due_date):''}</small><p>{a.detail}</p></div><span className={'nt-badge '+(a.severity==='critical'?'nt-danger':a.severity==='warning'?'nt-warning':'nt-muted')}>{severity[a.severity]}{a.days_left!==null?' · '+due(a.days_left):''}</span>{a.entity_type==='pilot'?<a className="nt-text-btn" href="#vencimentos">Ver vencimento</a>:<a className="nt-text-btn" href={'/erp/embarcacoes?view='+a.entity_id}>Ver ficha</a>}</article>)}</div>{!alerts.length&&<p className="nt-helper">Nenhum alerta encontrado no filtro atual. Isso não comprova regularidade documental.</p>}</section>
 </div>;
}
