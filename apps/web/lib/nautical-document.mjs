export const vesselTypes=['Lancha','Jet ski','Moto aquática','Catamarã','Veleiro','Barco','Bote','Iate','Escuna','Caiaque','Banana boat'];
export const manufacturers=['Fibrafort','Focker','Schaefer','Intermarine','Real Power Boats','NX Boats','Coral','Phantom','Cimitarra','FS Yachts','Ventura','Armatti','Sessa','Sea-Doo','Yamaha','Kawasaki','BRP','Mestra','Triton'];
export const models=['Focker 240','Focker 255','Focker 272','Focker 305','Focker 330','Phantom 300','Phantom 360','Phantom 400','Schaefer 375','Schaefer 510','NX 250','NX 290','NX 340','Coral 21','Coral 27','Cimitarra 340','Cimitarra 440','Sea-Doo GTI','Sea-Doo GTX','Sea-Doo RXT','Yamaha VX','Yamaha FX','Kawasaki STX','Intermarine 440','Intermarine 600','Real 260','Real 310','Fibrafort Focker 255'];
const fold=s=>[...s].map(ch=>ch.normalize('NFD').replace(/[\u0300-\u036f]/g,'')).join('').replace(/[ \t]+/g,' ');
const clip=(s,n)=>s.replace(/\s{2,}.*/,'').replace(/[|;].*/,'').replace(/[.:,]+$/,'').trim().slice(0,n);
const escape=s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
function labeled(original,labels){
 const folded=[...original].map(ch=>ch.normalize('NFD').replace(/[\u0300-\u036f]/g,'')).join('');
 const re=new RegExp('(?:'+labels.map(escape).join('|')+')\\s*[:\\-]\\s*([^\\n\\r]{2,120})','i');
 const m=folded.match(re);
 if(!m||m.index===undefined)return '';
 const start=m.index+m[0].length-m[1].length;
 return clip([...original].slice(start,start+[...m[1]].length).join(''),120);
}
function listed(text,options){
 const f=fold(text).toLowerCase();
 return options.find(o=>new RegExp('\\b'+escape(fold(o).toLowerCase())+'\\b').test(f))||'';
}
export function readVesselDocument(text){
 const empty={name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',owner_name:''};
 if(typeof text!=='string')return empty;
 const clean=text.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g,'');
 if(clean.trim().length<8)return empty;
 const folded=fold(clean);
 const name=clip(labeled(clean,['nome da embarcacao','nome do barco','nome da lancha']),160);
 const registration=clip(labeled(clean,['numero de inscricao','n de inscricao','inscricao','registro','numero do registro'])||((folded.match(/\b\d{6,12}(?:-\d)?\b/)||[])[0]??''),80);
 const yearRaw=labeled(clean,['ano de construcao','ano de fabricacao','ano-modelo','ano modelo','ano']);
 const year=(yearRaw.match(/\b(?:19|20)\d{2}\b/)||[])[0]||'';
 const build_year=year>='1970'&&Number(year)<=new Date().getFullYear()+1?year:'';
 const typeRaw=labeled(clean,['tipo de embarcacao','tipo']);
 const vessel_type=vesselTypes.find(t=>fold(t).toLowerCase()===fold(typeRaw).toLowerCase())||listed(typeRaw||folded,vesselTypes);
 const makerRaw=labeled(clean,['fabricante / estaleiro','fabricante','estaleiro','marca']);
 const manufacturer=manufacturers.find(m=>fold(m).toLowerCase()===fold(makerRaw).toLowerCase())||makerRaw||listed(folded,manufacturers);
 const modelRaw=labeled(clean,['modelo']);
 const model=models.find(m=>fold(m).toLowerCase()===fold(modelRaw).toLowerCase())||modelRaw||listed(folded,models);
 const owner_name=clip(labeled(clean,['nome do proprietario','proprietario']),150);
 return {name,registration,vessel_type,manufacturer,model,build_year,owner_name};
}
