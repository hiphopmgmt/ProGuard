'use client';
import {useEffect,useRef,useState} from 'react';
import type {ReactNode,RefObject} from 'react';
import {createPortal} from 'react-dom';
import {topLayer,canRestoreFocus} from './layer-policy.mjs';

type Entry={id:symbol;priority:number;node:()=>HTMLElement|null;close:()=>void;modal:boolean;outside:boolean;ignore:()=>HTMLElement|null};
const stack:Entry[]=[];
let locks=0;let savedOverflow='';let savedOverscroll='';
function lock(){if(locks++===0){savedOverflow=document.body.style.overflow;savedOverscroll=document.body.style.overscrollBehavior;document.body.style.overflow='hidden';document.body.style.overscrollBehavior='none'}return()=>{locks=Math.max(0,locks-1);if(!locks){document.body.style.overflow=savedOverflow;document.body.style.overscrollBehavior=savedOverscroll}}}
const activeTop=()=>topLayer(stack);
const tabbable=(node:HTMLElement)=>Array.from(node.querySelectorAll<HTMLElement>('button:not([disabled]),a[href],input:not([disabled]):not([type="hidden"]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])')).filter(e=>!e.closest('[inert]')&&e.getClientRects().length>0&&getComputedStyle(e).visibility!=='hidden');
export function useScrollLock(active:boolean){useEffect(()=>{if(active)return lock()},[active])}
export function useMobileViewport(){const [mobile,setMobile]=useState(false);useEffect(()=>{const query=window.matchMedia('(max-width:800px)');const update=()=>setMobile(query.matches);update();query.addEventListener('change',update);return()=>query.removeEventListener('change',update)},[]);return mobile}
export function usePresence(open:boolean,duration=240){const [mounted,setMounted]=useState(open);useEffect(()=>{if(open){setMounted(true);return}if(!mounted)return;const reduce=window.matchMedia('(prefers-reduced-motion:reduce)').matches;const id=window.setTimeout(()=>setMounted(false),reduce?0:duration);return()=>window.clearTimeout(id)},[open,mounted,duration]);return open||mounted}
export function useSurface(open:boolean,duration=580){const present=usePresence(open,duration);const [shown,setShown]=useState(false);useEffect(()=>{if(!open){setShown(false);return}let second=0;const first=requestAnimationFrame(()=>{second=requestAnimationFrame(()=>setShown(true))});return()=>{cancelAnimationFrame(first);cancelAnimationFrame(second)}},[open]);return {present,phase:open?(shown?'is-open':'is-entering'):'is-closing'}}
export function useLayer<T extends HTMLElement>({open,ref,onClose,priority=40,modal=false,outside=false,ignore,focus=true,lockScroll=true}:{open:boolean;ref:RefObject<T|null>;onClose:()=>void;priority?:number;modal?:boolean;outside?:boolean;ignore?:RefObject<HTMLElement|null>;focus?:boolean;lockScroll?:boolean}){
 const current=useRef(onClose);current.current=onClose;
 useEffect(()=>{if(!open)return;const node=ref.current;if(!node)return;const previous=document.activeElement as HTMLElement|null;const entry:Entry={id:Symbol(),priority,node:()=>ref.current,close:()=>current.current(),modal,outside,ignore:()=>ignore?.current||null};stack.push(entry);
 const unlock=modal&&lockScroll?lock():()=>{};
 const frame=requestAnimationFrame(()=>{if(focus&&activeTop()===entry&&node.isConnected){const next=node.matches('[data-layer-autofocus]')?node:node.querySelector<HTMLElement>('[data-layer-autofocus]')||tabbable(node)[0]||node;next.focus({preventScroll:true})}});
 function key(e:KeyboardEvent){if(activeTop()!==entry||e.defaultPrevented||document.querySelector('dialog.pg9-help[open]'))return;if(e.key==='Escape'){e.preventDefault();e.stopImmediatePropagation();entry.close();return}if(e.key!=='Tab'||!modal)return;const root=entry.node();if(!root)return;const list=tabbable(root);if(!list.length){e.preventDefault();root.focus({preventScroll:true});return}const first=list[0],last=list[list.length-1],a=document.activeElement;if(!root.contains(a)||(e.shiftKey&&a===first)||(!e.shiftKey&&a===last)){e.preventDefault();(e.shiftKey?last:first).focus({preventScroll:true})}}
 function pointer(e:PointerEvent){if(activeTop()!==entry||!outside||document.querySelector('dialog.pg9-help[open]'))return;const target=e.target as Node;if(!entry.node()?.contains(target)&&!entry.ignore()?.contains(target))entry.close()}
 document.addEventListener('keydown',key,true);if(outside)document.addEventListener('pointerdown',pointer,true);
 return()=>{const wasTop=activeTop()===entry;const i=stack.indexOf(entry);if(i>=0)stack.splice(i,1);unlock();cancelAnimationFrame(frame);document.removeEventListener('keydown',key,true);document.removeEventListener('pointerdown',pointer,true);if(wasTop&&focus)requestAnimationFrame(()=>{const next=activeTop(),a=document.activeElement;if(previous?.isConnected&&!previous.closest('[inert]')&&previous.getClientRects().length&&canRestoreFocus(entry,next,Boolean(next?.node()?.contains(previous)))&&(!a||a===document.body||node.contains(a)))previous.focus({preventScroll:true})})};
 },[open,ref,priority,modal,outside,ignore,focus,lockScroll]);
}
export function Portal({children}:{children:ReactNode}){const [mounted,setMounted]=useState(false);useEffect(()=>setMounted(true),[]);return mounted?createPortal(children,document.body):null}
export function ModalLayer({open,onClose,label,children,kind='center',className='',priority=50}:{open:boolean;onClose:()=>void;label:string;children:ReactNode;kind?:'center'|'sheet'|'drawer';className?:string;priority?:number}){
 const {present,phase}=useSurface(open,kind==='center'?340:580),ref=useRef<HTMLDivElement>(null),started=useRef(false),last=useRef(children),lastLabel=useRef(label);
 if(open){last.current=children;lastLabel.current=label}
 useLayer({open,ref,onClose,modal:true,priority});
 if(!present)return null;
 return <div className={'pg10-modal-backdrop pg10-'+kind+' '+phase} style={{zIndex:priority===90?100:60}} aria-hidden={!open} inert={!open} onPointerDown={e=>{started.current=e.target===e.currentTarget}} onClick={e=>{if(open&&started.current&&e.target===e.currentTarget)onClose();started.current=false}}><div ref={ref} role="dialog" aria-modal={open?true:undefined} aria-label={lastLabel.current} tabIndex={-1} className={'pg10-modal-panel '+className}>{last.current}</div></div>
}
