'use client';
import {exitDialog} from '../../components/dialog-exit';

import {useCallback,useEffect,useRef,useState} from 'react';
import {useRouter} from 'next/navigation';
import dynamic from 'next/dynamic';
import {Anchor, ArrowRight, ClipboardList, Download, Droplets, FileText, Fuel, MapPin, RotateCw, Ship, Wrench, X} from 'lucide-react';
import {technicalFields} from '../../../lib/nautical-technical-fields';
import {nauticalForm,type NauticalResult} from '../embarcacoes/actions';
import {garageDetail,type Detail} from './actions';
import {alerts,stages,type GarageData,type Slot} from './data';
import {Brand} from './brand';
import {JetPaintStudio} from './jet-paint';
import {LaunchPaintStudio} from './launch-paint';
import {isLaunch,kindOf, type JetOverride} from './models.mjs';
import {VesselStatement} from './statement';
import {Placement} from './placement';
import {DateField} from '../../../components/ui/date-field';
import {FuelGauge} from '../../../components/ui/fuel-gauge';
import {useToast} from '../../../components/ui/toaster';
import {uploadVesselFiles} from '../embarcacoes/vessel-form';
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

function isImage(file:{kind:string;filename:string}){
  return file.kind==='photo'||/\.(jpe?g|png|gif|webp)$/i.test(file.filename);
}
function Attachments({vesselId,version,files,onUploaded}:{vesselId:string;version:number;files:Detail['files'];onUploaded:()=>void}){
  const toast=useToast();
  const input=useRef<HTMLInputElement>(null);
  const [busy,setBusy]=useState(false);
  const [note,setNote]=useState('');
  const attached=files??[];
  const room=Math.max(0,12-attached.length);
  async function send(list:File[]){
    if(!list.length||busy)return;
    if(!room){setNote('Esta embarcação já tem o máximo de 12 anexos.');return;}
    setBusy(true);
    setNote('Enviando arquivos…');
    const saved=await uploadVesselFiles(vesselId,version,[],list.slice(0,room));
    setBusy(false);
    onUploaded();
    const message=saved.ok?'Arquivos anexados.':saved.message.replace(/^A embarcação foi cadastrada\. /,'');
    setNote(message);
    if(saved.ok)toast.success(message);
    else toast.error(message);
  }
  async function download(file:{id:string;filename:string;kind:string}){
    const response=await fetch('/api/nautica/file?id='+file.id);
    if(!response.ok){setNote('Não foi possível baixar o arquivo.');toast.error('Não foi possível baixar o arquivo.');return;}
    const blob=await response.blob();
    const url=URL.createObjectURL(blob);
    const link=document.createElement('a');
    link.href=url;link.download=file.filename;document.body.append(link);link.click();link.remove();
    window.setTimeout(()=>URL.revokeObjectURL(url),1500);
  }
  return <section className="gd-files">
    <div className="gd-drop" onDragOver={event=>event.preventDefault()} onDrop={event=>{event.preventDefault();void send([...event.dataTransfer.files]);}}>
      <strong>Anexos</strong>
      <button type="button" disabled={busy||!room} onClick={()=>input.current?.click()}>{busy?'Enviando…':'Enviar arquivos'}</button>
      <input ref={input} type="file" multiple accept="image/jpeg,image/png,image/webp,application/pdf,.pdf" disabled={busy||!room} onChange={event=>{const list=[...(event.target.files??[])];event.target.value='';void send(list);}}/>
      <small>{room?`JPG, PNG, WEBP ou PDF. Cabem mais ${room} arquivo(s).`:'Limite de 12 anexos atingido.'}</small>
      {note&&<p role="status">{note}</p>}
    </div>
    {attached.length?<ul>{attached.map(file=><li key={file.id}>
      {isImage(file)?<img src={'/api/nautica/file?id='+file.id} alt=""/>:<FileText size={28} aria-hidden/>}
      <span>{file.filename}</span>
      <a href={'/api/nautica/file?id='+file.id} target="_blank" rel="noopener">Abrir</a>
      <button type="button" onClick={()=>void download(file)}><Download size={14}/>Baixar</button>
    </li>)}</ul>:<p>Nenhum anexo enviado.</p>}
  </section>;
}
function RecordInfo({detail:d,slot:s,onUploaded}:{detail:Detail;slot:Slot;onUploaded:()=>void}){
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
    <Attachments vesselId={s.vessel_id!} version={d.version} files={d.files} onUploaded={onUploaded}/>
    <details><summary>Histórico recente · {d.history.length}</summary>
      {d.history.map((h,i)=><article key={i}>
        <small>{time(h.created_at)}</small>
        <strong>{stages[h.next_stage??'']??eventLabels[h.operation]??h.operation}</strong>
        {h.evidence&&<p>{h.evidence}</p>}
      </article>)}
    </details>
  </>;
}

