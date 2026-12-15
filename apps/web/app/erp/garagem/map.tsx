'use client';
import {useState,useTransition} from 'react';
import {useRouter} from 'next/navigation';
import {Plus} from 'lucide-react';
import {nauticalAddBlock,nauticalAddSlip} from '../embarcacoes/actions';
import {GARAGE_LEVELS,fuelStop,heatLevel,slipPending} from '../../../lib/nautical-sheet.mjs';
import '../embarcacoes/nautica.css';
type Level={code:string;label:string};
type Slip={code:string;block:string;occupied:boolean;vessel_id:string|null;name:string|null;registration:string|null;owner_name:string|null;vessel_type:string|null;stage:string|null;fuel_percent:number|null;last_engine_turn:string|null;last_use:string|null;finance_pending:number;engine_due:boolean;expired:number;fuel_alert:boolean;trips:number;has_photo:boolean;version:number|null};
const stages:Record<string,string>={requested:'Solicitação',preparing:'Preparando',ready:'Pronta',navigating:'Navegando',ascent:'Subida',returned:'Retornada'};
function text(value:unknown){return typeof value==='string'?value:null;}
function whole(value:unknown){const n=typeof value==='number'?value:typeof value==='string'&&value.trim()?Number(value):NaN;return Number.isFinite(n)?Math.max(0,Math.trunc(n)):0;}
function flag(value:unknown){return value===true||value==='true';}
function levelOf(item:unknown):Level|null{
 if(typeof item==='string'&&/^[A-Z][A-Z0-9-]{0,24}$/.test(item)){const known=GARAGE_LEVELS.find(level=>level.code===item);return known||{code:item,label:/^[A-Z]$/.test(item)?'Bloco '+item:item};}
 if(!item||typeof item!=='object')return null;
 const row=item as {code?:unknown;label?:unknown};
 if(typeof row.code!=='string'||!/^[A-Z][A-Z0-9-]{0,24}$/.test(row.code))return null;
 const known=GARAGE_LEVELS.find(level=>level.code===row.code);
 return {code:row.code,label:typeof row.label==='string'&&row.label.trim()?row.label:known?.label||row.code};
}
export function slipsFrom(data:unknown){
 const row=data&&typeof data==='object'?data as {blocks?:unknown;slips?:unknown}:{};
 const parsed=Array.isArray(row.blocks)?row.blocks.flatMap(item=>{const level=levelOf(item);return level?[level]:[];}):[];
 const extras=parsed.filter(level=>!GARAGE_LEVELS.some(item=>item.code===level.code));
 const blocks=[...GARAGE_LEVELS.map(level=>parsed.find(item=>item.code===level.code)||level),...extras];
 const slips=Array.isArray(row.slips)?row.slips.flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const slip=item as Record<string,unknown>;
  const code=text(slip.code),block=text(slip.block);
  if(!code||!block)return [];
  return [{code,block,occupied:slip.occupied===true,vessel_id:text(slip.vessel_id),name:text(slip.name),registration:text(slip.registration),owner_name:text(slip.owner_name),vessel_type:text(slip.vessel_type),stage:text(slip.stage),fuel_percent:typeof slip.fuel_percent==='number'?slip.fuel_percent:null,last_engine_turn:text(slip.last_engine_turn),last_use:text(slip.last_use),finance_pending:whole(slip.finance_pending),engine_due:flag(slip.engine_due),expired:whole(slip.expired),fuel_alert:flag(slip.fuel_alert),trips:whole(slip.trips),has_photo:slip.has_photo===true,version:typeof slip.version==='number'?slip.version:null}];
 }):[];
 return {blocks,slips};
}
const when=(value:string|null)=>{if(!value)return 'Sem registro';const date=new Date(value);return Number.isNaN(date.getTime())?value:date.toLocaleString('pt-BR',{timeZone:'America/Fortaleza',day:'2-digit',month:'2-digit',hour:'2-digit',minute:'2-digit'});};
const fuelText=(percent:number|null)=>percent==null?'Não informado':fuelStop(percent).label+' · '+percent+'%';
const pendingOf=(slip:Slip)=>slipPending({finance:slip.finance_pending,expired:slip.expired,engine:slip.engine_due,fuel:slip.fuel_alert});
function byCode(a:Slip,b:Slip){return a.code.localeCompare(b.code,undefined,{numeric:true});}
function SlipCard({slip,heat}:{slip:Slip;heat:number}){
 const pending=pendingOf(slip);
 return <article className={'nt-slip nt-heat-'+heat} tabIndex={0}>
  <strong>{slip.name||'Vaga livre'}</strong>
  <small>{slip.code}{slip.vessel_type?' · '+slip.vessel_type:slip.occupied?' · Tipo não informado':''}</small>
  {slip.vessel_id?<dl>
   <div><dt>Gasolina</dt><dd>{fuelText(slip.fuel_percent)}</dd></div>
   <div><dt>Último giro motor</dt><dd>{when(slip.last_engine_turn)}</dd></div>
   <div><dt>Último uso</dt><dd>{when(slip.last_use)}</dd></div>
   <div><dt>Pendências</dt><dd>{pending}</dd></div>
  </dl>:<p>Vaga sem embarcação.</p>}
  {slip.vessel_id&&<div className="nt-slip-pop">
   {slip.has_photo?<img src={'/api/nautica/photo?id='+slip.vessel_id+'&v='+(slip.version??1)} alt={'Foto de '+(slip.name||slip.code)}/>:<p>Sem foto cadastrada</p>}
   <p>{slip.owner_name||'Proprietário não informado'}{slip.registration?' · '+slip.registration:''}</p>
   <p>{slip.stage?stages[slip.stage]||slip.stage:'Sem etapa'} · {slip.trips} saída(s) registrada(s)</p>
   <p>{pending==='Nenhuma'?'Sem pendência registrada':pending}</p>
   <a className="nt-secondary" href={'/erp/embarcacoes?view='+slip.vessel_id}>Gerenciar Embarcação</a>
   <a className="nt-primary" href={'/erp/embarcacoes?descida='+slip.vessel_id}>Solicitar Descida</a>
  </div>}
 </article>;
}
export function GarageMap({initial}:{initial:unknown}){
 const router=useRouter();
 const parsed=slipsFrom(initial);
 const [extra,setExtra]=useState<Level[]>([]);
 const blocks=[...parsed.blocks,...extra.filter(level=>!parsed.blocks.some(item=>item.code===level.code))];
 const [level,setLevel]=useState('A');
 const [panel,setPanel]=useState<'block'|'slip'|null>(null);
 const [blockName,setBlockName]=useState('');
 const [slipBlock,setSlipBlock]=useState('A');
 const [slipCode,setSlipCode]=useState('');
 const [note,setNote]=useState('');
 const [pending,start]=useTransition();
 const active=blocks.some(item=>item.code===level)?level:'A';
 const pair=active==='A'||active==='B';
 const hottest=parsed.slips.reduce((max,slip)=>slip.vessel_id?Math.max(max,slip.trips):max,0);
 const placed=parsed.slips.filter(slip=>slip.vessel_id);
 const most=placed.reduce((top,slip)=>!top||slip.trips>top.trips?slip:top,null as Slip|null);
 const least=placed.reduce((top,slip)=>!top||slip.trips<top.trips?slip:top,null as Slip|null);
 const pendingSlips=placed.filter(slip=>pendingOf(slip)!=='Nenhuma').length;
 const addBlock=()=>{const name=blockName.trim();if(name.length<1){setNote('Dê um nome ao bloco.');return;}start(async()=>{const result=await nauticalAddBlock(name);setNote(result.message);if(result.ok&&result.code){const label=/^[A-Z]$/.test(result.code)?'Bloco '+result.code:name;setExtra(old=>[...old,{code:result.code!,label}]);setLevel(result.code);setBlockName('');setPanel(null);router.refresh();}});};
 const addSlip=()=>{start(async()=>{const result=await nauticalAddSlip(slipBlock,slipCode);setNote(result.message);if(result.ok){setSlipCode('');setLevel(slipBlock);setPanel(null);router.refresh();}});};
 const column=(code:string)=>{const slips=parsed.slips.filter(slip=>slip.block===code).sort(byCode);const title=blocks.find(item=>item.code===code)?.label||code;return <div className={pair?'nt-ab-side':'nt-floor'}><h3>{title}</h3>{slips.length?<div className={pair?'nt-ab-col':'nt-floor-grid'}>{slips.map(slip=><SlipCard key={slip.code} slip={slip} heat={slip.vessel_id?heatLevel(slip.trips,hottest):0}/>)}</div>:<p className="nt-helper">Nenhuma vaga neste nível. Use Nova Vaga.</p>}</div>;};
 return <section className="nt-garage panel"><div className="nt-section-heading"><h2>Mapa da garagem</h2><div className="nt-berth-add"><button type="button" className="nt-secondary" onClick={()=>setPanel(panel==='block'?null:'block')}><Plus size={15}/> Novo Bloco</button><button type="button" className="nt-secondary" onClick={()=>setPanel(panel==='slip'?null:'slip')}><Plus size={15}/> Nova Vaga</button></div></div>
 {panel==='block'&&<form className="nt-garage-form" onSubmit={e=>{e.preventDefault();addBlock();}}><label>Nome do bloco<input aria-label="Nome do bloco" value={blockName} maxLength={40} placeholder="Ex.: Pátio norte" onChange={e=>setBlockName(e.target.value)}/></label><button className="nt-primary" type="submit" disabled={pending||blockName.trim().length<1}>Criar bloco</button></form>}
 {panel==='slip'&&<form className="nt-garage-form" onSubmit={e=>{e.preventDefault();addSlip();}}><label>Nível<select aria-label="Nível da vaga" value={slipBlock} onChange={e=>setSlipBlock(e.target.value)}>{blocks.map(item=><option key={item.code} value={item.code}>{item.label}</option>)}</select></label><label>Código<input aria-label="Código da vaga" value={slipCode} maxLength={17} placeholder={/^[A-Z]$/.test(slipBlock)?slipBlock+'1':'BOX-1'} onChange={e=>setSlipCode(e.target.value.toUpperCase().replace(/[^A-Z0-9-]/g,'').slice(0,17))}/></label><button className="nt-primary" type="submit" disabled={pending||!slipCode}>Criar vaga</button></form>}
 {note&&<p className="nt-helper">{note}</p>}
 <div className="nt-garage-layout"><div className="nt-garage-main"><div className="nt-level-bar" role="tablist" aria-label="Níveis da garagem">{blocks.map(item=><button key={item.code} type="button" role="tab" aria-pressed={active===item.code} onClick={()=>setLevel(item.code)}>{item.label}</button>)}</div>
 {pair?<div className="nt-ab-map">{column('A')}<div className="nt-ab-aisle" aria-hidden="true"/>{column('B')}</div>:column(active)}
 </div>
 <aside className="nt-garage-widget"><h3>Ocupação</h3><ul>{blocks.map(item=>{const rows=parsed.slips.filter(slip=>slip.block===item.code);const used=rows.filter(slip=>slip.occupied).length;const width=rows.length?Math.round(used/rows.length*100):0;return <li key={item.code}><span>{item.label}</span><b>{used}/{rows.length}</b><i><em style={{width:width+'%'}}/></i></li>;})}</ul>
 <h3>Mapa de calor</h3><div className="nt-heat-legend"><span>Menos usadas</span>{[0,1,2,3,4].map(step=><i key={step} className={'nt-heat-swatch nt-heat-'+step}/>)}<span>Mais usadas</span></div><p className="nt-helper">A cor compara as saídas registradas na marina. Vaga livre permanece neutra.</p>
 <h3>Insights</h3>{placed.length?<ul className="nt-garage-insights"><li><span>Mais usada</span><b>{most&&most.trips>0?most.name+' · '+most.trips+' saída(s)':'Nenhuma saída registrada'}</b></li><li><span>Menos usada</span><b>{least?least.name+' · '+least.trips+' saída(s)':'—'}</b></li><li><span>Com pendência</span><b>{pendingSlips}</b></li></ul>:<p className="nt-helper">Nenhuma embarcação nas vagas. Os insights aparecem quando houver uso registrado.</p>}</aside></div></section>;
}
