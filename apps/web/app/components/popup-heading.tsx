'use client';
import {useEffect,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import {CircleHelp,X} from 'lucide-react';
export function HelpButton({title,description}:{title:string;description:string}){
 const ref=useRef<HTMLDialogElement>(null);const [mounted,setMounted]=useState(false);useEffect(()=>setMounted(true),[]);
 return <><button type="button" className="pg9-icon" title="Ajuda" aria-label={'Ajuda: '+title} onClick={e=>{e.stopPropagation();ref.current?.showModal()}}><CircleHelp size={19}/></button>{mounted&&createPortal(<dialog ref={ref} className="pg9-help" aria-label={'Ajuda: '+title} onClick={e=>{e.stopPropagation();if(e.target===ref.current)ref.current?.close()}} onKeyDown={e=>{e.stopPropagation();if(e.key==='Escape'){e.preventDefault();ref.current?.close()}}}><section><div className="pg9-heading"><div><small>AJUDA</small><h2>{title}</h2><p>Orientações para utilizar esta janela.</p></div><button type="button" className="pg9-icon" aria-label="Fechar ajuda" onClick={()=>ref.current?.close()}><X size={20}/></button></div><p className="pg9-help-body">{description}</p><button type="button" className="pg9-understood" onClick={()=>ref.current?.close()}>Entendi</button></section></dialog>,document.body)}</>;
}
export function PopupHeading({eyebrow,title,description,help,onClose}:{eyebrow?:string;title:string;description:string;help:string;onClose:()=>void}){
 return <div className="pg9-heading"><div>{eyebrow&&<small>{eyebrow}</small>}<h2>{title}</h2><p>{description}</p></div><div className="pg9-heading-actions"><HelpButton title={title} description={help}/><button type="button" className="pg9-icon" aria-label="Fechar" onClick={onClose}><X size={20}/></button></div></div>;
}
