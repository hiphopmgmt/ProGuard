'use client';

import {useCallback,useEffect,useRef,useState} from 'react';
import {useRouter} from 'next/navigation';
import dynamic from 'next/dynamic';
import {Anchor, ArrowRight, ClipboardList, Droplets, Fuel, MapPin, RotateCw, Ship, Wrench, X} from 'lucide-react';
import {technicalFields} from '../../../lib/nautical-technical-fields';
import {nauticalForm,type NauticalResult} from '../embarcacoes/actions';
import {garageDetail,type Detail} from './actions';
import {alerts,stages,type GarageData,type Slot} from './data';
import {Brand} from './brand';
import {JetPaintStudio} from './jet-paint';
import {kindOf, type JetOverride} from './models.mjs';
import {Placement} from './placement';
import './drawer.css';

const Care=dynamic(()=>import('./care').then(m=>m.GarageCare),{loading:()=> <p>Carregando zeladoria…</p>});
const next:Record<string,[string,string]>={
  requested:['prepare','Iniciar preparação'],preparing:['ready','Marcar como pronta'],
  ready:['depart','Registrar saída'],navigating:['ascend','Iniciar subida'],ascent:['return','Registrar retorno']
};
const eventLabels:Record<string,string>={
  register:'Cadastro', request:'Descida solicitada', edit:'Atualização da ficha', engine_turn:'Giro do motor',
  photo_updated:'Foto atualizada', file_stored:'Anexo registrado', link_finance:'Vínculo financeiro',
  garage_move:'Mudança de vaga', garage_unassign:'Vaga liberada', slip_assign:'Atribuição de vaga'
};
const time=(s:string|null)=>s?new Date(s).toLocaleString('pt-BR',{dateStyle:'short',timeStyle:'short',timeZone:'America/Fortaleza'}):'—';

function Info({rows}:{rows:[string,string|number|null][]}){
  return <dl className="gd-grid">{rows.map(([label,value])=><div key={label}><dt>{label}</dt><dd>{value??'—'}</dd></div>)}</dl>;
}

function RecordInfo({detail:d,slot:s}:{detail:Detail;slot:Slot}){
  const populated=technicalFields.filter(f=>d.technical_profile[f.key]!=null && d.technical_profile[f.key]!=='');
  return <>
    <Info rows={[
      ['Departamento',d.department],['Proprietário',s.owner_name],['Inscrição',s.registration],
      ['Cor do casco',s.hull_color],['Combustível',d.fuel_liters==null?null:`${d.fuel_liters} L`],
      ['Ocupantes / capacidade',`${d.occupancy??'—'} / ${d.capacity??'—'}`],['Responsável',d.responsible],['Destino',d.destination],
      ['Saída prevista',time(s.planned_departure)],['Retorno previsto',time(s.planned_return)],
      ['Saída efetiva',time(d.actual_departure)],['Retorno efetivo',time(d.actual_return)],
      ['Última descida',time(d.last_launch)],['Última subida',time(d.last_ascent)],
      ['Giro do motor',time(s.last_engine_turn)],['Saídas',s.trips]
    ]}/>
    {d.notes&&<p>{d.notes}</p>}
    <div className="gd-buttons">
      <a href={`/erp/embarcacoes?view=${s.vessel_id}`}>Editar ficha</a>
      <a href={`/erp/crm/${d.owner_id}`}>Ver proprietário</a>
    </div>
    <details><summary>Ficha técnica · {populated.length} campos</summary>
      <Info rows={populated.map(f=>[f.label,String(d.technical_profile[f.key])])}/>
    </details>
    <details><summary>Anexos · {d.files.length}</summary>
      {d.files.map(f=><p key={f.id}><a href={`/api/nautica/file?id=${f.id}`} target="_blank" rel="noopener">{f.filename}</a></p>)}
    </details>
    <details><summary>Histórico recente · {d.history.length}</summary>
      {d.history.map((h,i)=><article key={i}>
        <small>{time(h.created_at)}</small>
        <strong>{stages[h.next_stage??'']??eventLabels[h.operation]??h.operation}</strong>
        {h.evidence&&<p>{h.evidence}</p>}
      </article>)}
    </details>
  </>;
}

