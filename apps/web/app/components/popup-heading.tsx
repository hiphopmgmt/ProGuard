'use client';
import {useState} from 'react';
import {CircleHelp,X} from 'lucide-react';
import {ModalLayer,Portal} from './layers';
export function HelpButton({title,description}:{title:string;description:string}){
 const [open,setOpen]=useState(false);
 return <><button type="button" className="pg9-icon" title="Ajuda" aria-label={'Ajuda: '+title} aria-expanded={open} onClick={e=>{e.stopPropagation();setOpen(true)}}><CircleHelp size={19}/></button><Portal><ModalLayer open={open} onClose={()=>setOpen(false)} priority={90} label={'Ajuda: '+title} className="pg10-help-panel"><div className="pg9-heading"><div><small>AJUDA</small><h2>{title}</h2><p>Orientações para utilizar esta janela.</p></div><button type="button" className="pg9-icon" aria-label="Fechar ajuda" onClick={()=>setOpen(false)}><X size={20}/></button></div><p className="pg9-help-body">{description}</p><button type="button" className="pg9-understood" onClick={()=>setOpen(false)}>Entendi</button></ModalLayer></Portal></>;
}
export function PopupHeading({eyebrow,title,description,help,onClose,extra}:{eyebrow?:string;title:string;description:string;help:string;onClose:()=>void;extra?:React.ReactNode}){
 return <div className="pg9-heading"><div>{eyebrow&&<small>{eyebrow}</small>}<h2>{title}</h2><p>{description}</p></div><div className="pg9-heading-actions">{extra}<HelpButton title={title} description={help}/><button type="button" className="pg9-icon" aria-label="Fechar" onClick={onClose}><X size={20}/></button></div></div>;
}
