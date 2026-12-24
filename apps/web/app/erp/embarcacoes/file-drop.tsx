'use client';
import {useEffect,useRef,useState} from 'react';
import {LoaderCircle,X} from 'lucide-react';
import {inspectBytes} from '../../../lib/nautical-sheet.mjs';
type Item={file:File;note:string};
const DB='proguard-nautical-files';
function database(){return new Promise<IDBDatabase>((resolve,reject)=>{const req=indexedDB.open(DB,1);req.onupgradeneeded=()=>req.result.createObjectStore('files');req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error);});}
async function readDraft(kind:string){
 try{
  const db=await database();
  const saved=await new Promise<unknown>((resolve,reject)=>{const req=db.transaction('files').objectStore('files').get(kind);req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error);});
  db.close();
  if(!Array.isArray(saved))return [];
  return saved.flatMap(item=>{
   if(!item||typeof item!=='object')return [];
   const row=item as {name?:string;type?:string;lastModified?:number;buffer?:ArrayBuffer};
   if(typeof row.name!=='string'||!(row.buffer instanceof ArrayBuffer))return [];
   return [new File([row.buffer],row.name,{type:row.type||'',lastModified:row.lastModified})];
  });
 }catch{return [];}
}
async function writeDraft(kind:string,files:File[]){
 try{
  const db=await database();
  const rows=await Promise.all(files.map(async file=>({name:file.name,type:file.type,lastModified:file.lastModified,buffer:await file.arrayBuffer()})));
  await new Promise<void>((resolve,reject)=>{const req=db.transaction('files','readwrite').objectStore('files').put(rows,kind);req.onsuccess=()=>resolve();req.onerror=()=>reject(req.error);});
  db.close();
 }catch{/* private mode can refuse storage */}
}
export async function clearFileDraft(){
 try{const db=await database();await new Promise<void>((resolve,reject)=>{const req=db.transaction('files','readwrite').objectStore('files').clear();req.onsuccess=()=>resolve();req.onerror=()=>reject(req.error);});db.close();}catch{/* ignore */}
}
export function FileDrop({kind,title,hint,accept,disabled,reset,saved,progress,onChange,onRead}:{kind:'documents'|'photos';title:string;hint:string;accept:string;disabled?:boolean;reset:number;saved:boolean;progress:Record<string,number>;onChange:(files:File[])=>void;onRead?:(files:File[])=>void}){
 const [items,setItems]=useState<Item[]>([]);
 const [over,setOver]=useState(false);
 const [note,setNote]=useState('');
 const [checking,setChecking]=useState(false);
 const change=useRef(onChange);
 const reader=useRef(onRead);
 reader.current=onRead;
 const loaded=useRef(false);
 const resetRef=useRef(reset);
 change.current=onChange;
 resetRef.current=reset;
 useEffect(()=>{let live=true;void readDraft(kind).then(files=>{if(!live)return;loaded.current=true;if(resetRef.current!==0||!files.length)return;const next=files.map(file=>({file,note:'Rascunho deste aparelho'}));setItems(next);change.current(files);reader.current?.(files);});return()=>{live=false;};},[kind]);
 useEffect(()=>{if(loaded.current)void writeDraft(kind,items.map(item=>item.file));},[items,kind]);
 useEffect(()=>{if(!loaded.current||reset===0)return;setItems([]);change.current([]);void writeDraft(kind,[]);},[reset,kind]);
 useEffect(()=>{if(saved)void writeDraft(kind,[]);},[saved,kind]);
 const publish=(next:Item[])=>{const kept=next.slice(0,6);setItems(kept);const files=kept.map(item=>item.file);change.current(files);onRead?.(files);};
 const add=async(list:File[])=>{
  const next=[...items];
  let rejected='';
  setChecking(true);
  try{
  for(const file of list){
   if(file.size<=0||file.size>10*1024*1024){rejected='Use arquivos de até 10 MB.';continue;}
   const scan=inspectBytes(new Uint8Array(await file.arrayBuffer()));
   if(!scan.ok){rejected=scan.message;continue;}
   if(next.some(item=>item.file.name===file.name&&item.file.size===file.size))continue;
   if(next.length>=6){rejected='Envie até seis arquivos por vez.';break;}
   const heavy=scan.kind==='pdf'&&file.size>620000;
   next.push({file,note:heavy?'Verificado. O PDF passa de 620 KB: os campos são lidos, o anexo não.':'Verificado'});

  }
  publish(next);
  setNote(rejected);
  }finally{
   await new Promise(resolve=>setTimeout(resolve,450));
   setChecking(false);
  }
 };
 return <div className={'nt-drop'+(over?' over':'')} onDragOver={e=>{e.preventDefault();if(!disabled)setOver(true);}} onDragLeave={()=>setOver(false)} onDrop={e=>{e.preventDefault();setOver(false);if(!disabled)void add([...e.dataTransfer.files]);}}>
  <label className="nt-drop-hit"><span>{title}</span><small>{hint}</small><input type="file" accept={accept} multiple disabled={disabled} onChange={e=>{const files=[...(e.target.files??[])];e.target.value='';if(files.length)void add(files);}}/></label>
  {checking&&<p className="nt-drop-load" role="status"><LoaderCircle className="nt-spin" size={16}/> Conferindo {title.toLowerCase()}…</p>}
  {!!items.length&&<ul className="nt-drop-list">{items.map(item=>{const key=item.file.name+':'+item.file.size;const percent=progress[key]??0;return <li key={key}><strong>{item.file.name}</strong><button type="button" className="nt-icon" disabled={disabled} aria-label={'Remover '+item.file.name} onClick={()=>publish(items.filter(other=>other!==item))}><X size={14}/></button><small>{percent>0&&percent<100?<LoaderCircle className="nt-spin" size={12}/>:null}{item.note}{percent?` · ${percent}%`:''}</small>{percent>0&&<div className="nt-drop-bar"><span style={{width:percent+'%'}}/></div>}</li>;})}</ul>}
  {note&&<p className="nt-form-error" role="alert">{note}</p>}
 </div>;
}
