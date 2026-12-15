'use client';
import {useState} from 'react';
import {vesselTypes,manufacturers,models} from '../../../lib/nautical-document.mjs';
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
export function CatalogField({label,name,options,value,onChange,disabled}:{label:string;name:string;options:string[];value:string;onChange:(value:string)=>void;disabled?:boolean}){
 const [custom,setCustom]=useState(value!==''&&!options.includes(value));
 const other=!options.includes(value)&&(custom||value!=='');
 return <label>{label}<select disabled={disabled} value={other?'__other':value} onChange={e=>{const next=e.target.value;if(next==='__other'){setCustom(true);onChange('');}else{setCustom(false);onChange(next);}}}><option value="">Não informado</option>{options.map(o=><option key={o} value={o}>{o}</option>)}<option value="__other">Outro</option></select>{other&&<input value={value} maxLength={160} placeholder="Informe o valor" disabled={disabled} onChange={e=>onChange(e.target.value)}/>}<input type="hidden" name={name} value={value}/></label>;
}
export function CatalogInput({label,name,options,initial}:{label:string;name:string;options:string[];initial:string}){
 const [value,setValue]=useState(initial);
 return <CatalogField label={label} name={name} options={options} value={value} onChange={setValue}/>;
}
export function FuelSlider({initial,onValue}:{initial?:number|null;onValue?:(value:string)=>void}){
 const known=initial!=null;
 const [touched,setTouched]=useState(known);
 const [value,setValue]=useState(known?initial:0);
 return <label className="nt-fuel">Nível de gasolina<input type="range" min={0} max={100} step={1} value={value} aria-valuemin={0} aria-valuemax={100} aria-valuenow={touched?value:undefined} aria-valuetext={touched?value+'%':'Não informado'} onChange={e=>{const next=Number(e.target.value);setTouched(true);setValue(next);onValue?.(String(next));}}/><span>{touched?value+'%':'Não informado'}</span><input type="hidden" name="fuel_percent" value={touched?String(value):''}/></label>;
}
export function DepartmentChecks({departments,selected,onChange,disabled}:{departments:{id:string;name:string}[];selected:string[];onChange:(ids:string[])=>void;disabled?:boolean}){
 const primary=selected[0]??'';
 const toggle=(id:string,on:boolean)=>{
  if(!on&&selected.length===1)return;
  const next=on?[...selected,id]:selected.filter(item=>item!==id);
  onChange(next.length?next:selected);
 };
 return <fieldset className="nt-dept-list" disabled={disabled}><legend>Departamentos</legend><p>O primeiro marcado é o departamento principal e recebe o proprietário no CRM.</p>{departments.map(d=><label className="nt-check" key={d.id}><input type="checkbox" checked={selected.includes(d.id)} onChange={e=>toggle(d.id,e.target.checked)}/>{d.name}{d.id===primary?' · principal':''}</label>)}<input type="hidden" name="department_id" value={primary}/>{selected.map(id=><input key={id} type="hidden" name="department_ids" value={id}/>)}</fieldset>;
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
export async function uploadVesselFiles(vessel:string,version:number,photos:File[],documents:File[]){
 const problems:string[]=[];
 const images=photos.filter(file=>file.size>0);
 const docs=documents.filter(file=>file.size>0);
 if(images.length+docs.length>7)problems.push('Envie no máximo 6 fotos e documentos além da foto principal.');
 if(images[0]){
  try{
   const jpeg=await compressImage(images[0],960,350000);
   const form=new FormData();form.set('operation','photo');form.set('vessel_id',vessel);form.set('version',String(version));form.set('key',crypto.randomUUID());form.set('photo',jpeg);
   const saved=await nauticalForm(form);if(!saved.ok)problems.push(saved.message);
  }catch{problems.push('A foto principal não foi salva.');}
 }
 let stored=0;
 for(const file of images.slice(1,6)){
  if(stored>=6)break;
  try{const jpeg=await compressImage(file,1600,620000);const saved=await storePrepared(vessel,'photo',file.name.replace(/\.\w+$/,'')+'.jpg','image/jpeg',new Uint8Array(await jpeg.arrayBuffer()));if(!saved.ok)problems.push(saved.message);else stored++;}
  catch{problems.push('Uma foto extra não foi anexada.');}
 }
 for(const file of docs.slice(0,6)){
  if(stored>=6){problems.push('Esta embarcação já tem o máximo de 6 arquivos.');break;}
  const pdf=file.type==='application/pdf'||file.name.toLowerCase().endsWith('.pdf');
  try{
   if(pdf){
    if(file.size>620000){problems.push('O PDF passou de 620 KB e não foi anexado.');continue;}
    const bytes=new Uint8Array(await file.arrayBuffer());
    if(bytes.length<5||String.fromCharCode(...bytes.slice(0,5))!=='%PDF-'){problems.push('O arquivo não é um PDF válido.');continue;}
    const saved=await storePrepared(vessel,'document',file.name,'application/pdf',bytes);if(!saved.ok)problems.push(saved.message);else stored++;
   }else{
    const jpeg=await compressImage(file,1600,620000);
    const saved=await storePrepared(vessel,'document',file.name.replace(/\.\w+$/,'')+'.jpg','image/jpeg',new Uint8Array(await jpeg.arrayBuffer()));
    if(!saved.ok)problems.push(saved.message);else stored++;
   }
  }catch{problems.push('Um documento não foi anexado.');}
 }
 if(!problems.length)return {ok:true,message:stored||images.length?'Embarcação cadastrada e arquivos anexados.':'Embarcação cadastrada.'};
 return {ok:false,message:'A embarcação foi cadastrada. '+problems[0]};
}
