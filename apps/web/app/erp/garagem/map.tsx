'use client';
import {useState,useTransition} from 'react';
import {useRouter} from 'next/navigation';
import {Plus} from 'lucide-react';
import {nauticalAddBlock} from '../embarcacoes/actions';
import {heatLevel} from '../../../lib/nautical-sheet.mjs';
import '../embarcacoes/nautica.css';
type Slip={code:string;block:string;occupied:boolean;vessel_id:string|null;name:string|null;registration:string|null;owner_name:string|null;stage:string|null;fuel_percent:number|null;trips:number;has_photo:boolean;version:number|null};
const stages:Record<string,string>={requested:'Solicitação',preparing:'Preparando',ready:'Pronta',navigating:'Navegando',ascent:'Subida',returned:'Retornada'};
function text(value:unknown){return typeof value==='string'?value:null;}
export function slipsFrom(data:unknown){
 if(!data||typeof data!=='object')return {blocks:['A','B','C','D','E'],slips:[] as Slip[]};
 const row=data as {blocks?:unknown;slips?:unknown};
 const blocks=Array.isArray(row.blocks)?row.blocks.filter((item):item is string=>typeof item==='string'&&/^[A-Z]$/.test(item)):['A','B','C','D','E'];
 const slips=Array.isArray(row.slips)?row.slips.flatMap(item=>{
  if(!item||typeof item!=='object')return [];
  const slip=item as Record<string,unknown>;
  const code=text(slip.code),block=text(slip.block);
  if(!code||!block)return [];
  const trips=typeof slip.trips==='number'&&Number.isFinite(slip.trips)?Math.max(0,Math.trunc(slip.trips)):typeof slip.trips==='string'&&Number.isFinite(Number(slip.trips))?Math.max(0,Math.trunc(Number(slip.trips))):0;
  return [{code,block,occupied:slip.occupied===true,vessel_id:text(slip.vessel_id),name:text(slip.name),registration:text(slip.registration),owner_name:text(slip.owner_name),stage:text(slip.stage),fuel_percent:typeof slip.fuel_percent==='number'?slip.fuel_percent:null,trips,has_photo:slip.has_photo===true,version:typeof slip.version==='number'?slip.version:null}];
 }):[];
 return {blocks:blocks.length?blocks:['A','B','C','D','E'],slips};
}
export function GarageMap({initial}:{initial:unknown}){
 const router=useRouter();
 const parsed=slipsFrom(initial);
 const [extra,setExtra]=useState<string[]>([]);
 const blocks=[...new Set([...parsed.blocks,...extra])].sort();
 const [letter,setLetter]=useState('');
 const [note,setNote]=useState('');
 const [pending,start]=useTransition();
 const add=()=>{const code=letter.trim().toUpperCase();if(!/^[A-Z]$/.test(code)){setNote('Use uma letra para o bloco.');return;}start(async()=>{const result=await nauticalAddBlock(code);setNote(result.message);if(result.ok&&result.code){setExtra(old=>[...old,result.code!]);setLetter('');router.refresh();}});};
 const hottest=parsed.slips.reduce((max,slip)=>slip.vessel_id?Math.max(max,slip.trips):max,0);
 return <section className="nt-garage panel"><div className="nt-section-heading"><h2>Vagas da marina</h2><form className="nt-berth-add" onSubmit={e=>{e.preventDefault();add();}}><input aria-label="Novo bloco" value={letter} maxLength={1} placeholder="F" onChange={e=>setLetter(e.target.value.toUpperCase().replace(/[^A-Z]/g,''))}/><button className="nt-secondary" type="submit" disabled={pending||!letter}><Plus size={15}/> Adicionar bloco</button></form></div><div className="nt-heat-legend" aria-label="Mapa de calor de uso"><span>Menos usadas</span>{[0,1,2,3,4].map(level=><i key={level} className={'nt-heat-swatch nt-heat-'+level}/>)}<span>Mais usadas</span><span>Vaga livre permanece neutra. A cor compara as saídas registradas nesta marina.</span></div>{note&&<p className="nt-helper">{note}</p>}<div className="nt-berth-board">{blocks.map(block=>{const slips=parsed.slips.filter(slip=>slip.block===block).sort((a,b)=>a.code.localeCompare(b.code,undefined,{numeric:true}));return <div className="nt-berth-col" key={block}><h3>Bloco {block}</h3>{slips.map(slip=>{const heat=slip.vessel_id?heatLevel(slip.trips,hottest):0;return <article className={'nt-berth-card nt-heat-'+heat} key={slip.code} tabIndex={0}><strong>{slip.name||(slip.occupied?'Ocupada':'Vaga livre')}</strong><span>{slip.code}{slip.registration?' · '+slip.registration:''}{slip.vessel_id?' · '+slip.trips+' saída(s)':''}</span>{slip.vessel_id&&<div className="nt-berth-pop">{slip.has_photo?<img src={'/api/nautica/photo?id='+slip.vessel_id+'&v='+(slip.version??1)} alt={'Foto de '+(slip.name||slip.code)}/>:<p>Sem foto cadastrada</p>}<p>{slip.owner_name||'Proprietário não informado'}{slip.stage?' · '+(stages[slip.stage]||slip.stage):''}{slip.fuel_percent!=null?' · combustível '+slip.fuel_percent+'%':''} · {slip.trips} saída(s) registrada(s)</p><a className="nt-secondary" href={'/erp/embarcacoes?view='+slip.vessel_id}>Gerenciar Embarcação</a><a className="nt-primary" href={'/erp/embarcacoes?descida='+slip.vessel_id}>Solicitar Descida</a></div>}</article>;})}{!slips.length&&<p className="nt-helper">Nenhuma vaga vinculada.</p>}</div>;})}</div></section>;
}
