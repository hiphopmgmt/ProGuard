'use client';
import Link from 'next/link';
import {useRouter} from 'next/navigation';
import {useMemo,useState,useRef} from 'react';
import {saveNoticeState} from './notification-actions';
import {Archive,ArrowUpRight,Bell,CalendarCheck,Check,CheckCheck,ChevronDown,Clock,Inbox,Package,ShieldCheck,Wallet,X} from 'lucide-react';
import type {LiveNotice} from './notification-data';
const icons={Reservas:CalendarCheck,Financeiro:Wallet,Operações:Package,Sistema:ShieldCheck};
type Flags=Record<string,{read?:boolean;archived?:boolean}>;
export function NotificationPanel({items,flags,setFlags,scan,available,onClose,onNavigate,persistent}:{persistent:boolean;items:LiveNotice[];flags:Flags;setFlags:React.Dispatch<React.SetStateAction<Flags>>;scan:string|null;available:boolean;onClose:()=>void;onNavigate:()=>void}){
 const router=useRouter();const [tab,setTab]=useState('Todas'),[category,setCategory]=useState('Todas'),[expanded,setExpanded]=useState(false);
 const rows=useMemo(()=>items.map(n=>({...n,...flags[n.id]})),[items,flags]);const unread=rows.filter(n=>!n.read&&!n.archived).length;
 const filtered=rows.filter(n=>(tab==='Arquivadas'?n.archived:!n.archived&&(tab!=='Não lidas'||!n.read))&&(category==='Todas'||n.category===category));
 const [saving,setSaving]=useState(false),[saveError,setSaveError]=useState(false);const busy=useRef(false);
 const update=async(keys:string[],change:{read?:boolean;archived?:boolean})=>{
  if(busy.current||!keys.length)return false;
  busy.current=true;setSaving(true);setSaveError(false);
  try{
   if(persistent&&!(await saveNoticeState(keys,change.read??null,change.archived??null))){setSaveError(true);return false;}
   setFlags(old=>{const next={...old};for(const id of keys)next[id]={...next[id],...change};return next});return true;
  }catch{setSaveError(true);return false;}finally{busy.current=false;setSaving(false);}
 };
 const stale=!scan||Date.now()-Date.parse(scan)>300000;
 return <div className={'erp-notification-center '+(expanded?'is-expanded':'')}>
 <div className="pg-notification-header"><div className="pg-notification-heading"><span className="pg-notification-emblem"><Bell size={19}/></span><div><h2>Notificações <span className="pg-unread-pill">{unread}</span></h2><p>Acompanhe os alertas da operação.</p></div></div><button className="erp-icon-button" aria-label="Fechar notificações" onClick={onClose}><X size={18}/></button></div>
 <div className="pg-notification-tabs" role="group" aria-label="Filtrar leitura">{['Todas','Não lidas','Arquivadas'].map(t=><button key={t} className={tab===t?'is-active':''} aria-pressed={tab===t} onClick={()=>setTab(t)}>{t}{t==='Não lidas'&&unread>0&&<span>{unread}</span>}</button>)}</div>
 <div className="pg-notification-toolbar"><label className="pg-notification-filter">Categoria<select value={category} onChange={e=>setCategory(e.target.value)} aria-label="Categoria">{['Todas','Reservas','Financeiro','Operações','Sistema'].map(c=><option key={c}>{c}</option>)}</select><ChevronDown size={14}/></label><button className="pg-notification-mark" disabled={!unread||saving} onClick={()=>void update(rows.filter(n=>!n.archived&&!n.read).map(n=>n.id),{read:true})}><CheckCheck size={16}/>Marcar todas como lidas</button></div>
 {saveError&&<div className="erp-notification-source" role="alert">Não foi possível salvar. Atualize a página e tente novamente.</div>}
 {saving&&<p role="status" className="erp-notification-source">Salvando preferências...</p>}
 {(!available||stale)&&<div className="erp-notification-source" role="status">{!available?'Monitoramento indisponível.':!scan?'Aguardando primeira varredura.':'Última varredura desatualizada.'} A ausência de avisos não garante normalidade.</div>}
 <div className="pg-notification-list">{!filtered.length?<div className="pg-notification-empty"><span><Inbox size={25}/></span><strong>Nenhuma notificação neste filtro</strong><p>{!available||stale?'Consulte a central de alertas para verificar a operação.':'Nenhum registro retornado para esta seleção.'}</p><button onClick={()=>{setTab('Todas');setCategory('Todas')}}>Ver todas</button></div>:['Hoje','Anteriores'].map(g=>{const ns=filtered.filter(n=>n.group===g);return ns.length>0&&<section key={g}><h3>{g}<span>{ns.length}</span></h3>{ns.map(n=>{const I=icons[n.category as keyof typeof icons]||Bell;return <article key={n.id} className={'pg-notification-item '+(!n.read&&!n.archived?'is-unread':'')}><Link href={n.href} className="pg-notification-content" onClick={async e=>{if(e.metaKey||e.ctrlKey||e.shiftKey||e.altKey)return;e.preventDefault();if(n.read||await update([n.id],{read:true})){onNavigate();router.push(n.href);}}}><span className={'pg-notification-type type-'+n.category.toLowerCase()}><I size={19} strokeWidth={1.8}/></span><span className="pg-notification-copy"><span className="pg-notification-meta">{n.category}{n.priority&&<span className="pg-notification-priority">Crítico</span>}</span><strong>{n.title}</strong><span className="pg-notification-description">{n.description}</span><span className="pg-notification-time"><Clock size={11}/>{n.time}</span></span>{!n.read&&!n.archived&&<i className="pg-notification-dot"/>}</Link><div className="pg-notification-item-actions">{!n.archived&&<button className="erp-icon-button" aria-label={(n.read?'Marcar como não lida: ':'Marcar como lida: ')+n.title} disabled={saving} onClick={()=>void update([n.id],{read:!n.read})}>{n.read?<Bell size={15}/>:<Check size={16}/>}</button>}<button className="erp-icon-button" aria-label={(n.archived?'Restaurar: ':'Arquivar: ')+n.title} disabled={saving} onClick={()=>void update([n.id],{archived:!n.archived,read:n.read})}><Archive size={15}/></button></div></article>})}</section>})}</div>
 <div className="pg-notification-footer"><span>{persistent?'Leitura e arquivo pessoais, salvos no ERP':'Leitura e arquivo somente nesta sessão'} · não resolvem alertas</span><button onClick={()=>setExpanded(x=>!x)}>{expanded?'Reduzir':'Expandir'}<ArrowUpRight size={14}/></button></div><div className="pg-notification-footer-link"><Link href="/erp/automacoes" onClick={onNavigate}>Abrir central de atividades<ArrowUpRight size={15}/></Link></div><div className="pg-notification-footer-link"><Link href="/erp/autonomia-mary" onClick={onNavigate}>Entregas e regras de notificação<ArrowUpRight size={15}/></Link></div></div>;
}
