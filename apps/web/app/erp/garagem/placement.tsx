import {useState, type FormEvent} from 'react';
import {ArrowRight, MapPin, Settings2} from 'lucide-react';
import {dimensions, kinds, mismatch, type GarageData, type Kind, type Measure, type Rules, type Slot} from './data';
import {saveSpace} from './actions';

type Submit=(action:(key:string)=>ReturnType<typeof saveSpace>)=>void;

function Configure({slot,submit}:{slot:Slot;submit:Submit}){
  const jetOnly=['A','B'].includes(slot.block);
  function save(e:FormEvent<HTMLFormElement>){
    e.preventDefault();
    const form=new FormData(e.currentTarget);
    const rules:Rules={
      types:jetOnly?['jet']:form.getAll('types') as Kind[],
      trailer:form.get('trailer') as Rules['trailer']
    };
    if(form.get('covered'))rules.covered=form.get('covered')==='yes';
    for(const field of Object.keys(dimensions) as Measure[]){
      if(form.get(field))rules[field]=Number(form.get(field));
    }
    submit(key=>saveSpace({key,code:slot.code,rules}));
  }
  return <details className="gd-config">
    <summary><Settings2 size={16}/> Configurar vaga {slot.code}</summary>
    <form onSubmit={save}>
      {jetOnly?<p>Exclusiva para jet skis e motos aquáticas.</p>:<>
        <p>Tipos permitidos · sem seleção aceita todos</p>
        {Object.entries(kinds).map(([id,name])=><label className="gd-check" key={id}>
          <input type="checkbox" name="types" value={id} defaultChecked={slot.rules.types?.includes(id as Kind)}/>{name}
        </label>)}
      </>}
      <p>Limites máximos · deixe em branco quando não houver restrição cadastrada.</p>
      <div className="gd-grid">
        {Object.entries(dimensions).map(([id,label])=><label key={id}>{label}
          <input name={id} type="number" min="0.001" step="0.001" defaultValue={slot.rules[id as Measure]}/>
        </label>)}
        <label>Reboque<select name="trailer" defaultValue={slot.rules.trailer||'any'}>
          <option value="any">Indiferente</option><option value="required">Obrigatório</option><option value="forbidden">Sem reboque</option>
        </select></label>
        <label>Cobertura<select name="covered" defaultValue={slot.rules.covered==null?'':slot.rules.covered?'yes':'no'}>
          <option value="">Não informada</option><option value="yes">Coberta</option><option value="no">Descoberta</option>
        </select></label>
      </div>
      <button className="gd-main">Salvar limites da vaga</button>
    </form>
  </details>;
}

export function Placement({slot,data,submit}:{slot:Slot;data:GarageData;submit:Submit}){
  const [target,setTarget]=useState('');
  const source=slot.occupied ? slot : data.unslotted.find(v=>v.vessel_id===target);
  const dest=slot.occupied ? data.slips.find(s=>s.code===target && !s.occupied) : slot;
  const choices=(slot.occupied ? data.slips.filter(s=>!s.occupied) : data.unslotted).map(s=>({
    id:slot.occupied?s.code:s.vessel_id!,
    title:slot.occupied?`${s.code} · ${data.blocks.find(b=>b.code===s.block)?.label}`:`${s.name} · ${s.registration}`,
    reason:slot.occupied?mismatch(s,slot):mismatch(slot,s)
  }));
  const removing=slot.occupied && target==='-';
  const allowed=source?.vessel_id && source.version && (removing || (dest && !mismatch(dest,source)));
  return <>
    <h3><MapPin size={16}/>{slot.occupied?'Local de guarda':'Atribuir vaga livre'}</h3>
    {slot.code&&<p>{[slot.code,['A','B'].includes(slot.block)?'Somente jet skis':slot.rules.types?.map(t=>kinds[t]).join(', '),
      slot.rules.covered===true?'Coberta':slot.rules.covered===false?'Descoberta':'',
      slot.rules.trailer==='required'?'Com reboque':slot.rules.trailer==='forbidden'?'Sem reboque':'',
      ...Object.entries(dimensions).map(([key,label])=>slot.rules[key as Measure]?`${label}: ${slot.rules[key as Measure]}`:'')
    ].filter(Boolean).join(' · ')}</p>}
    {!slot.occupied&&!slot.restricted&&slot.code&&<div className="gd-register">
      <strong>Primeiro cadastro?</strong><p>Leve a vaga {slot.code} para a ficha e confira os dados antes de salvar.</p>
      <a href={'/erp/embarcacoes?'+new URLSearchParams({create:'1',block:slot.block,slip:slot.code})}>Cadastrar nova embarcação <ArrowRight size={16}/></a>
      <small>Ou vincule uma embarcação já cadastrada</small>
    </div>}
    {!slot.restricted&&<form onSubmit={e=>{
      e.preventDefault();
      if(allowed)submit(key=>saveSpace({key,vessel:source.vessel_id!,version:source.version!,code:dest?.code??''}));
    }}>
      <label>{slot.occupied?'Destino':'Embarcação sem vaga'}
        <select required value={target} onChange={e=>setTarget(e.target.value)}>
          <option value="">{choices.length?'Escolha uma opção':'Nenhuma opção disponível'}</option>
          {choices.map(c=><option key={c.id} disabled={!!c.reason} value={c.id}>{c.title}{c.reason?' — '+c.reason:''}</option>)}
          {slot.code && slot.occupied && <option value="-">Retirar atribuição da vaga</option>}
        </select>
      </label>
      {allowed&&<div className="gd-confirm">
        <strong>{source.name} · {source.code||'Sem vaga'} <ArrowRight size={14}/> {dest?.code||'Sem vaga'}</strong>
        <p>Confirme as condições físicas no local. Esta ação altera a vaga cadastrada, não o ciclo de navegação.</p>
        <button className="gd-main">Confirmar alteração</button>
      </div>}
    </form>}
    {data.manage && slot.code && !slot.restricted && <Configure slot={slot} submit={submit}/>}
  </>;
}