type Props={data:GarageData;slots:Slot[];onClose:()=>void;onPaint?:(id:string,paint:JetOverride|null)=>void};
export function GarageDrawer({data,slots,onClose,onPaint}:Props){
  const dialog=useRef<HTMLDialogElement>(null);
  const router=useRouter();
  const batch=slots.length>1;
  const s=slots[0];
  const [tab,setTab]=useState(batch?'care':s.occupied?'info':'place');
  const [kind,setKind]=useState<string>();
  const [action,setAction]=useState('');
  const [detail,setDetail]=useState<Detail|null|undefined>();
  const [result,setResult]=useState<NauticalResult|null>(null);
  const [busy,setBusy]=useState(false);
  const key=useRef<string|null>(null);
  const refresh=useCallback(()=>router.refresh(),[router]);
  const vesselId=batch?null:s.vessel_id;
  const records=slots.flatMap(item=>item.vessel_id&&item.name&&item.department_id?
    [{id:item.vessel_id,name:item.name,department_id:item.department_id}]:[]);

  useEffect(()=>{
    const el=dialog.current!;
    el.showModal();
    return ()=>el.close();
  },[]);
  useEffect(()=>{
    let active=true;
    if(!vesselId)return;
    setAction('');
    key.current=null;
    setDetail(undefined);
    garageDetail(vesselId).then(d=>{if(active)setDetail(d);}).catch(()=>{if(active)setDetail(null);});
    return ()=>{active=false;};
  },[vesselId,s.version]);

  async function submit(run:(key:string)=>Promise<NauticalResult>){
    if(busy)return;
    setBusy(true);
    setResult(null);
    try{
      const response=await run(key.current??=crypto.randomUUID());
      key.current=null;
      setResult(response);
      if(response.ok){
        setAction('');
        refresh();
        if(tab==='place')onClose();
      }
    }catch{
      setResult({ok:false,message:'Falha de comunicação. Confira o mapa antes de tentar novamente.'});
    }finally{setBusy(false);}
  }
  function service(value?:string){
    setKind(value);
    setTab('care');
  }
  const transition=next[s.stage??''];
  return <dialog className="gd" ref={dialog} aria-labelledby="gd-name"
    onCancel={e=>{e.preventDefault();if(!busy)onClose();}}
    onClick={e=>{if(e.target===dialog.current && !busy)onClose();}}>
    <div className="gd-inner">
      <div className="gd-top">
        <div><small>{batch?'OPERAÇÃO EM LOTE':s.code?`VAGA ${s.code}`:'SEM VAGA'}</small>
          <h2 id="gd-name">{batch?`${records.length} embarcações`:s.name??(s.restricted?'Ocupação restrita':'Vaga livre')}</h2>
        </div>
        <button type="button" aria-label="Fechar detalhes" disabled={busy} onClick={onClose}><X size={19}/></button>
      </div>
      {vesselId&&<>
        <div className="gd-identity">
          <Brand name={s.manufacturer}/>
          <span>{[s.vessel_type,s.model,s.registration].filter(Boolean).join(' · ')}</span>
        </div>
        <nav aria-label="Detalhes da embarcação">
          <button aria-pressed={tab==='info'} onClick={()=>setTab('info')}><Ship size={15}/>Ficha</button>
          <button aria-pressed={tab==='care'} onClick={()=>service()}><ClipboardList size={15}/>Zeladoria</button>
          <button aria-pressed={tab==='place'} onClick={()=>setTab('place')}><MapPin size={15}/>Vaga</button>
        </nav>
      </>}
      <div className="gd-body">
        {s.restricted?<p>A vaga está ocupada. A ficha não está disponível no seu departamento.</p>:<>
          {result&&<p role={result.ok?'status':'alert'}>{result.message}</p>}
          {tab==='care'&&records.length>0&&<Care vessels={records} onChange={refresh} initialKind={kind}/>}
          {tab==='place'&&<fieldset disabled={busy}><Placement slot={s} data={data} submit={submit}/></fieldset>}
          {tab==='info'&&vesselId&&<>
            {kindOf(s.vessel_type)==='jetski'&&<JetPaintStudio key={`${vesselId}:${s.hull_color??''}`} vesselId={vesselId} hullColor={s.hull_color} onChange={onPaint??(()=>undefined)}/>}
            {s.has_photo&&<img className="gd-photo" src={`/api/nautica/photo?id=${vesselId}&v=${s.version}`} alt={s.name??'Embarcação'}/>}
            <div className="gd-stats"><span><Anchor size={15}/>{stages[s.stage??'']??'Guardada'}</span>
              <span><Fuel size={15}/>{s.fuel_percent==null?'Nível não informado':`${s.fuel_percent}%`}</span></div>
            {s.warning&&<ul>{alerts(s).map(({label,icon:Icon})=><li key={label}><Icon size={15}/>{label}</li>)}</ul>}
            <fieldset disabled={busy}>
              <div className="gd-buttons">
                <button className="gd-main" onClick={()=>setAction(transition?.[0]??'request')}>{transition?.[1]??'Solicitar descida'} <ArrowRight size={15}/></button>
                <button onClick={()=>setAction('engine_turn')}><RotateCw size={15}/>Giro motor</button>
                <button onClick={()=>service('fuel')}><Fuel size={15}/>Abastecer</button>
                <button onClick={()=>service('washing')}><Droplets size={15}/>Lavagem</button>
                <button onClick={()=>service('maintenance')}><Wrench size={15}/>Manutenção</button>
                <button onClick={()=>service('work')}><ClipboardList size={15}/>Ordem de serviço</button>
                {data.admin&&s.finance_pending>0&&<a href="/erp/financeiro">Ver financeiro</a>}
              </div>
              {action&&<form key={action} className="gd-confirm" onSubmit={e=>{
                e.preventDefault();
                const form=new FormData(e.currentTarget);
                form.set('vessel_id',vesselId);
                form.set('version',String(s.version));
                form.set('operation',['engine_turn','request'].includes(action)?action:'advance');
                form.set('event',action);
                void submit(id=>{form.set('key',id);return nauticalForm(form);});
              }}>
                {action==='request'?<>
                  <label>Saída prevista · Fortaleza<input type="datetime-local" name="planned_departure"/></label>
                  <label>Retorno previsto · Fortaleza<input type="datetime-local" name="planned_return"/></label>
                  <label>Ocupação<input type="number" name="occupancy" min={0} max={detail?.capacity??500}/></label>
                  <label>Marinheiro / responsável<input name="responsible" maxLength={160}/></label>
                  <label>Destino<input name="destination" maxLength={240}/></label>
                </>:<>
                <label>{action==='engine_turn'?'Registrar giro motor':transition?.[1]} · evidência
                  <input required name="evidence" minLength={3} maxLength={500}/>
                </label>
                <label className="gd-check"><input type="checkbox" name="confirmed" required value="yes"/>Confirmo que o evento ocorreu.</label>
                </>}
                <div className="gd-buttons"><button className="gd-main">Confirmar</button>
                  <button type="button" onClick={()=>setAction('')}>Cancelar</button></div>
              </form>}
            </fieldset>
            {detail===undefined?<p>Carregando ficha…</p>:detail?<RecordInfo detail={detail} slot={s}/>:<p role="alert">Ficha indisponível. Atualize o mapa.</p>}
          </>}
        </>}
      </div>
    </div>
  </dialog>;
}
