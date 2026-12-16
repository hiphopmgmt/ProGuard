'use client';
import {useEffect,useLayoutEffect,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import {Battery,ClipboardList,Droplets,Fuel,RotateCw,Search,Ship,Sparkles,Tent,Waves,Wrench,type LucideIcon} from 'lucide-react';
import {inspectBytes} from '../../../lib/nautical-sheet.mjs';
import {DateField} from '../../../components/ui/date-field';
import {alignFixed} from '../../../components/ui/pop-place';
import {useToast} from '../../../components/ui/toaster';
import {uploadVesselFiles} from '../embarcacoes/vessel-form';
import {garageCareAssign,garageCareChecklist,garageCareRead,garageCareSchedule,garageCareTransition,garageInspectionSave} from './care-actions';
import {careCounts,CATEGORY_LABELS,formatChecklist,GARAGE_CARE_KINDS,GARAGE_INSPECTION_CATEGORIES,KIND_LABELS,normalizeCategory,normalizeKind,previewSchedule,STATUS_LABELS,staffForVessels,validateVessels,type CareJob,type CareSnapshot,type GarageCareKind,type GarageInspectionCategory} from './care-model';
import './care.css';
export {GARAGE_CARE_KINDS,GARAGE_INSPECTION_CATEGORIES};
const roles:Record<string,string>={admin:'Administrador',manager:'Gestor',operator:'Operador'};
const KIND_ICONS:Record<GarageCareKind,LucideIcon>={washing:Droplets,polishing:Sparkles,battery:Battery,cover:Tent,hull:Ship,rinse:Waves,engine:RotateCw,inspection:Search,maintenance:Wrench,work:ClipboardList,fuel:Fuel};
function todayStamp(){
 const day=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
 const time=new Intl.DateTimeFormat('en-GB',{timeZone:'America/Fortaleza',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).format(new Date());
 return {day,time,stamp:day+'T'+time};
}
const openStatus=(status:string)=>status==='scheduled'||status==='assigned'||status==='in_progress';
function when(value:string|null){if(!value)return 'Sem prazo';const date=new Date(value);return Number.isNaN(date.getTime())?value:date.toLocaleString('pt-BR',{timeZone:'America/Fortaleza',day:'2-digit',month:'2-digit',hour:'2-digit',minute:'2-digit'});}
function selectionLabel(vessels:{name:string}[]){if(vessels.length<=1)return vessels[0]?.name||'Nenhuma embarcação';if(vessels.length===2)return vessels[0].name+' e '+vessels[1].name;return vessels[0].name+' e mais '+(vessels.length-1);}
function encode(bytes:Uint8Array){let bin='';for(let i=0;i<bytes.length;i+=1)bin+=String.fromCharCode(bytes[i]);return btoa(bin);}
async function shrink(file:File,edge:number,quality:number){
 const bitmap=await createImageBitmap(file);
 const scale=Math.min(1,edge/Math.max(bitmap.width,bitmap.height,1));
 const canvas=document.createElement('canvas');
 canvas.width=Math.max(1,Math.round(bitmap.width*scale));
 canvas.height=Math.max(1,Math.round(bitmap.height*scale));
 const ctx=canvas.getContext('2d');
 if(!ctx){bitmap.close();throw Error('foto');}
 ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
 bitmap.close();
 const blob=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/jpeg',quality));
 if(!blob)throw Error('foto');
 return blob;
}
async function asPhoto(file:File):Promise<{mime:'image/jpeg'|'image/png';base64:string}|{error:string}>{
 const raw=new Uint8Array(await file.arrayBuffer());
 const scan=inspectBytes(raw);
 const mime=file.type==='image/png'?'image/png':file.type==='image/jpeg'?'image/jpeg':null;
 if(mime&&scan.ok&&raw.byteLength>=16&&raw.byteLength<=350000&&((mime==='image/jpeg'&&scan.kind==='jpeg')||(mime==='image/png'&&scan.kind==='png')))return {mime,base64:encode(raw)};
 try{
  let blob=await shrink(file,1600,0.72);
  if(blob.size>350000)blob=await shrink(file,1280,0.52);
  if(blob.size<16||blob.size>350000)return {error:'Use uma foto JPEG ou PNG de até 350 KB.'};
  return {mime:'image/jpeg',base64:encode(new Uint8Array(await blob.arrayBuffer()))};
 }catch{return {error:'Não foi possível ler a foto.'};}
}
export function GarageCare({vessels,onChange,initialKind}:{vessels:{id:string;name:string;department_id:string}[];onChange:()=>void;initialKind?:string}){
 const [kind,setKind]=useState<GarageCareKind>(normalizeKind(initialKind)||'washing');
 const [data,setData]=useState<CareSnapshot|null>(null);
 const [loading,setLoading]=useState(false);
 const [busy,setBusy]=useState(false);
 const toast=useToast();
 const [whenValue,setWhenValue]=useState(()=>todayStamp().stamp);
 const [dueValue,setDueValue]=useState(()=>todayStamp().stamp);
 const [spent,setSpent]=useState('');
 const [liters,setLiters]=useState('');
 const [fuelDate,setFuelDate]=useState(()=>todayStamp().day);
 const [receipt,setReceipt]=useState<File|null>(null);
 const [note,setNote]=useState('');
 const [title,setTitle]=useState('');
 const [priority,setPriority]=useState('normal');
 const [assignee,setAssignee]=useState('');
 const [owner,setOwner]=useState('');
 const [category,setCategory]=useState<GarageInspectionCategory>('intake');
 const [picked,setPicked]=useState<string[]>([]);
 const [action,setAction]=useState<'start'|'complete'|'cancel'>('complete');
 const [actionNote,setActionNote]=useState('');
 const [confirmed,setConfirmed]=useState(false);
 const [observation,setObservation]=useState('');
 const [photoCategory,setPhotoCategory]=useState<GarageInspectionCategory>('intake');
 const [checklist,setChecklist]=useState('');
 const holds=useRef<Record<string,{sig:string;key:string}>>({});
 const lock=useRef(false);
 const photoRef=useRef<HTMLInputElement>(null);
 const vesselsRef=useRef(vessels);vesselsRef.current=vessels;
 const onChangeRef=useRef(onChange);onChangeRef.current=onChange;
 const vesselKey=vessels.map(vessel=>vessel.id+':'+vessel.department_id).join('|');
 useEffect(()=>{const next=normalizeKind(initialKind);if(next)setKind(next);},[initialKind]);
 useEffect(()=>{
  if(!vesselsRef.current.length)return;
  let cancel=false;
  setLoading(true);setData(null);setPicked([]);
  void garageCareRead(vesselsRef.current).then(result=>{
   if(cancel)return;
   setLoading(false);
   if(!result.ok){toast.error(result.message);return;}
   setData(result.data);
   if(result.data.authorized===0)toast.error('Nenhuma das embarcações selecionadas está autorizada.');
  });
  return ()=>{cancel=true;};
 },[vesselKey]);
 async function reload(){
  const result=await garageCareRead(vesselsRef.current);
  if(!result.ok){toast.error(result.message);return;}
  setData(result.data);
  if(result.data.authorized===0)toast.error('Nenhuma das embarcações selecionadas está autorizada.');
 }
 function confirmation(name:string,sig:string){
  const current=holds.current[name];
  const next=!current||current.sig!==sig?{sig,key:crypto.randomUUID()}:current;
  holds.current[name]=next;
  return next.key;
 }
 function deny(){
  if(!data){toast.error('Aguarde o carregamento dos cuidados.');return true;}
  if(data.authorized===0){toast.error('Nenhuma das embarcações selecionadas está autorizada.');return true;}
  return false;
 }
 function fresh(){holds.current={};toast.info('A próxima gravação será uma nova solicitação.');}
 async function run(task:()=>Promise<void>){
  if(lock.current)return;
  lock.current=true;setBusy(true);
  try{await task();}finally{lock.current=false;setBusy(false);}
 }
 const blocked=!data||data.authorized===0;
 const counts=data&&data.authorized>0?careCounts(data.jobs):null;
 const schedulePeople=data?staffForVessels(data.staff,[...new Set(vessels.map(vessel=>vessel.department_id))]):[];
 const assigneeId=schedulePeople.some(person=>person.id===assignee)?assignee:'';
 const visible=(data?.jobs||[]).filter(job=>job.kind===kind&&openStatus(job.status));
 const checked=visible.filter(job=>picked.includes(job.id));
 const assignPeople=data?staffForVessels(data.staff,[...new Set((checked.length?checked:visible).map(job=>job.department_id))]):[];
 const ownerId=assignPeople.some(person=>person.id===owner)?owner:'';
 const done=(data?.jobs||[]).filter(job=>job.kind===kind&&!openStatus(job.status)).slice(0,6);
 const otherOpen=(data?.jobs||[]).filter(job=>job.kind!==kind&&openStatus(job.status)).length;
 const preview=validateVessels(vessels);
 const needsEngine=kind==='engine'&&action==='complete';
 async function schedule(){
  await run(async()=>{
   if(!preview.ok){toast.error(preview.message);return;}
   if(deny())return;
   if(!whenValue){toast.error('Informe data e hora.');return;}
   if(title.trim()&&title.trim().length<2){toast.error('O título precisa de pelo menos 2 caracteres.');return;}
   if(kind==='work'&&note.trim().length<2){toast.error('Descreva o serviço com pelo menos 2 caracteres.');return;}
   const amount=Number(String(spent).replace(',','.'));
   const volume=Number(String(liters).replace(',','.'));
   if(kind==='fuel'&&(!Number.isFinite(amount)||amount<0)){toast.error('Informe o valor gasto no abastecimento.');return;}
   if(kind==='fuel'&&(!Number.isFinite(volume)||volume<=0)){toast.error('Informe a quantidade de combustível usado.');return;}
   if(kind==='fuel'&&!fuelDate){toast.error('Informe a data do abastecimento.');return;}
   const fuelNote=kind==='fuel'?[note.trim(),'Valor gasto: R$ '+amount.toLocaleString('pt-BR',{minimumFractionDigits:2}),'Combustível usado: '+volume+' L','Data do abastecimento: '+fuelDate].filter(Boolean).join('\n'):note;
   const sig=JSON.stringify({kind,ids:vessels.map(vessel=>vessel.id),whenValue,dueValue,note:fuelNote,title,priority,assignee:assigneeId,category,spent,liters,fuelDate,receipt:receipt?.name||''});
   const result=await garageCareSchedule({key:confirmation('schedule',sig),kind,vessels,scheduled_for:kind==='fuel'?fuelDate+'T'+whenValue.slice(11,16):whenValue,due_at:dueValue,assignee_id:assigneeId,note:fuelNote,priority,title,category:kind==='inspection'?category:''});
   if(!result.ok){toast.error(result.message);return;}
   if(kind==='fuel'&&receipt){
    if(!data)toast.error('Atualize a lista antes de anexar o comprovante.');
    else {
     for(const vessel of vessels){
      const version=data.vessels.find(item=>item.id===vessel.id)?.version;
      if(typeof version!=='number'){toast.error('Atualize a lista antes de anexar o comprovante.');continue;}
      const saved=await uploadVesselFiles(vessel.id,version,[],[receipt]);
      if(!saved.ok)toast.error(saved.message.replace(/^A embarcação foi cadastrada\. /,''));
     }
    }
   }
   const success=kind==='fuel'?'Abastecimento registrado com valor, quantidade e data.':kind==='work'?'Ordem de serviço aberta para cada embarcação.':kind==='maintenance'?'Pedido de manutenção registrado. Nenhuma ordem do ERP foi aberta.':kind==='engine'?'Giro agendado. O motor não foi acionado.':'Agendamento registrado.';
   toast.success(result.replayed?'Esta confirmação já estava registrada.':success);
   onChangeRef.current();await reload();
  });
 }
 async function apply(){
  await run(async()=>{
   if(deny()||!data)return;
   if(!checked.length){toast.error('Marque ao menos um item.');return;}
   const evidence=actionNote.trim();
   if(needsEngine&&(!confirmed||evidence.length<3||evidence.length>500)){toast.error('Confirme o giro e descreva a evidência, de 3 a 500 caracteres.');return;}
   if(!needsEngine&&action!=='start'&&evidence.length<2){toast.error('Escreva uma nota de pelo menos 2 caracteres.');return;}
   const jobs:{id:string;version:number;vessel_version:number}[]=[];
   for(const job of checked){
    const version=data.vessels.find(vessel=>vessel.id===job.vessel_id)?.version;
    if(typeof version!=='number'){toast.error('Atualize a lista antes de continuar.');return;}
    jobs.push({id:job.id,version:job.version,vessel_version:version});
   }
   const sig=JSON.stringify({action,actionNote,confirmed,jobs});
   const result=await garageCareTransition({key:confirmation('transition',sig),event:action,note:actionNote,confirmed,jobs});
   if(!result.ok){toast.error(result.message);return;}
   const success=needsEngine?'Giro registrado no fluxo náutico.':kind==='fuel'&&action==='complete'?'Abastecimento concluído. O nível do tanque não foi alterado.':kind==='fuel'&&action==='cancel'?'Pedido de abastecimento cancelado. O nível do tanque não foi alterado.':action==='start'?'Itens iniciados.':action==='cancel'?'Itens cancelados.':'Itens concluídos.';
   toast.success(result.replayed?'Esta confirmação já estava registrada.':success);
   setPicked([]);onChangeRef.current();await reload();
  });
 }
 async function assign(){
  await run(async()=>{
   if(deny())return;
   if(!checked.length||!ownerId){toast.error('Marque os itens e escolha um responsável elegível.');return;}
   const sig=JSON.stringify({owner:ownerId,jobs:checked.map(job=>[job.id,job.version])});
   const result=await garageCareAssign({key:confirmation('assign',sig),assignee_id:ownerId,jobs:checked.map(job=>({id:job.id,version:job.version}))});
   if(!result.ok){toast.error(result.message);return;}
   toast.success(result.replayed?'Esta confirmação já estava registrada.':'Responsável atribuído.');
   onChangeRef.current();await reload();
  });
 }
 async function savePhoto(file:File|null){
  await run(async()=>{
   if(vessels.length!==1){toast.error('Registre a foto em uma embarcação por vez.');return;}
   if(deny())return;
   if(!file){toast.error('Escolha uma foto JPEG ou PNG.');return;}
   const prepared=await asPhoto(file);
   if('error' in prepared){toast.error(prepared.error);return;}
   const sig=JSON.stringify({vessel:vessels[0].id,photoCategory,observation,base64:prepared.base64});
   const result=await garageInspectionSave({key:confirmation('photo',sig),vessel_id:vessels[0].id,category:photoCategory,observation,mime:prepared.mime,base64:prepared.base64});
   if(!result.ok){toast.error(result.message);return;}
   if(photoRef.current)photoRef.current.value='';
   setObservation('');
   toast.success(result.replayed?'Esta confirmação já estava registrada.':'Inspeção registrada. A foto da embarcação não foi substituída.');
   onChangeRef.current();await reload();
  });
 }
 async function exportList(){
  await run(async()=>{
   const result=await garageCareChecklist(vessels);
   if(!result.ok){toast.error(result.message);return;}
   const text=formatChecklist(result.data);
   setChecklist(text);
   const blob=new Blob([text],{type:'text/plain;charset=utf-8'});
   const url=URL.createObjectURL(blob);
   const link=document.createElement('a');
   link.href=url;link.download='lista-garagem.txt';link.rel='noopener';
   document.body.appendChild(link);link.click();link.remove();
   URL.revokeObjectURL(url);
  });
 }
 if(!vessels.length)return <section className="pg-care"><h2>Cuidados</h2><p>Selecione uma embarcação.</p></section>;
 return <section className="pg-care" aria-busy={busy||loading}>
  <div className="pg-care-head"><div><h2>Cuidados</h2><p className="pg-care-muted">{selectionLabel(vessels)} · {vessels.length===1?'1 embarcação':vessels.length+' embarcações'}</p></div><div className="pg-care-row"><button type="button" onClick={fresh}>Nova confirmação</button><button type="button" onClick={()=>void run(()=>reload())} disabled={busy||loading}>Atualizar</button></div></div>
  {loading&&!data&&<p className="pg-care-muted">Carregando cuidados…</p>}
  {counts&&<div className="pg-care-counts" aria-label="Resumo dos itens abertos"><div><span>Pendentes</span><strong>{counts.pending}</strong></div><div><span>Manutenção</span><strong>{counts.maintenance}</strong></div><div><span>Atrasados</span><strong>{counts.overdue}</strong></div></div>}
  {data&&data.authorized<data.requested&&data.authorized>0&&<p className="pg-care-warn" role="status">{data.authorized} de {data.requested} embarcações autorizadas. As demais ficaram de fora.</p>}
  {data&&data.jobs_truncated&&data.authorized>0&&<p className="pg-care-warn" role="status">A lista de itens abertos está parcial.</p>}
  <CareMenu kind={kind} jobs={data?.jobs||[]} onPick={item=>{setKind(item);setPicked([]);}}/>
  {kind==='engine'&&<p className="pg-care-muted">Agendar não liga o motor. Concluir grava a evidência no fluxo náutico. {vessels.length===1&&<a href={'/erp/embarcacoes?view='+vessels[0].id}>Abrir Giro Motor no fluxo náutico</a>}</p>}
  {kind==='fuel'&&<p className="pg-care-muted">O pedido de abastecimento é único para a mesma confirmação. O nível do tanque não muda aqui.</p>}
  {kind==='maintenance'&&<p className="pg-care-muted">Isto é um pedido de manutenção. Não abre ordem no ERP nem reserva recurso.</p>}
  {kind==='work'&&<p className="pg-care-muted">Abre uma ordem de serviço do departamento, sem vincular ativo pelo nome.</p>}
  {kind==='inspection'&&<form className="pg-care-form" onSubmit={event=>{event.preventDefault();void savePhoto(photoRef.current?.files?.[0]??null);}}>
   <h3>Registrar inspeção</h3>
   <p className="pg-care-muted">JPEG ou PNG, até 350 KB. A capa da embarcação não é substituída.</p>
   <label>Categoria<select aria-label="Categoria da foto" value={photoCategory} onChange={event=>{const next=normalizeCategory(event.target.value);if(next)setPhotoCategory(next);}}>{GARAGE_INSPECTION_CATEGORIES.map(item=><option key={item} value={item}>{CATEGORY_LABELS[item]}</option>)}</select></label>
   <label>Observação<textarea aria-label="Observação da inspeção" maxLength={500} value={observation} onChange={event=>setObservation(event.target.value)}/></label>
   <label>Foto<input ref={photoRef} aria-label="Foto da inspeção" type="file" accept="image/jpeg,image/png"/></label>
   <button className="pg-care-primary" type="submit" disabled={busy||vessels.length!==1||blocked}>{vessels.length===1?'Salvar inspeção':'Escolha uma embarcação'}</button>
  </form>}
  <form className="pg-care-form" onSubmit={event=>{event.preventDefault();void schedule();}}>
   <h3>Agendar {KIND_LABELS[kind]}</h3>
   <p className="pg-care-preview">{preview.ok?previewSchedule(preview.count,kind):preview.message}</p>
   {kind==='inspection'&&<label>Categoria do agendamento<select aria-label="Categoria do agendamento" value={category} onChange={event=>{const next=normalizeCategory(event.target.value);if(next)setCategory(next);}}>{GARAGE_INSPECTION_CATEGORIES.map(item=><option key={item} value={item}>{CATEGORY_LABELS[item]}</option>)}</select></label>}
   {kind==='fuel'&&<>
    <div className="pg-care-row"><label>Valor gasto<input aria-label="Valor gasto" inputMode="decimal" value={spent} placeholder="0,00" onChange={event=>setSpent(event.target.value)} required/></label><label>Combustível usado (L)<input aria-label="Quantidade de combustível" inputMode="decimal" value={liters} placeholder="0" onChange={event=>setLiters(event.target.value)} required/></label></div>
    <label>Data do abastecimento<DateField mode="date" aria-label="Data do abastecimento" value={fuelDate} onChange={setFuelDate} required/></label>
    <label className={'pg-care-drop'+(receipt?' has-file':'')} onDragOver={event=>{event.preventDefault();}} onDrop={event=>{event.preventDefault();const file=event.dataTransfer.files?.[0];if(file)setReceipt(file);}}>Comprovante de pagamento<input aria-label="Comprovante de pagamento" type="file" accept="image/jpeg,image/png,application/pdf" onChange={event=>setReceipt(event.target.files?.[0]??null)}/>{receipt?<small>{receipt.name}</small>:<small>Arraste a foto ou o PDF, ou clique para escolher.</small>}</label>
   </>}
   <div className="pg-care-row"><label>Quando<DateField aria-label="Data e hora" value={whenValue} onChange={setWhenValue} required/></label><label>Prazo<DateField aria-label="Prazo" value={dueValue} onChange={setDueValue}/></label></div>
   <label>Título<input aria-label="Título" value={title} maxLength={160} placeholder={KIND_LABELS[kind]} onChange={event=>setTitle(event.target.value)}/></label>
   <label>Nota<textarea aria-label="Nota" maxLength={1000} value={note} onChange={event=>setNote(event.target.value)}/></label>
   {(kind==='work'||kind==='maintenance')&&<label>Prioridade<select aria-label="Prioridade" value={priority} onChange={event=>setPriority(event.target.value)}><option value="low">Baixa</option><option value="normal">Normal</option><option value="high">Alta</option><option value="critical">Crítica</option></select></label>}
   <label>Responsável<select aria-label="Responsável do agendamento" value={assigneeId} onChange={event=>setAssignee(event.target.value)}><option value="">Sem responsável</option>{schedulePeople.map(person=><option key={person.id} value={person.id}>{person.label} · {roles[person.role]||person.role}</option>)}</select></label>
   {!schedulePeople.length&&<p className="pg-care-muted">Nenhum colaborador elegível para todos os departamentos selecionados. Um administrador pode receber a seleção inteira.</p>}
   <button className="pg-care-primary" type="submit" disabled={busy||!preview.ok||blocked}>Agendar</button>
  </form>
  {data&&data.authorized>0&&<div className="pg-care-jobs"><h3>Itens abertos</h3>{visible.length?visible.map(job=><Job key={job.id} job={job} data={data} checked={picked.includes(job.id)} onToggle={id=>setPicked(current=>current.includes(id)?current.filter(item=>item!==id):[...current,id])}/>):<p className="pg-care-muted">Nenhum item aberto deste tipo.{otherOpen?' Há '+otherOpen+' em outros tipos.':''}</p>}
  {!!visible.length&&<div className="pg-care-form"><label>Ação<select aria-label="Ação nos itens marcados" value={action} onChange={event=>setAction(event.target.value==='start'||event.target.value==='cancel'?event.target.value:'complete')}><option value="start">Iniciar</option><option value="complete">Concluir</option><option value="cancel">Cancelar</option></select></label>
   <label>Nota da ação<textarea aria-label="Nota da ação" maxLength={needsEngine?500:1000} value={actionNote} onChange={event=>setActionNote(event.target.value)}/></label>
   {needsEngine&&<label className="pg-care-check"><input type="checkbox" checked={confirmed} onChange={event=>setConfirmed(event.target.checked)}/>Confirmo o giro do motor com a evidência acima.</label>}
   <label>Atribuir a<select aria-label="Responsável dos itens marcados" value={ownerId} onChange={event=>setOwner(event.target.value)}><option value="">Escolha</option>{assignPeople.map(person=><option key={person.id} value={person.id}>{person.label} · {roles[person.role]||person.role}</option>)}</select></label>
   <div className="pg-care-row"><button type="button" onClick={()=>void apply()} disabled={busy}>Aplicar em {checked.length}</button><button type="button" onClick={()=>void assign()} disabled={busy||!ownerId}>Atribuir marcados</button></div></div>}
  {!!done.length&&<div><h3>Histórico</h3><ul className="pg-care-list">{done.map(job=><li key={job.id}>{job.vessel_name} · {STATUS_LABELS[job.status]} · {when(job.scheduled_for)}</li>)}</ul></div>}</div>}
  {kind==='inspection'&&data&&data.authorized>0&&data.inspections.length>0&&<div className="pg-care-history"><h3>Fotos</h3>{data.inspections.map(item=>{
    const name=data.vessels.find(vessel=>vessel.id===item.vessel_id)?.name||'Embarcação';
    const author=item.author_id===data.self?'Você':data.staff.find(person=>person.id===item.author_id)?.label||'Equipe';
    const src='/api/garagem/inspection?id='+item.id;
    return <figure className="pg-care-job" key={item.id}>
      <a href={src} target="_blank" rel="noopener" aria-label={'Ampliar foto de '+name}>
        <img className="pg-care-photo" loading="lazy" src={src} alt={'Inspeção de '+name+': '+CATEGORY_LABELS[item.category]}/>
      </a>
      <figcaption>{CATEGORY_LABELS[item.category]} · {name} · {when(item.recorded_at)} · {author}{item.observation?' · '+item.observation:''}</figcaption>
    </figure>;
  })}</div>}
  <div className="pg-care-row"><button type="button" onClick={()=>void exportList()} disabled={busy}>Exportar lista</button></div>
  {checklist&&<pre aria-label="Lista autorizada">{checklist}</pre>}
 </section>;
}
function CareMenu({kind,jobs,onPick}:{kind:GarageCareKind;jobs:CareJob[];onPick:(kind:GarageCareKind)=>void}){
 const Icon=KIND_ICONS[kind];
 const menu=useRef<HTMLDetailsElement>(null);
 const panel=useRef<HTMLDivElement>(null);
 const [open,setOpen]=useState(false);
 const [host,setHost]=useState<HTMLElement|null>(null);
 const count=(item:GarageCareKind)=>jobs.filter(job=>job.kind===item&&openStatus(job.status)).length;
 const current=count(kind);
 useEffect(()=>{
  if(!open)return;
  function close(event:MouseEvent){
   const target=event.target;
   if(target instanceof Node && (menu.current?.contains(target)||panel.current?.contains(target)))return;
   menu.current?.removeAttribute('open');
   setOpen(false);
  }
  document.addEventListener('mousedown',close);
  return ()=>document.removeEventListener('mousedown',close);
 },[open]);
 useLayoutEffect(()=>{
  const summary=menu.current?.querySelector('summary');
  if(!open||!summary||!panel.current)return;
  const place=()=>alignFixed(summary,panel.current!,summary.getBoundingClientRect().width);
  place();
  window.addEventListener('resize',place);
  window.addEventListener('scroll',place,true);
  return ()=>{window.removeEventListener('resize',place);window.removeEventListener('scroll',place,true);};
 },[open,kind]);
 return <details className="pg-care-menu" ref={menu} onToggle={event=>{
  const next=event.currentTarget.open;
  setHost(event.currentTarget.closest('dialog')??document.body);
  setOpen(next);
 }}>
  <summary><Icon size={16}/><span>{KIND_LABELS[kind]}</span><b data-empty={current===0}>{current}</b></summary>
  {open&&host&&createPortal(<div ref={panel} className="pg-care-menu-panel" role="listbox" aria-label="Submódulos de zeladoria">
   {GARAGE_CARE_KINDS.map(item=>{
    const ItemIcon=KIND_ICONS[item];
    const countOpen=count(item);
    return <button key={item} type="button" role="option" aria-selected={kind===item} onClick={()=>{onPick(item);menu.current?.removeAttribute('open');setOpen(false);}}>
     <ItemIcon size={16}/><span>{KIND_LABELS[item]}</span><b data-empty={countOpen===0}>{countOpen}</b>
    </button>;
   })}
  </div>,host)}
 </details>;
}
function Job({job,data,checked,onToggle}:{job:CareJob;data:CareSnapshot;checked:boolean;onToggle:(id:string)=>void}){
 const person=data.staff.find(item=>item.id===job.assignee_id);
 const late=!!job.due_at&&Date.parse(job.due_at)<Date.now();
 return <article className="pg-care-job"><header><input type="checkbox" checked={checked} aria-label={'Marcar '+job.title+' de '+job.vessel_name} onChange={()=>onToggle(job.id)}/><div><strong>{job.vessel_name}</strong><div>{job.title} · <span className="pg-care-pill">{STATUS_LABELS[job.status]}</span>{late?' · Atrasado':''}</div></div></header><small>{when(job.scheduled_for)} · {person?.label||'Sem responsável'}</small>{job.note&&<small>{job.note}</small>}{job.kind==='engine'&&<a href={'/erp/embarcacoes?view='+job.vessel_id}>Fluxo náutico</a>}</article>;
}
