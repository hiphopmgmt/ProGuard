'use client';

import {useState} from 'react';
import {launchPaint,jetOverride,type JetOverride} from './models.mjs';
import {LaunchPreview} from './launch-art';

const prefix='pg-launch-paint:';
const swatches=[
  ['Marinho','#10365e'],['Oceano','#007e91'],['Azul','#1967c2'],['Gelo','#ecf1f5'],
  ['Areia','#d2b790'],['Vermelho','#b51e36'],['Grafite','#404855'],['Preto','#10141a'],
];
export function readLaunchPaints(){
  const values:Record<string,JetOverride>={};
  try{
    for(let i=0;i<localStorage.length;i++){
      const key=localStorage.key(i);
      if(!key?.startsWith(prefix))continue;
      try{
        const paint=jetOverride(JSON.parse(localStorage.getItem(key)||'null'));
        if(paint?.hull)values['launch:'+key.slice(prefix.length)]=paint;
      }catch{continue;}
    }
  }catch{/* Storage may be unavailable in private mode. */}
  return values;
}
type Props={vesselId:string;hullColor:string|null;initial?:JetOverride;onChange:(id:string,paint:JetOverride|null)=>void};
export function LaunchPaintStudio({vesselId,hullColor,initial,onChange}:Props){
  const [view,setView]=useState<'three'|'side'>('three');
  const [colors,setColors]=useState(()=>launchPaint(hullColor,initial));
  const [dual,setDual]=useState(colors.hull!==colors.panel);
  const [status,setStatus]=useState('');
  const paint={hull:colors.hull,panel:dual?colors.panel:colors.hull};
  const fields=dual?(['hull','panel'] as const):(['hull'] as const);
  function save(next:typeof paint|null){
    if(!next){
      const base=launchPaint(hullColor);
      setColors(base);setDual(base.hull!==base.panel);
    }
    onChange('launch:'+vesselId,next);
    try{
      if(next)localStorage.setItem(prefix+vesselId,JSON.stringify(next));
      else localStorage.removeItem(prefix+vesselId);
      setStatus(next?'Pintura salva neste navegador.':'Cores do cadastro restauradas.');
    }catch{setStatus('Pintura aplicada apenas nesta sessão.');}
  }
  return <section className="gd-launch" aria-label="Pintura da lancha">
    <div className="gd-launch-head"><strong>Pintura lateral</strong>
      <div className="gd-launch-segment">
        <button type="button" aria-pressed={view==='three'} onClick={()=>setView('three')}>Perspectiva</button>
        <button type="button" aria-pressed={view==='side'} onClick={()=>setView('side')}>Lateral</button>
      </div>
    </div>
    <LaunchPreview view={view} {...paint}/>
    <div className="gd-launch-segment">
      <button type="button" aria-pressed={!dual} onClick={()=>{setDual(false);setStatus('');}}>Cor única</button>
      <button type="button" aria-pressed={dual} onClick={()=>{
        if(!dual&&colors.panel===colors.hull)setColors({...colors,panel:colors.hull==='#10365e'?'#ecf1f5':'#10365e'});
        setDual(true);setStatus('');
      }}>Duas cores</button>
    </div>
    {fields.map(field=>{
      const label=dual?(field==='hull'?'Superior':'Inferior'):'Lateral';
      const choose=(hex:string)=>{setColors({...colors,[field]:hex});setStatus('');};
      return <div className="gd-launch-row" key={field}>
        <label>{label}<input type="color" value={paint[field]} onChange={e=>choose(e.target.value)} aria-label={'Personalizar cor · '+label}/></label>
        <div className="gd-launch-swatches">{swatches.map(([name,hex])=>
          <button type="button" key={hex} aria-pressed={hex===paint[field]} title={name} aria-label={label+' · '+name} style={{backgroundColor:hex}} onClick={()=>choose(hex)}/>)}</div>
      </div>;
    })}
    <div className="gd-launch-head">
      <button type="button" onClick={()=>save(null)}>Restaurar cadastro</button>
      <button type="button" className="gd-launch-save" onClick={()=>save(paint)}>Aplicar no mapa</button>
    </div>
    <small role="status">{status||'Preferência deste navegador. A cor registrada na ficha permanece igual.'}</small>
  </section>;
}
