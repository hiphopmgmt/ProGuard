'use client';

import {useEffect,useRef,useState} from 'react';
import {ArrowLeft,RefreshCw,X,LockKeyhole,LockKeyholeOpen,Wallet,Search,Check} from 'lucide-react';
import {DateField} from '../../../components/ui/date-field';
import {findRenters,lockers,type Customer,type Inventory,type Change,type Locker,type Rental} from './locker-actions';
import './lockers.css';

const price=(cents:number)=>new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'}).format(cents/100);
const date=(iso:string)=>iso.slice(0,10).split('-').reverse().join('/');
const code=(n:number)=>String(n).padStart(2,'0');
const active=(box:Locker)=>box.rentals.find(r=>!r.closed);
const paid=(r:Rental)=>r.payments.reduce((sum,p)=>sum+p.amount,0);

function RenterSearch({onChoose}:{onChoose:(c:Customer)=>void}){
  const [query,setQuery]=useState('');
  const [items,setItems]=useState<Customer[]>([]);
  const [hint,setHint]=useState('');
  useEffect(()=>{
    if(query.trim().length<2)return;
    let live=true;
    const timer=setTimeout(()=>{
      findRenters(query).then(rows=>{
        if(live){setItems(rows);setHint(rows.length?'':'Nenhum cliente encontrado.');}
      }).catch(()=>{if(live)setHint('Falha ao buscar clientes.');});
    },280);
    return ()=>{live=false;clearTimeout(timer);};
  },[query]);
  return <div className="lk-search">
    <label>Proprietário · cliente do ERP
      <span><Search size={16}/><input type="search" placeholder="Buscar por nome" value={query}
        onChange={e=>{setQuery(e.target.value);setItems([]);setHint(e.target.value.trim().length>=2?'Buscando…':'');}}/></span>
    </label>
    {hint&&<small role="status">{hint}</small>}
    {items.map(c=><button type="button" key={c.id} onClick={()=>onChoose(c)}>{c.name} <small>#{c.id.slice(-6)}</small></button>)}
  </div>;
}

function Statement({r}:{r:Rental}){
  const total=paid(r);
  return <div className="lk-pay">
    <strong><Wallet size={16}/> Pagamentos</strong>
    {r.amount!==null&&<span>Valor do período <b>{price(r.amount)}</b></span>}
    <span>{!r.status?'Sem lançamento':r.status==='rejected'?'Rascunho recusado':r.status==='approved'?'Contas a receber':'Aguardando aprovação'}</span>
    {r.payments.map((p,i)=><span key={i}>{date(p.date)} <b>{price(p.amount)}</b></span>)}
    <span>Recebido <b>{price(total)}</b></span>
    {r.amount!==null&&<span>Saldo <b>{price(r.amount-total)}</b></span>}
  </div>;
}

function Drawer({box,data,onClose,onUpdate}:{box:Locker;data:Inventory;onClose:()=>void;onUpdate:(d:Inventory)=>void}){
  const r=active(box);
  const dialog=useRef<HTMLDialogElement>(null);
  const [customer,choose]=useState<Customer|null>(r?.customer?{id:r.customer,name:r.name}:null);
  const [busy,setBusy]=useState(false);
  const [confirm,setConfirm]=useState<'close'|'bill'|null>(null);
  const [error,setError]=useState('');
  const fixed=!data.manage||!!r?.billed;
  useEffect(()=>{
    const el=dialog.current!;
    el.showModal();
    return ()=>el.close();
  },[]);
  async function submit(change:Change){
    setBusy(true);setError('');
    try{
      const result=await lockers(change);
      if(result.data)onUpdate(result.data);
      else setError(result.error||'Alteração não confirmada.');
    }catch{setError('Conexão indisponível. Atualize o mapa antes de tentar novamente.');}
    finally{setBusy(false);}
  }
  const identity={number:box.number,revision:box.revision};
  return <dialog className="lk-drawer" ref={dialog} aria-labelledby="lk-title"
    onCancel={e=>{e.preventDefault();if(!busy)onClose();}} onClick={e=>{if(e.target===dialog.current&&!busy)onClose();}}>
    <div>
      <header><div><small>Guarda-volumes</small><h2 id="lk-title">Box {code(box.number)}</h2></div>
        <button type="button" aria-label="Fechar" disabled={busy} onClick={onClose}><X size={18}/></button></header>
      <div className="lk-line">Status <b data-used={!!r}>{r?'Ocupado':'Livre'}</b></div>
      {r&&r.ends<data.today&&<p role="status">Prazo encerrado. Confirme a devolução antes de liberar o box.</p>}
      {(r||data.manage)&&<form onSubmit={e=>{
        e.preventDefault();
        if(!customer||busy||confirm)return;
        const form=new FormData(e.currentTarget);
        const raw=String(form.get('amount')??'').trim();
        const amount=raw?Math.round(Number(raw.replace(',','.'))*100):null;
        if(amount!==null&&(!Number.isSafeInteger(amount)||amount<1||amount>1e12)){
          setError('Informe um valor positivo em reais.');return;
        }
        const starts=String(form.get('starts')),ends=String(form.get('ends'));
        if(ends<starts){setError('A data final deve ser igual ou posterior ao início.');return;}
        void submit({...identity,action:'save',customer:customer.id,starts,ends,amount,notes:String(form.get('notes'))});
      }}>
        {r||customer?<div className="lk-line"><label>Proprietário<strong>{r?.name??customer?.name}</strong></label>
          {!r&&<button type="button" onClick={()=>choose(null)}>Trocar</button>}</div>:<RenterSearch onChoose={choose}/>}
        <div className="lk-dates">
          <label>Alugado desde<DateField mode="date" name="starts" required disabled={fixed} defaultValue={r?.starts??data.today}/></label>
          <label>Até<DateField mode="date" name="ends" required disabled={fixed} defaultValue={r?.ends}/></label>
        </div>
        {data.finance&&<label>Valor total do período (R$)<input name="amount" inputMode="decimal" placeholder="0,00" required
          pattern="[0-9]+([.,][0-9]{1,2})?" readOnly={fixed} defaultValue={r?.amount?(r.amount/100).toFixed(2).replace('.',','):''}/></label>}
        <label>Observações<textarea name="notes" maxLength={1000} readOnly={!data.manage} rows={3}
          placeholder="Chave, condições de entrega ou outras informações" defaultValue={r?.notes}/></label>
        {data.manage&&<button className="lk-primary gm-primary" disabled={busy||!customer||!!confirm}><Check size={16}/>{r?'Salvar alterações':'Alugar box'}</button>}
      </form>}
      {data.finance&&r&&<>
        <Statement r={r}/>
        {r.amount&&(!r.status||r.status==='rejected')&&<button disabled={busy||!!confirm} onClick={()=>setConfirm('bill')}>Enviar ao financeiro</button>}
        <a href="/erp/financeiro" target="_blank" rel="noopener">Gerenciar pagamentos no financeiro ↗</a>
      </>}
      {data.manage&&r&&<button className="lk-release" disabled={busy||!!confirm} onClick={()=>setConfirm('close')}>Encerrar locação e liberar box</button>}
      {confirm&&r&&<div className="lk-confirm">
        <p>{confirm==='close'?'Confirmar devolução? O histórico e as cobranças serão mantidos.':
          'Criar rascunho de '+price(r.amount!)+' com vencimento em '+date(r.ends)+'? Serão usados os dados salvos. O valor e as datas ficarão bloqueados.'}</p>
        <button disabled={busy} onClick={()=>setConfirm(null)}>Cancelar</button>
        <button disabled={busy} className="lk-primary gm-primary" onClick={()=>submit({...identity,action:confirm})}>Confirmar</button>
      </div>}
      {error&&<p role="alert">{error}</p>}
      {box.rentals.some(x=>x.closed)&&<details><summary>Locações anteriores</summary>
        {box.rentals.filter(x=>x.closed).slice(0,10).map(x=><article key={x.id}>
          <strong>{x.name}</strong><p>{date(x.starts)} – {date(x.ends)}</p>
          {data.finance&&<Statement r={x}/>}
        </article>)}</details>}
    </div>
  </dialog>;
}

export function LockerMap({onBack}:{onBack:()=>void}){
  const [data,setData]=useState<Inventory>();
  const [selected,select]=useState<number>();
  const [hover,preview]=useState<number>();
  const [pending,setPending]=useState(false);
  const [message,setMessage]=useState('');
  async function refresh(){
    setPending(true);setMessage('');
    try{
      const result=await lockers();
      setData(result.data);setMessage(result.error??'');
    }catch{setData(undefined);setMessage('Falha ao carregar os boxes.');}
    finally{setPending(false);}
  }
  useEffect(()=>{void refresh();},[]);
  useEffect(()=>{
    if(selected||pending)return;
    const update=()=>{if(!document.hidden)void refresh();};
    window.addEventListener('focus',update);
    return ()=>window.removeEventListener('focus',update);
  },[selected,pending]);
  const box=data?.boxes.find(b=>b.number===selected);
  const used=data?.boxes.filter(active).length??0;
  const over=data?.boxes.find(b=>b.number===hover);
  const rental=over&&active(over);
  return <div className="lk">
    <header><button type="button" onClick={onBack}><ArrowLeft size={16}/> Garagem</button>
      <h2>Box de Armazenamento</h2>
      <button type="button" aria-label="Atualizar boxes" disabled={pending} onClick={refresh}><RefreshCw size={16}/></button>
    </header>
    {message&&<p role="status">{message}</p>}
    {!data&&pending&&<p role="status">Carregando boxes…</p>}
    {data&&<div className="lk-stage">
      <div className="lk-legend"><span>{5-used} {used===4?'livre':'livres'}</span><span>{used} {used===1?'ocupado':'ocupados'}</span></div>
      <div className="lk-row">
        {data.boxes.map(b=>{
          const taken=!!active(b);
          return <button type="button" className="lk-unit" key={b.number} data-used={taken}
            onPointerEnter={e=>{if(e.pointerType!=='touch')preview(b.number);}} onPointerLeave={()=>preview(undefined)}
            onFocus={e=>{if(e.currentTarget.matches(':focus-visible'))preview(b.number);}} onBlur={()=>preview(undefined)}
            disabled={pending} onClick={()=>{preview(undefined);select(b.number);}}
            aria-label={'Box '+code(b.number)+' · '+(taken?'Ocupado':'Livre')} aria-haspopup="dialog">
            <span className="lk-door" aria-hidden="true">
              <i className="lk-vents"/><b>{code(b.number)}</b><i className="lk-handle"/><i className="lk-vents"/>
            </span>
            <span className="lk-floor" aria-hidden="true">{taken?<LockKeyhole/>:<LockKeyholeOpen/>}</span>
          </button>;
        })}
      </div>
      <div className="lk-tip" role="status">{over?<><strong>Box {code(over.number)} · {rental?'Ocupado':'Livre'}</strong>
        {rental?<span>{rental.name} · {date(rental.starts)} – {date(rental.ends)}{rental.amount!==null?' · '+price(rental.amount):''}</span>:<span>Disponível para locação</span>}</>:
        'Selecione um box para ver os detalhes.'}</div>
    </div>}
    {box&&data&&<Drawer box={box} data={data} onClose={()=>select(undefined)}
      onUpdate={next=>{setData(next);select(undefined);setMessage('Box '+code(box.number)+' atualizado.');}}/>}
  </div>;
}
