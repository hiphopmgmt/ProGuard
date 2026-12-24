'use client';
import {useActionState,useEffect,useState,startTransition} from 'react';
import {LoaderCircle,UserPlus,Save,Phone,MapPin} from 'lucide-react';
import {ModalLayer} from '../../components/layers';
import {PopupHeading} from '../../components/popup-heading';
import {PendingSubmit} from '../pending-submit';
import {saveProfile,logActivity} from './profile-actions';
import {channelLabels,interestLabels,lifecycleLabels,sourceLabels} from './crm-data';
import type {Customer,Department,FormResult} from './crm-data';
import {DateField} from '../../../components/ui/date-field';
import {scanVesselDocument} from '../../../lib/nautical-scan';
import {combineIntake,ownerProposal,type IntakePage} from '../../../lib/nautical-intake.mjs';
import {cepDigits,composeOwnerAddress,emptyOwnerAddress,formatCep,parseOwnerAddress,type OwnerAddress} from '../../../lib/owner-address.mjs';
import {licensePortrait,portraitBase64} from '../../../lib/license-portrait';

const initial:FormResult={ok:false,message:''};
function Options({labels}:{labels:Record<string,string>}){return <>{Object.entries(labels).map(([k,v])=><option key={k} value={k}>{v}</option>)}</>}

