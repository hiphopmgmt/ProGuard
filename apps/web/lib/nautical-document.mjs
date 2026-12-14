export const vesselTypes=['Lancha','Jet ski','Moto aquática','Catamarã','Veleiro','Barco','Bote','Iate','Escuna','Caiaque','Banana boat'];
export const manufacturers=['Fibrafort','Focker','Schaefer','Intermarine','Real Power Boats','NX Boats','Coral','Phantom','Cimitarra','FS Yachts','Ventura','Armatti','Sessa','Sea-Doo','Yamaha','Kawasaki','BRP','Mestra','Triton'];
export const models=['Focker 240','Focker 255','Focker 272','Focker 305','Focker 330','Phantom 300','Phantom 360','Phantom 400','Schaefer 375','Schaefer 510','NX 250','NX 290','NX 340','Coral 21','Coral 27','Cimitarra 340','Cimitarra 440','Sea-Doo GTI','Sea-Doo GTX','Sea-Doo RXT','Yamaha VX','Yamaha FX','Kawasaki STX','Intermarine 440','Intermarine 600','Real 260','Real 310','Fibrafort Focker 255'];
const regimes=[['NORMAM-211 — Esporte e recreio',/\bnormam[-\s]?211\b|\besporte e recreio\b/],['NORMAM-212 — Moto aquática',/\bnormam[-\s]?212\b/],['NORMAM-202 — Navegação interior comercial',/\bnormam[-\s]?202\b/],['NORMAM-201 — Mar aberto comercial',/\bnormam[-\s]?201\b/]];
const empty=()=>({name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',capacity:'',hull_number:'',regulatory_regime:'',owner_name:'',owner_phone:'',owner_email:''});
const sameLength=s=>[...s].map(ch=>ch.normalize('NFD').replace(/[\u0300-\u036f]/g,'')).join('');
const fold=s=>sameLength(s).replace(/[ \t]+/g,' ');
const clip=(s,n)=>s.replace(/\s{2,}.*/,'').replace(/[|;].*/,'').replace(/[.:,]+$/,'').trim().slice(0,n);
const escape=s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
const digits=s=>s.replace(/\D/g,'');
function capture(original,re){
 const folded=sameLength(original);
 const m=folded.match(re);
 if(!m||m.index===undefined||!m[1])return '';
 const start=m.index+m[0].length-[...m[1]].length;
 return clip([...original].slice(start,start+[...m[1]].length).join(''),120);
}
function labeled(original,labels){
 const group='(?:'+labels.map(escape).join('|')+')';
 const tail='(?:\\s*\\/\\s*[a-z ]{0,40})?\\.?\\s*[:\\-]\\s*([^\\n\\r]{1,120})';
 return capture(original,new RegExp(group+tail,'i'))||capture(original,new RegExp('(?:^|\\n)\\s*'+group+'\\s*\\n+\\s*([^\\n\\r]{1,120})','i'));
}
function listed(text,options){
 const f=fold(text).toLowerCase();
 return options.find(o=>new RegExp('\\b'+escape(fold(o).toLowerCase())+'\\b').test(f))||'';
}
function phoneValue(raw){
 const cleaned=raw.replace(/[^\d+() -]/g,'').replace(/\s+/g,' ').trim().slice(0,30);
 const count=digits(cleaned).length;
 if(count<7||count>15||!/^[+]?[0-9 ()-]{7,30}$/.test(cleaned))return '';
 return cleaned;
}
function looseRegistration(folded){
 const re=/\b\d{6,12}(?:-\d)?\b/g;let m;
 while((m=re.exec(folded))){
  const around=folded.slice(Math.max(0,m.index-16),m.index+m[0].length+16).toLowerCase();
  if(/\bcpf\b|\bcnpj\b/.test(around)||digits(m[0]).length===11&&/\bcpf\b/.test(around))continue;
  return m[0];
 }
 return '';
}
export function readVesselDocument(text){
 const blank=empty();
 if(typeof text!=='string')return blank;
 const clean=text.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g,'');
 if(clean.trim().length<8)return blank;
 const folded=fold(clean);
 const name=clip(labeled(clean,['nome da embarcacao','nome do barco','nome da lancha']),160);
 const registrationRaw=labeled(clean,['numero de inscricao','n de inscricao','inscricao','registro','numero do registro']);
 const registration=clip((registrationRaw&&!/^\d{3}\.\d{3}\.\d{3}-\d{2}$/.test(registrationRaw.trim())?registrationRaw:looseRegistration(folded)),80);
 const yearRaw=labeled(clean,['ano de construcao','ano de fabricacao','ano-modelo','ano modelo','ano']);
 const year=(yearRaw.match(/\b(?:19|20)\d{2}\b/)||[])[0]||'';
 const build_year=year>='1970'&&Number(year)<=new Date().getFullYear()+1?year:'';
 const typeRaw=labeled(clean,['tipo de embarcacao','tipo']);
 const vessel_type=vesselTypes.find(t=>fold(t).toLowerCase()===fold(typeRaw).toLowerCase())||listed(typeRaw||folded,vesselTypes);
 const makerRaw=labeled(clean,['fabricante / estaleiro','fabricante','estaleiro','marca']);
 const manufacturer=manufacturers.find(m=>fold(m).toLowerCase()===fold(makerRaw).toLowerCase())||makerRaw||listed(folded,manufacturers);
 const modelRaw=labeled(clean,['modelo']);
 const model=models.find(m=>fold(m).toLowerCase()===fold(modelRaw).toLowerCase())||modelRaw||listed(folded,models);
 const capRaw=labeled(clean,['capacidade maxima','capacidade','lotacao','passageiros']);
 const cap=Number((capRaw.match(/\d{1,3}/)||[])[0]);
 const capacity=Number.isInteger(cap)&&cap>=1&&cap<=500?String(cap):'';
 const hull_number=clip(labeled(clean,['numero do casco','hin/cin','hin','cin','casco']),80);
 const regimeFold=fold(clean).toLowerCase();
 const regulatory_regime=regimes.find(([,re])=>re.test(regimeFold))?.[0]||'';
 const owner_name=clip(labeled(clean,['nome do proprietario','proprietario']),150);
 const owner_phone=phoneValue(labeled(clean,['whatsapp','celular','telefone','fone','tel']));
 const emailRaw=labeled(clean,['e-mail','email'])||clean;
 const owner_email=(emailRaw.match(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/)||[])[0]?.slice(0,254)||'';
 return {name,registration,vessel_type,manufacturer,model,build_year,capacity,hull_number,regulatory_regime,owner_name,owner_phone,owner_email};
}
