'use client';
import {useState} from 'react';
type Mark={src:string;plate?:boolean;aliases:string[]};
const marks:Mark[]=[
 {src:'/garage-brands/yamaha.png',aliases:['yamaha','yamaha motor','yamaha motors','yamaha marine']},
 {src:'/garage-brands/kawasaki.png',aliases:['kawasaki','kawasaki motor','kawasaki motors','kawasaki jet ski','kawasaki jetski']},
 {src:'/garage-brands/sea-doo.png',aliases:['sea doo','seadoo','brp sea doo','brp seadoo']},
 {src:'/garage-brands/brp.png',aliases:['brp','bombardier','bombardier recreational products']},
 {src:'/garage-brands/fibrafort.png',aliases:['fibrafort','fibrafort boats']},
 {src:'/garage-brands/focker.png',aliases:['focker','focker boats']},
 {src:'/garage-brands/real.png',plate:true,aliases:['real','real power boats','real powerboats','real boats']},
 {src:'/garage-brands/schaefer.png',plate:true,aliases:['schaefer','schaefer yachts','schaefer yacht']},
 {src:'/garage-brands/nx-boats.png',aliases:['nx','nx boats','nxboats']},
 {src:'/garage-brands/coral.png',aliases:['coral','lanchas coral','estaleiro coral']},
 {src:'/garage-brands/sessa.png',aliases:['sessa','sessa marine']},
 {src:'/garage-brands/mestra.png',plate:true,aliases:['mestra','mestra boats']},
 {src:'/garage-brands/triton.png',plate:true,aliases:['triton','triton yachts','triton yacht']},
 {src:'/garage-brands/intermarine.png',plate:true,aliases:['intermarine','intermarine yachts']}
];
function foldBrand(value:string){
 return value.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase().replace(/&/g,' and ').replace(/[^a-z0-9]+/g,' ').trim();
}
export function markFor(name:string){
 const pad=` ${foldBrand(name)} `;
 let best:Mark|null=null,bestLen=0;
 for(const mark of marks){
  for(const alias of mark.aliases){
   const key=foldBrand(alias);
   if(key&&pad.includes(` ${key} `)&&key.length>bestLen){best=mark;bestLen=key.length;}
  }
 }
 return best;
}
export function Brand({name,compact=false}:{name:string|null;compact?:boolean}){
 const label=typeof name==='string'?name.trim():'';
 const mark=label?markFor(label):null;
 const [failed,setFailed]=useState('');
 const height=compact?14:24;
 const width=compact?72:160;
 if(!label)return null;
 if(!mark||failed===label)return <span style={{display:'inline',verticalAlign:'middle',maxHeight:height,lineHeight:height+'px',fontSize:compact?10:12,fontWeight:600,whiteSpace:'nowrap'}}>{label}</span>;
 return <span style={{display:'inline-flex',boxSizing:'border-box',alignItems:'center',justifyContent:'center',verticalAlign:'middle',height,maxHeight:height,maxWidth:width,overflow:'hidden',lineHeight:0,background:mark.plate?'#161b22':'transparent',borderRadius:mark.plate?3:0,padding:mark.plate?'1px 4px':0}}>
  <img src={mark.src} alt={label} draggable={false} onError={()=>setFailed(label)} style={{display:'block',width:'auto',height:'auto',maxHeight:compact?12:mark.plate?18:24,maxWidth:compact?68:mark.plate?148:160,objectFit:'contain'}}/>
 </span>;
}