function ProfileFields({customer:c,departments,keyValue,onSuccess,onClose}:{customer?:Customer;departments:Department[];keyValue:string;onSuccess:(r:FormResult)=>void;onClose:()=>void}){
 const [state,action,pending]=useActionState(saveProfile,initial);
 const [name,setName]=useState(c?.name||'');
 const [email,setEmail]=useState(c?.email||'');
 const [phone,setPhone]=useState(c?.phone||'');
 const [document,setDocument]=useState(c?.document||'');
 const [city,setCity]=useState(c?.city||'');
 const [region,setRegion]=useState(c?.region||'');
 const [address,setAddress]=useState<OwnerAddress>(()=>c?.address?parseOwnerAddress(c.address):emptyOwnerAddress());
 const [cepNote,setCepNote]=useState('');
 const [scanNote,setScanNote]=useState('');
 const [scanning,setScanning]=useState(false);
 const [photo,setPhoto]=useState('');
 const [preview,setPreview]=useState(c?.has_photo?'/api/crm/photo?id='+c.id:'');
 useEffect(()=>{if(state.ok)onSuccess(state)},[state,onSuccess]);
 const setPart=(key:keyof OwnerAddress,value:string)=>setAddress(current=>({...current,[key]:value}));
 const lookupCep=async(value:string)=>{
  const cep=cepDigits(value);
  if(cep.length!==8){setCepNote(cep?'Informe os 8 dígitos do CEP.':'');return;}
  setCepNote('Consultando CEP…');
  try{
   const response=await fetch('/api/cep?cep='+cep);
   const data=await response.json() as {ok?:boolean;message?:string;street?:string;district?:string;city?:string;region?:string};
   if(!response.ok||!data.ok){setCepNote(data.message||'CEP não encontrado.');return;}
   setAddress(current=>({...current,cep:formatCep(cep),street:data.street||current.street,district:data.district||current.district,city:data.city||current.city,region:data.region||current.region}));
   if(data.city)setCity(data.city);
   if(data.region)setRegion(data.region);
   setCepNote([data.street,data.district,data.city,data.region].filter(Boolean).join(' · '));
  }catch{setCepNote('Não foi possível consultar o CEP.');}
 };
 const readFiles=async(files:File[])=>{
  if(!files.length)return;
  setScanning(true);setScanNote('Lendo os documentos…');
  try{
   const pages:IntakePage[]=[];
   for(const file of files)pages.push(...await scanVesselDocument(file,setScanNote));
   const combined=combineIntake(pages);
   const proposal=ownerProposal(pages,combined.fields);
   const driver=pages.find(page=>page.driver)?.driver;
   if(proposal.owner_name||driver?.name)setName(proposal.owner_name||driver?.name||'');
   if(proposal.owner_document||driver?.document)setDocument(proposal.owner_document||driver?.document||'');
   if(combined.fields.owner_phone)setPhone(combined.fields.owner_phone);
   if(combined.fields.owner_email)setEmail(combined.fields.owner_email);
   const rawAddress=proposal.owner_address||driver?.address||combined.fields.owner_address||'';
   if(rawAddress){
    const parsed=parseOwnerAddress(rawAddress);
    setAddress(parsed);
    if(parsed.city)setCity(parsed.city);
    if(parsed.region)setRegion(parsed.region);
    if(cepDigits(parsed.cep).length===8)void lookupCep(parsed.cep);
   }
   const license=files.find(file=>file.type.startsWith('image/')||/\.(jpe?g|png|webp)$/i.test(file.name));
   if(license&&pages.some(page=>page.kind==='license'||page.driver)){
    const portrait=await licensePortrait(license);
    if(portrait){setPhoto(await portraitBase64(portrait));setPreview(URL.createObjectURL(portrait));}
   }
   setScanNote(name||proposal.owner_name||driver?.name?'Campos preenchidos. Confira os dados antes de salvar.':'Nenhum campo do cliente foi reconhecido. Confira o arquivo.');
  }catch{setScanNote('Não foi possível ler o arquivo. Tente uma imagem nítida ou um PDF sem senha.');}
  finally{setScanning(false);}
 };
 const composed=composeOwnerAddress(address);
 return <form className="crm-modal-form" onSubmit={e=>{e.preventDefault();if(!pending&&!scanning){const values=new FormData(e.currentTarget);if(photo){values.set('photo_base64',photo);values.set('photo_mime','image/jpeg');}startTransition(()=>action(values))}}}>
  <input type="hidden" name="id" value={c?.id||''}/><input type="hidden" name="version" value={c?.version||0}/><input type="hidden" name="key" value={keyValue}/>
  <input type="hidden" name="name" value={name}/><input type="hidden" name="email" value={email}/><input type="hidden" name="phone" value={phone}/><input type="hidden" name="document" value={document}/><input type="hidden" name="address" value={composed}/><input type="hidden" name="city" value={city||address.city}/><input type="hidden" name="region" value={region||address.region}/>
  <div className="crm-modal-scroll">
   <fieldset disabled={pending||scanning}>
    <legend>Documentos</legend>
    <label className="crm-upload">Carteira náutica, título ou outro documento
     <input type="file" accept="image/jpeg,image/png,image/webp,application/pdf,.pdf" multiple onChange={e=>{const files=[...(e.target.files??[])];e.target.value='';if(files.length)void readFiles(files);}}/>
    </label>
    {scanning&&<p className="crm-form-hint" role="status"><LoaderCircle size={14}/> {scanNote||'Lendo documentos…'}</p>}
    {scanNote&&!scanning&&<p className="crm-form-hint" role="status">{scanNote}</p>}
    {preview&&<div className="crm-photo-preview"><img src={preview} alt="Foto da carteira náutica"/><small>Esta foto da carteira vira a foto de perfil no ERP.</small></div>}
   </fieldset>
   <fieldset disabled={pending||scanning}>
    <legend>Identificação e contato</legend>
    <div className="crm-field-grid">
     <label className="crm-span-2">Nome completo / razão social <input required minLength={2} maxLength={150} value={name} onChange={e=>setName(e.target.value)} autoComplete="name"/></label>
     <label>CPF ou CNPJ<input value={document} inputMode="numeric" maxLength={18} onChange={e=>setDocument(e.target.value.replace(/\D/g,'').slice(0,14))}/></label>
     <label>Tipo de cliente<select name="entity_type" defaultValue={c?.entity_type||'person'}><option value="person">Pessoa física</option><option value="company">Pessoa jurídica</option></select></label>
     <label>Departamento{c?<><input type="hidden" name="department_id" value={c.department_id}/><span className="crm-readonly-field">{departments.find(d=>d.id===c.department_id)?.name||'Departamento atual'}</span></>:<select name="department_id" required defaultValue={departments.length===1?departments[0].id:''}><option value="" disabled>Selecionar</option>{departments.map(d=><option key={d.id} value={d.id}>{d.name}</option>)}</select>}</label>
     <label>E-mail<input type="email" maxLength={254} value={email} onChange={e=>setEmail(e.target.value)} autoComplete="email"/></label>
     <label>Telefone / WhatsApp<input type="tel" maxLength={30} value={phone} onChange={e=>setPhone(e.target.value)} autoComplete="tel"/></label>
     <label>Empresa / nome fantasia<input name="company_name" maxLength={160} defaultValue={c?.company_name||''}/></label>
     <label>Canal preferido<select name="preferred_channel" defaultValue={c?.preferred_channel||'unknown'}><Options labels={channelLabels}/></select></label>
     <label>CEP<input value={address.cep} inputMode="numeric" maxLength={9} placeholder="00000-000" onChange={e=>{const cep=formatCep(e.target.value);setPart('cep',cep);if(cepDigits(cep).length===8)void lookupCep(cep);}}/></label>
     <label>Número<input value={address.number} maxLength={12} onChange={e=>setPart('number',e.target.value)}/></label>
     <label className="crm-span-2">Logradouro<input value={address.street} maxLength={120} onChange={e=>setPart('street',e.target.value)}/></label>
     <label>Apto/Bloco<input value={address.unit} maxLength={40} onChange={e=>setPart('unit',e.target.value)}/></label>
     <label>Complemento<input value={address.complement} maxLength={80} onChange={e=>setPart('complement',e.target.value)}/></label>
     <label>Bairro<input value={address.district} maxLength={80} onChange={e=>setPart('district',e.target.value)}/></label>
     <label>Cidade<input maxLength={100} value={city||address.city} onChange={e=>{setCity(e.target.value);setPart('city',e.target.value);}}/></label>
     <label>Estado / UF<input maxLength={80} value={region||address.region} onChange={e=>{setRegion(e.target.value);setPart('region',e.target.value);}}/></label>
     <label>País<input name="country" maxLength={80} defaultValue={c?.country||'Brasil'}/></label>
    </div>
    {cepNote&&<p className="crm-form-hint" role="status">{cepNote}</p>}
   </fieldset>
   <fieldset disabled={pending||scanning}>
    <legend>Relacionamento comercial</legend>
    <div className="crm-field-grid">
     <label>Etapa do relacionamento<select name="lifecycle" defaultValue={c?.lifecycle||'unclassified'}><Options labels={lifecycleLabels}/></select></label>
     <label>Origem<select name="source" defaultValue={c?.source||'unknown'}><Options labels={sourceLabels}/></select></label>
     <label>Próximo follow-up<DateField mode="date" name="next_followup" defaultValue={c?.next_followup||''}/></label>
     <label>Tags (separadas por vírgula)<input name="tags" maxLength={480} defaultValue={c?.tags.join(', ')||''} placeholder="Ex.: proprietário, indicação"/></label>
     <div className="crm-span-2"><span className="crm-field-caption">Áreas de interesse</span><div className="crm-interest-grid">{Object.entries(interestLabels).map(([k,v])=><label key={k}><input type="checkbox" name="interests" value={k} defaultChecked={c?.interests.includes(k as keyof typeof interestLabels)}/>{v}</label>)}</div></div>
    </div>
    <p className="crm-form-hint">Preferências não autorizam marketing. Registre consentimentos e informações verificadas no Customer 360°. Não inclua dados sensíveis em tags.</p>
   </fieldset>
   {state.message&&!state.ok&&<p className="crm-form-error" role="alert">{state.message}</p>}
  </div>
  <footer className="crm-modal-footer"><button type="button" disabled={pending||scanning} onClick={onClose}>Cancelar</button><PendingSubmit forcePending={pending||scanning} className="primary" pendingLabel={c?'Salvando alterações...':'Criando cliente...'} disabled={!departments.length&&!c}>{c?<Save size={16}/>:<UserPlus size={16}/>} {c?'Salvar alterações':'Criar cliente'}</PendingSubmit></footer>
 </form>;
}
export function CustomerModal({open,customer,departments,keyValue,onClose,onSuccess}:{open:boolean;customer?:Customer;departments:Department[];keyValue:string;onClose:()=>void;onSuccess:(r:FormResult)=>void}){return <ModalLayer open={open} onClose={onClose} label={customer?'Editar cliente':'Novo cliente'} className="crm-modal" priority={65}><PopupHeading eyebrow="CRM · CUSTOMER EXPERIENCE" title={customer?'Editar cliente':'Novo cliente'} description={customer?'Atualize os dados e o relacionamento.':'Crie um cadastro completo para atendimento e relacionamento.'} help="Envie a carteira náutica para preencher o cadastro. Apenas nome e departamento são obrigatórios." onClose={onClose}/><ProfileFields key={keyValue} customer={customer} departments={departments} keyValue={keyValue} onSuccess={onSuccess} onClose={onClose}/></ModalLayer>}
export function ActivityModal({customer,open,keyValue,onClose,onSuccess}:{customer:Customer;open:boolean;keyValue:string;onClose:()=>void;onSuccess:(r:FormResult)=>void}){return <ModalLayer open={open} onClose={onClose} label="Registrar interação" className="crm-modal crm-activity-modal" priority={65}><PopupHeading title="Registrar interação" description={customer.name} help="Registre apenas contatos ou visitas efetivamente realizados." onClose={onClose}/><ActivityFields key={keyValue} customer={customer} keyValue={keyValue} onSuccess={onSuccess} onClose={onClose}/></ModalLayer>}
function ActivityFields({customer,keyValue,onClose,onSuccess}:{customer:Customer;keyValue:string;onClose:()=>void;onSuccess:(r:FormResult)=>void}){const [state,action,pending]=useActionState(logActivity,initial);const [kind,setKind]=useState('contact');useEffect(()=>{if(state.ok)onSuccess(state)},[state,onSuccess]);return <form className="crm-modal-form" onSubmit={e=>{e.preventDefault();if(!pending){const values=new FormData(e.currentTarget);startTransition(()=>action(values))}}}><input type="hidden" name="customer" value={customer.id}/><input type="hidden" name="key" value={keyValue}/><div className="crm-modal-scroll"><fieldset disabled={pending}><legend>Atividade realizada</legend><div className="crm-field-grid"><label>Tipo<select name="kind" value={kind} onChange={e=>setKind(e.target.value)}><option value="contact">Contato</option><option value="visit">Visita presencial</option></select></label>{kind==='contact'&&<label>Canal<select name="channel" defaultValue="phone">{Object.entries(channelLabels).filter(([k])=>k!=='unknown').map(([k,v])=><option key={k} value={k}>{v}</option>)}<option value="other">Outro</option></select></label>}<label className="crm-span-2">Data e hora<DateField mode="datetime" name="occurred_at" required defaultValue={new Date(Date.now()-10800000).toISOString().slice(0,16)}/></label><label className="crm-span-2">Resumo objetivo<textarea name="note" minLength={2} maxLength={500} required placeholder="Resultado do contato ou visita, sem dados sensíveis"/></label></div></fieldset>{state.message&&!state.ok&&<p role="alert" className="crm-form-error">{state.message}</p>}</div><footer className="crm-modal-footer"><button type="button" disabled={pending} onClick={onClose}>Cancelar</button><PendingSubmit forcePending={pending} className="primary" pendingLabel="Registrando...">{kind==='visit'?<MapPin size={16}/>:<Phone size={16}/>} Registrar</PendingSubmit></footer></form>}