type Props={paints?:Record<string,JetOverride>;mode?:"request"|"finance"|"info";data:GarageData;slots:Slot[];onClose:()=>void;onPaint?:(id:string,paint:JetOverride|null)=>void};
export function GarageDrawer({paints,mode,data,slots,onClose:finish,onPaint}:Props){
  const dialog=useRef<HTMLDialogElement>(null);
  const onClose=()=>exitDialog(dialog.current,finish);
  const router=useRouter();
  const batch=slots.length>1;
  const s=slots[0];
  const [tab,setTab]=useState(batch?'care':s.occupied?(mode==='finance'?'finance':'info'):'place');
  const [kind,setKind]=useState<string>();
  const [action,setAction]=useState('');
  const [detail,setDetail]=useState<Detail|null|undefined>();
  const [result,setResult]=useState<NauticalResult|null>(null);
  const toast=useToast();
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
    setAction(mode==='request'&&!next[s.stage??'']?'request':'');
    key.current=null;
    setDetail(undefined);
    garageDetail(vesselId).then(d=>{if(active)setDetail(d);}).catch(()=>{if(active)setDetail(null);});
    return ()=>{active=false;};
  },[vesselId,s.version]);
  useEffect(()=>{
    if(!result)return;
    if(result.ok)toast.success(result.message);
    else toast.error(result.message);
  },[result,toast]);
  const reloadDetail=useCallback(()=>{
    if(!vesselId)return;
    void garageDetail(vesselId).then(next=>{if(next)setDetail(next);});
  },[vesselId]);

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
  const descended=s.stage==='navigating';
  const canRequest=!batch&&!!vesselId&&!s.restricted&&(!s.stage||s.stage==='returned'||s.stage==='stored');
  const stickyLabel=descended?'Solicitar subida':canRequest?'Solicitar descida':null;
  function openSticky(){
    setTab('info');
    setAction(descended?'ascend':'request');
  }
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
          <button aria-pressed={tab==='finance'} onClick={()=>setTab('finance')}>Financeiro</button>
          <button aria-pressed={tab==='place'} onClick={()=>setTab('place')}><MapPin size={15}/>Vaga</button>
        </nav>
      </>}
      <div className="gd-body">
        {s.restricted?<p>A vaga está ocupada. A ficha não está disponível no seu departamento.</p>:<>
          {tab==='finance'&&vesselId&&<VesselStatement id={vesselId} pending={s.finance_pending}/>}
          {tab==='care'&&records.length>0&&<Care vessels={records} onChange={refresh} initialKind={kind}/>}
          {tab==='place'&&<fieldset disabled={busy}><Placement slot={s} data={data} submit={submit}/></fieldset>}
          {tab==='info'&&vesselId&&<>
            {isLaunch(s.vessel_type)&&<LaunchPaintStudio key={vesselId+':'+s.hull_color} vesselId={vesselId} hullColor={s.hull_color} initial={paints?.['launch:'+vesselId]} onChange={onPaint??(()=>undefined)}/>}
            {kindOf(s.vessel_type)==='jetski'&&<JetPaintStudio key={`${vesselId}:${s.hull_color??''}`} vesselId={vesselId} hullColor={s.hull_color} onChange={onPaint??(()=>undefined)}/>}
            {s.has_photo&&<img className="gd-photo" src={`/api/nautica/photo?id=${vesselId}&v=${s.version}`} alt={s.name??'Embarcação'}/>}
            <div className="gd-stats"><span><Anchor size={15}/>{stages[s.stage??'']??'Guardada'}</span>
              <FuelGauge value={s.fuel_percent} size={92}/></div>
            {s.warning&&<ul>{alerts(s).map(({label,icon:Icon})=><li key={label}><Icon size={15}/>{label}</li>)}</ul>}
            <fieldset disabled={busy}>
              <div className="gd-buttons">
                {transition&&!descended&&<button className="gd-main" onClick={()=>setAction(transition[0])}>{transition[1]} <ArrowRight size={15}/></button>}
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
                  <label>Saída prevista<DateField name="planned_departure" aria-label="Saída prevista"/></label>
                  <label>Retorno previsto<DateField name="planned_return" aria-label="Retorno previsto"/></label>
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
            {detail===undefined?<p>Carregando ficha…</p>:detail?<RecordInfo detail={detail} slot={s} onUploaded={reloadDetail}/>:<p role="alert">Ficha indisponível. Atualize o mapa.</p>}
          </>}
        </>}
      </div>
      {stickyLabel&&<div className="gd-sticky">
        <button type="button" disabled={busy} onClick={openSticky}>{stickyLabel}</button>
      </div>}
    </div>
  </dialog>;
}
