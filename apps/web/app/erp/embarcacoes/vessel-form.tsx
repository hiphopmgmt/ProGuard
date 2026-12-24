'use client';
import {useState,useId} from 'react';
import {Fuel,Search} from 'lucide-react';
import {vesselTypes,manufacturers,models} from '../../../lib/nautical-document.mjs';
import {FUEL_STOPS,fuelStop,inspectBytes} from '../../../lib/nautical-sheet.mjs';
import {nauticalForm,nauticalStoreFile} from './actions';
export {vesselTypes,manufacturers,models};
const thisYear=()=>new Date().getFullYear();
export function yearOptions(current?:string|number){
 const years:string[]=[];
 for(let y=thisYear()+1;y>=1970;y--)years.push(String(y));
 const extra=String(current??'');
 if(/^\d{4}$/.test(extra)&&!years.includes(extra))years.unshift(extra);
 return years;
}
const sortNames=new Intl.Collator('pt-BR',{sensitivity:'base',numeric:true});
const searchKey=(s:string)=>s.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase().replace(/[^a-z0-9]/g,'');
type CatalogProps={label:string;name:string;options:string[];value:string;onChange:(value:string)=>void;disabled?:boolean};
function SearchCatalog({label,name,options,value,onChange,disabled}:CatalogProps){
 const id=useId();
 const [open,setOpen]=useState(false);
 const [filter,setFilter]=useState('');
 const [active,setActive]=useState(-1);
 const list=[...new Set(options)].sort(sortNames.compare).filter(item=>searchKey(item).includes(searchKey(filter)));
 const choose=(item:string)=>{onChange(item);setFilter('');setOpen(false);setActive(-1);};
 const move=(index:number)=>{
  setActive(index);
  requestAnimationFrame(()=>document.getElementById(id+'-'+index)?.scrollIntoView({block:'nearest'}));
 };
 return <div className="nt-catalog">
  <label htmlFor={id}>{label}</label>
  <div className="nt-catalog-entry"><Search size={16} aria-hidden/>
   <input id={id} name={name} role="combobox" aria-autocomplete="list" aria-expanded={open} aria-controls={id+'-options'}
    aria-activedescendant={open&&active>=0?id+'-'+active:undefined}
    value={value} disabled={disabled} maxLength={160} autoComplete="off" placeholder={'Buscar '+label.toLowerCase()}
    onFocus={e=>{setFilter('');setOpen(true);setActive(-1);e.currentTarget.select();}}
    onClick={()=>setOpen(true)} onBlur={()=>setOpen(false)}
    onChange={e=>{onChange(e.target.value);setFilter(e.target.value);setOpen(true);setActive(-1);}}
    onKeyDown={e=>{
     if(e.key==='Escape'&&open){e.preventDefault();e.stopPropagation();setOpen(false);return;}
     if(e.key==='ArrowDown'||e.key==='ArrowUp'){
      e.preventDefault();setOpen(true);
      if(list.length)move(e.key==='ArrowDown'?(active+1)%list.length:active<=0?list.length-1:active-1);
     }
     if(e.key==='Enter'&&open){e.preventDefault();choose(list[active]??(list.length===1?list[0]:value));}
    }}/>
  </div>
  {open&&<div id={id+'-options'} role="listbox" aria-label={label} className="nt-catalog-list">
   {list.map((item,i)=><div id={id+'-'+i} role="option" key={item} aria-selected={value===item} data-active={i===active}
    onMouseDown={e=>e.preventDefault()} onClick={()=>choose(item)}>{item}</div>)}
   {!list.length&&<small>O valor digitado será usado.</small>}
  </div>}
 </div>;
}
export function CatalogField(props:CatalogProps){
 return ['tech:manufacturer','tech:model'].includes(props.name)?<SearchCatalog {...props}/>:<SimpleCatalog {...props}/>;
}
function SimpleCatalog({label,name,options,value,onChange,disabled}:{label:string;name:string;options:string[];value:string;onChange:(value:string)=>void;disabled?:boolean}){
 const [custom,setCustom]=useState(value!==''&&!options.includes(value));
 const other=!options.includes(value)&&(custom||value!=='');
 return <label>{label}<select disabled={disabled} value={other?'__other':value} onChange={e=>{const next=e.target.value;if(next==='__other'){setCustom(true);onChange('');}else{setCustom(false);onChange(next);}}}><option value="">Não informado</option>{options.map(o=><option key={o} value={o}>{o}</option>)}<option value="__other">Outro</option></select>{other&&<input value={value} maxLength={160} placeholder="Informe o valor" disabled={disabled} onChange={e=>onChange(e.target.value)}/>}<input type="hidden" name={name} value={value}/></label>;
}
export function CatalogInput({label,name,options,initial}:{label:string;name:string;options:string[];initial:string}){
 const [value,setValue]=useState(initial);
 return <CatalogField label={label} name={name} options={options} value={value} onChange={setValue}/>;
}
export function FuelSlider({initial,onValue,onRequest}:{initial?:number|null;onValue?:(value:string)=>void;onRequest?:()=>Promise<boolean>|boolean}){
 const known=initial!=null;
 const [touched,setTouched]=useState(known);
 const [value,setValue]=useState(known?snap(initial):0);
 const [asked,setAsked]=useState(false);
 const [asking,setAsking]=useState(false);
 const current=fuelStop(value);
 const choose=(next:number)=>{const snapped=snap(next);setTouched(true);setValue(snapped);onValue?.(String(snapped));};
 return <div className="nt-fuel"><div className="nt-fuel-head"><span>Nível de gasolina</span><button type="button" className="nt-secondary" disabled={asking||asked} onClick={async()=>{setAsking(true);try{const ok=onRequest?await onRequest():true;if(ok!==false)setAsked(true);}finally{setAsking(false);}}}><Fuel size={15} aria-hidden/>{asked?'Abastecimento solicitado':'Solicitar abastecimento'}</button></div><input type="range" min={0} max={100} step={25} value={value} aria-valuemin={0} aria-valuemax={100} aria-valuenow={touched?value:undefined} aria-valuetext={touched?current.label+' ('+current.mark+')':'Não informado'} onChange={e=>choose(Number(e.target.value))}/><div className="nt-fuel-marks">{FUEL_STOPS.map(stop=><button type="button" key={stop.value} onClick={()=>choose(stop.value)}><span>{stop.mark}</span><small>{stop.label}</small></button>)}</div><span>{touched?current.label+' · '+current.mark:'Não informado'}</span><input type="hidden" name="fuel_percent" value={touched?String(value):''}/>{asked&&<input type="hidden" name="tech:fuel_request" value="Solicitado"/>}</div>;
}
function snap(value:number){return fuelStop(value).value;}
export function DepartmentChecks({departments,selected,onChange,disabled}:{departments:{id:string;name:string}[];selected:string[];onChange:(ids:string[])=>void;disabled?:boolean}){
 const primary=selected[0]??'';
 const toggle=(id:string,on:boolean)=>{
  if(!on&&selected.length===1)return;
  const next=on?[...selected,id]:selected.filter(item=>item!==id);
  onChange(next.length?next:selected);
 };
 return <fieldset className="nt-dept-list" disabled={disabled}><legend>Departamentos</legend><p>O primeiro marcado é o departamento principal e recebe o proprietário no CRM.</p><div className="nt-dept-options">{departments.map(d=><label className="nt-dept-option" key={d.id}><input type="checkbox" checked={selected.includes(d.id)} onChange={e=>toggle(d.id,e.target.checked)}/><span>{d.name}{d.id===primary&&<small> · principal</small>}</span></label>)}</div><input type="hidden" name="department_id" value={primary}/>{selected.map(id=><input key={id} type="hidden" name="department_ids" value={id}/>)}</fieldset>;
}
export async function compressImage(file:File,maxEdge:number,maxBytes:number){
 const img=await createImageBitmap(file);
 try{
  const scale=Math.min(1,maxEdge/Math.max(img.width,img.height));
  const canvas=document.createElement('canvas');
  canvas.width=Math.max(1,Math.round(img.width*scale));canvas.height=Math.max(1,Math.round(img.height*scale));
  const ctx=canvas.getContext('2d');if(!ctx)throw Error('Imagem indisponível');
  ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(img,0,0,canvas.width,canvas.height);
  let blob:Blob|null=null;
  for(const quality of [.82,.65,.45,.3]){blob=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/jpeg',quality));if(blob&&blob.size<=maxBytes)break;}
  if(!blob||blob.size>maxBytes||blob.size<16)throw Error('Imagem grande demais');
  return new File([blob],'embarcacao.jpg',{type:'image/jpeg'});
 }finally{img.close();}
}
function safeName(name:string){const clean=name.replace(/[\u0000-\u001f\u007f]/g,'').trim().slice(0,120);return clean||'documento';}
function encode(bytes:Uint8Array){let binary='';for(let i=0;i<bytes.length;i+=0x8000)binary+=String.fromCharCode(...bytes.subarray(i,i+0x8000));return btoa(binary);}
async function storePrepared(vessel:string,kind:'document'|'photo',name:string,mime:'image/jpeg'|'image/png'|'application/pdf',bytes:Uint8Array){
 if(bytes.length>620000)return {ok:false,message:'O arquivo passou de 620 KB e não foi anexado.'};
 return nauticalStoreFile({vessel_id:vessel,kind,name:safeName(name),mime,base64:encode(bytes)});
}
async function accepted(file:File){const scan=inspectBytes(new Uint8Array(await file.arrayBuffer()));return scan.ok?scan:{ok:false as const,message:scan.message};}
export async function uploadVesselFiles(vessel:string,version:number,photos:File[],documents:File[],paint='',onProgress?:(key:string,percent:number)=>void){
 const problems:string[]=[];
 const images=photos.filter(file=>file.size>0);
 const docs=documents.filter(file=>file.size>0);
 const fileKey=(file:File)=>file.name+':'+file.size;
 if(images.length+docs.length>7)problems.push('Envie no máximo 6 fotos e documentos além da foto principal.');
 if(images[0]){
  try{
   onProgress?.(fileKey(images[0]),12);
   const scan=await accepted(images[0]);
   if(!scan.ok)problems.push(scan.message);
   else{
   onProgress?.(fileKey(images[0]),45);
   const jpeg=await compressImage(images[0],960,350000);
   const form=new FormData();form.set('operation','photo');form.set('vessel_id',vessel);form.set('version',String(version));form.set('key',crypto.randomUUID());form.set('photo',jpeg);if(paint)form.set('jet_paint',paint);
   const saved=await nauticalForm(form);if(!saved.ok)problems.push(saved.message);else onProgress?.(fileKey(images[0]),100);
   }
  }catch{problems.push('A foto principal não foi salva.');}
 }
 let stored=0;
 for(const file of images.slice(1,6)){
  if(stored>=6)break;
  try{onProgress?.(fileKey(file),12);const scan=await accepted(file);if(!scan.ok){problems.push(scan.message);continue;}onProgress?.(fileKey(file),45);const jpeg=await compressImage(file,1600,620000);const saved=await storePrepared(vessel,'photo',file.name.replace(/\.\w+$/,'')+'.jpg','image/jpeg',new Uint8Array(await jpeg.arrayBuffer()));if(!saved.ok)problems.push(saved.message);else{stored++;onProgress?.(fileKey(file),100);}}
  catch{problems.push('Uma foto extra não foi anexada.');}
 }
 for(const file of docs.slice(0,6)){
  if(stored>=6){problems.push('Esta embarcação já tem o máximo de 6 arquivos.');break;}
  const pdf=file.type==='application/pdf'||file.name.toLowerCase().endsWith('.pdf');
  try{
   onProgress?.(fileKey(file),12);
   if(pdf){
    if(file.size>620000){problems.push('O PDF passou de 620 KB e não foi anexado.');continue;}
    const bytes=new Uint8Array(await file.arrayBuffer());
    const scan=inspectBytes(bytes);if(!scan.ok){problems.push(scan.message);continue;}
    onProgress?.(fileKey(file),70);
    const saved=await storePrepared(vessel,'document',file.name,'application/pdf',bytes);if(!saved.ok)problems.push(saved.message);else{stored++;onProgress?.(fileKey(file),100);}
   }else{
    const scan=await accepted(file);if(!scan.ok){problems.push(scan.message);continue;}
    onProgress?.(fileKey(file),45);
    const jpeg=await compressImage(file,1600,620000);
    const saved=await storePrepared(vessel,'document',file.name.replace(/\.\w+$/,'')+'.jpg','image/jpeg',new Uint8Array(await jpeg.arrayBuffer()));
    if(!saved.ok)problems.push(saved.message);else{stored++;onProgress?.(fileKey(file),100);}
   }
  }catch{problems.push('Um documento não foi anexado.');}
 }
 if(!problems.length)return {ok:true,message:stored||images.length?'Embarcação cadastrada e arquivos anexados.':'Embarcação cadastrada.'};
 return {ok:false,message:'A embarcação foi cadastrada. '+problems[0]};
}
