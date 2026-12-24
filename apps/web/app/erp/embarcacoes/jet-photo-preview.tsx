'use client';

import {useEffect, useState, useMemo, type MouseEvent} from 'react';
import {photoPaint, type PhotoPaint} from '../../../lib/jet-photo.mjs';
import {jetPaint, renderCraft} from '../garagem/models.mjs';

const parts = {hull:'Casco', panel:'Faixa', seat:'Banco', hood:'Capô'} as const;

async function sample(file:File) {
  if (file.size>15*1024*1024 || !['image/jpeg','image/png','image/webp'].includes(file.type)) return null;
  const bitmap=await createImageBitmap(file);
  try {
    const canvas=document.createElement('canvas');
    const scale=Math.min(1,192/Math.max(bitmap.width,bitmap.height));
    const w=canvas.width=Math.max(1,Math.round(bitmap.width*scale));
    const h=canvas.height=Math.max(1,Math.round(bitmap.height*scale));
    const ctx=canvas.getContext('2d');
    if (!ctx) return null;
    ctx.drawImage(bitmap,0,0,w,h);
    return photoPaint(ctx.getImageData(0,0,w,h).data,w,h);
  } finally { bitmap.close(); }
}

export function useJetPhoto(file:File|undefined) {
  const [result,setResult]=useState<{file:File;paint:PhotoPaint|null}>();
  useEffect(()=>{
    if (!file) { setResult(undefined); return; }
    let current=true;
    sample(file).catch(()=>null).then(paint=>{if(current)setResult({file,paint});});
    return ()=>{current=false;};
  },[file]);
  return {file,pending:!!file && result?.file!==file, paint:file===result?.file ? result?.paint : undefined};
}

export function JetPhotoPreview({file,paint,pending,documentColor,busy}:ReturnType<typeof useJetPhoto> & {documentColor:string;busy:boolean}) {
  if (pending) return <p role="status">Lendo as cores da foto principal…</p>;
  if (!file || paint===undefined) return null;
  return <PaintEditor file={file} key={JSON.stringify(paint)} paint={paint} documentColor={documentColor} busy={busy}/>;
}

function PaintEditor({file,paint,documentColor,busy}:{file:File;paint:PhotoPaint|null;documentColor:string;busy:boolean}) {
  const [manual,setManual]=useState<PhotoPaint|null>(null);
  const {hull,panel,seat,hood}=jetPaint(documentColor,manual??paint);
  const [part,setPart]=useState<keyof PhotoPaint>('hull');
  const [photo,setPhoto]=useState('');
  useEffect(()=>{
    if (!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>15*1024*1024) return;
    const url=URL.createObjectURL(file);
    setPhoto(url);
    return ()=>URL.revokeObjectURL(url);
  },[file]);
  function pick(event:MouseEvent<HTMLImageElement>) {
    if(busy)return;
    const image=event.currentTarget;
    const box=image.getBoundingClientRect();
    const x=Math.floor((event.clientX-box.left)*image.naturalWidth/box.width);
    const y=Math.floor((event.clientY-box.top)*image.naturalHeight/box.height);
    const canvas=document.createElement('canvas');
    canvas.width=canvas.height=1;
    const ctx=canvas.getContext('2d');
    if(!ctx || !image.naturalWidth)return;
    ctx.drawImage(image,x,y,1,1,0,0,1,1);
    const [red,green,blue,alpha]=ctx.getImageData(0,0,1,1).data;
    if(alpha<180)return;
    const color='#'+[red,green,blue].map(c=>c.toString(16).padStart(2,'0')).join('');
    setManual({hull,panel,seat,hood,[part]:color});
  }
  const art=useMemo(()=>renderCraft('jetski',{paint:{hull,panel,seat,hood}},640,260,'three'),[hull,panel,seat,hood]);
  return <section className="nt-jet-photo" aria-label="Cores do modelo 3D">
    <strong>Jet ski na garagem</strong>
    <p>{paint?'Cores estimadas pela primeira foto. Ajuste os tons se precisar.':'Não consegui separar as cores do fundo. Escolha os tons ou envie uma foto lateral com o jet centralizado.'}</p>
    <svg viewBox="0 0 640 260" role="img" aria-label="Prévia do jet ski em 3D">
      {art.paths.map((path,i)=><path key={i} d={path.d} fill={path.fill} opacity={path.opacity} stroke={path.fill} strokeWidth="1" strokeLinejoin="round"/>)}
    </svg>
    <div>{(Object.keys(parts) as (keyof PhotoPaint)[]).map(key=>
      <label key={key}>{parts[key]}<input type="color" disabled={busy} value={{hull,panel,seat,hood}[key]}
        onChange={event=>setManual({hull,panel,seat,hood,[key]:event.target.value})}/></label>)}</div>
    {photo&&<details>
      <summary>Capturar um tom direto da foto</summary>
      <label>Escolha a parte e toque na foto
        <select disabled={busy} value={part} onChange={e=>setPart(e.target.value as keyof PhotoPaint)}>
          {Object.entries(parts).map(([key,name])=><option key={key} value={key}>{name}</option>)}
        </select>
      </label>
      <img src={photo} onClick={pick} alt="Foto principal do jet ski para seleção de cor"/>
    </details>}
    {manual&&<button className="nt-text-btn" type="button" disabled={busy} onClick={()=>setManual(null)}>{paint?'Usar cores da foto':'Usar cor do documento'}</button>}
    {(manual||paint)&&<input type="hidden" name="jet_paint" value={JSON.stringify(manual??paint)}/>}
  </section>;
}

export function PhotoFields({jet,documentColor,busy}:{jet:boolean;documentColor:string;busy:boolean}) {
  const [file,setFile]=useState<File>();
  const preview=useJetPhoto(jet?file:undefined);
  return <>
    <label>Carregar foto<input type="file" name="photo" required disabled={busy} accept="image/jpeg,image/png,image/webp" onChange={e=>setFile(e.target.files?.[0])}/></label>
    <JetPhotoPreview {...preview} documentColor={documentColor} busy={busy}/>
    <button className="nt-secondary" type="submit" disabled={busy||preview.pending}>Atualizar foto</button>
  </>;
}
