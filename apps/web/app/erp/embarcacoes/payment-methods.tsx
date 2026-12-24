'use client';
import {useEffect,useMemo,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import {GripVertical,LoaderCircle,X} from 'lucide-react';
import QRCode from 'qrcode';
import {MOCK_PIX_CODE,PAYMENT_METHODS,movePayment,paymentBadge} from '../../../lib/payment-order.mjs';
import {DateField} from '../../../components/ui/date-field';

type MethodId='pix'|'debit'|'credit'|'boleto';
const labels=Object.fromEntries(PAYMENT_METHODS.map(item=>[item.id,item.label])) as Record<MethodId,string>;

function Qr({text}:{text:string}){
 const qr=useMemo(()=>QRCode.create(text,{errorCorrectionLevel:'M'}),[text]);
 const size=qr.modules.size;
 return <svg className="nt-pay-qr" viewBox={`0 0 ${size} ${size}`} role="img" aria-label="QR Code de demonstração do Pix">
  <rect width={size} height={size} fill="#fff"/>
  {Array.from({length:size},(_,r)=>Array.from({length:size},(_,c)=>qr.modules.get(r,c)?<rect key={r+'-'+c} x={c} y={r} width="1" height="1" fill="#17354f"/>:null))}
 </svg>;
}

export function PaymentMethods({disabled}:{disabled?:boolean}){
 const [order,setOrder]=useState<MethodId[]>(PAYMENT_METHODS.map(item=>item.id as MethodId));
 const [selected,setSelected]=useState<MethodId[]>([]);
 const [open,setOpen]=useState<MethodId|null>(null);
 const [done,setDone]=useState<Partial<Record<MethodId,string>>>({});
 const [drag,setDrag]=useState<MethodId|null>(null);
 const [copied,setCopied]=useState(false);
 const [busy,setBusy]=useState(false);
 const [card,setCard]=useState({number:'',holder:'',expiry:'',cvv:'',installments:'1'});
 const [boleto,setBoleto]=useState({name:'',document:'',due:''});
 const [note,setNote]=useState('');
 const [mounted,setMounted]=useState(false);
 useEffect(()=>setMounted(true),[]);
 const chosen=order.filter(id=>selected.includes(id));
 const sheet=useRef<HTMLDialogElement>(null);
 useEffect(()=>{
  const node=sheet.current;
  if(!node)return;
  if(open&&!node.open)node.showModal();
  if(!open&&node.open)node.close();
 },[open]);

 const toggle=(id:MethodId,on:boolean)=>{
  setSelected(current=>on?[...current.filter(item=>item!==id),id]:current.filter(item=>item!==id));
  if(on){setOpen(id);setNote('');setCopied(false);}
 };
 const finish=(id:MethodId,message:string)=>{
  setBusy(true);
  window.setTimeout(()=>{
   setDone(current=>({...current,[id]:message}));
   setBusy(false);
   setOpen(null);
   setCard({number:'',holder:'',expiry:'',cvv:'',installments:'1'});
  },450);
 };
 const chargeCard=()=>{
  const digits=card.number.replace(/\D/g,'');
  if(digits.length<13||card.holder.trim().length<2||!/^\d{2}\/\d{2}$/.test(card.expiry)||!/^\d{3,4}$/.test(card.cvv)){setNote('Confira número, nome, validade e código do cartão.');return;}
  finish(open==='credit'?'credit':'debit','Cartão final '+digits.slice(-4)+' conferido nesta demonstração.');
 };
 const generateBoleto=()=>{
  if(boleto.name.trim().length<2||boleto.document.replace(/\D/g,'').length<11||!boleto.due){setNote('Informe nome, CPF ou CNPJ e vencimento.');return;}
  finish('boleto','Boleto de demonstração gerado para '+boleto.due.split('-').reverse().join('/')+'.');
 };

 const dialog=mounted?createPortal(<dialog ref={sheet} className="nt-pay-dialog" aria-labelledby="nt-pay-title" onCancel={e=>{e.preventDefault();if(!busy)setOpen(null);}} onClick={e=>{if(e.target===sheet.current&&!busy)setOpen(null);}}>
  {open&&<div className="nt-pay-card">
   <header><div><small>MENSALIDADE · DEMONSTRAÇÃO</small><h3 id="nt-pay-title">{labels[open]}</h3></div><button type="button" className="nt-icon" aria-label="Fechar" disabled={busy} onClick={()=>setOpen(null)}><X size={18}/></button></header>
   {open==='pix'&&<>
    <p>QR Code e código copia e cola de demonstração. Nenhum Pix real é emitido.</p>
    <Qr text={MOCK_PIX_CODE}/>
    <label>Pix copia e cola<textarea readOnly rows={2} value={MOCK_PIX_CODE}/></label>
    <button type="button" className="nt-secondary" onClick={()=>{void navigator.clipboard?.writeText(MOCK_PIX_CODE).then(()=>setCopied(true)).catch(()=>setCopied(false));}}>{copied?'Código copiado':'Copiar código'}</button>
    <button type="button" className="nt-primary nt-full" disabled={busy} onClick={()=>finish('pix','Pagamento Pix marcado como efetuado nesta demonstração.')}>{busy?<LoaderCircle className="nt-spin" size={16}/>:null} Pagamento Efetuado</button>
   </>}
   {(open==='debit'||open==='credit')&&<>
    <p>Os dados do cartão ficam só nesta tela e não são enviados nem salvos.</p>
    <div className="nt-fields">
     <label className="nt-wide">Número do cartão<input inputMode="numeric" autoComplete="off" value={card.number} maxLength={19} onChange={e=>setCard(current=>({...current,number:e.target.value.replace(/[^\d ]/g,'').slice(0,19)}))}/></label>
     <label className="nt-wide">Nome impresso<input autoComplete="off" value={card.holder} maxLength={80} onChange={e=>setCard(current=>({...current,holder:e.target.value}))}/></label>
     <label>Validade<input inputMode="numeric" autoComplete="off" placeholder="MM/AA" value={card.expiry} maxLength={5} onChange={e=>{const digits=e.target.value.replace(/\D/g,'').slice(0,4);setCard(current=>({...current,expiry:digits.length>2?digits.slice(0,2)+'/'+digits.slice(2):digits}));}}/></label>
     <label>Código<input inputMode="numeric" autoComplete="off" value={card.cvv} maxLength={4} onChange={e=>setCard(current=>({...current,cvv:e.target.value.replace(/\D/g,'').slice(0,4)}))}/></label>
     {open==='credit'&&<label className="nt-wide">Parcelas<select value={card.installments} onChange={e=>setCard(current=>({...current,installments:e.target.value}))}>{[1,2,3,4,5,6].map(n=><option key={n} value={n}>{n}x</option>)}</select></label>}
    </div>
    {note&&<p className="nt-form-warn" role="alert">{note}</p>}
    <button type="button" className="nt-primary nt-full" disabled={busy} onClick={chargeCard}>{busy?<LoaderCircle className="nt-spin" size={16}/>:null} Cobrar Pagamento</button>
   </>}
   {open==='boleto'&&<>
    <p>Preencha os dados para gerar um boleto de demonstração. Nenhum boleto bancário é registrado.</p>
    <div className="nt-fields">
     <label className="nt-wide">Nome do pagador<input value={boleto.name} maxLength={120} onChange={e=>setBoleto(current=>({...current,name:e.target.value}))}/></label>
     <label>CPF ou CNPJ<input inputMode="numeric" value={boleto.document} maxLength={18} onChange={e=>setBoleto(current=>({...current,document:e.target.value.replace(/\D/g,'').slice(0,14)}))}/></label>
     <label>Vencimento<DateField mode="date" value={boleto.due} onChange={due=>setBoleto(current=>({...current,due}))}/></label>
    </div>
    {note&&<p className="nt-form-warn" role="alert">{note}</p>}
    <button type="button" className="nt-primary nt-full" disabled={busy} onClick={generateBoleto}>{busy?<LoaderCircle className="nt-spin" size={16}/>:null} Gerar Boleto</button>
   </>}
  </div>}
 </dialog>,document.body):null;

 return <div className="nt-pay">
  <h4>Métodos de Pagamento</h4>
  <p className="nt-pay-tip">Arraste para definir a ordem. A mensalidade será cobrada primeiro no método primário e, se essa cobrança não for concluída, a tentativa segue para o próximo método da lista.</p>
  <input type="hidden" name="payment_order" value={chosen.join(',')}/>
  <ul className="nt-pay-list">
   {order.map((id,index)=><li key={id} draggable={!disabled} className={(drag===id?' dragging':'')+(selected.includes(id)?' on':'')} onDragStart={()=>setDrag(id)} onDragEnd={()=>setDrag(null)} onDragOver={e=>e.preventDefault()} onDrop={e=>{e.preventDefault();if(!drag||drag===id)return;setOrder(current=>movePayment(current,current.indexOf(drag),current.indexOf(id)) as MethodId[]);setDrag(null);}}>
    <span className="nt-pay-grip" aria-hidden><GripVertical size={16}/></span>
    <label><input type="checkbox" checked={selected.includes(id)} disabled={disabled} onChange={e=>toggle(id,e.target.checked)}/>{labels[id]}</label>
    <span className={'nt-pay-badge'+(index===0?' primary':'')}>{paymentBadge(index)}</span>
    <span className="nt-pay-move"><button type="button" className="nt-text-btn" disabled={disabled||index===0} aria-label={'Subir '+labels[id]} onClick={()=>setOrder(current=>movePayment(current,index,index-1) as MethodId[])}>Subir</button><button type="button" className="nt-text-btn" disabled={disabled||index===order.length-1} aria-label={'Descer '+labels[id]} onClick={()=>setOrder(current=>movePayment(current,index,index+1) as MethodId[])}>Descer</button></span>
    {selected.includes(id)&&<button type="button" className="nt-text-btn" disabled={disabled} onClick={()=>{setOpen(id);setNote('');}}>Abrir</button>}
    {done[id]&&<small>{done[id]}</small>}
   </li>)}
  </ul>
  {dialog}
 </div>;
}
