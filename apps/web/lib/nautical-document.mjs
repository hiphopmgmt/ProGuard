export const vesselTypes=['Lancha','Jet ski','Moto aquática','Catamarã','Veleiro','Barco','Bote','Iate','Escuna','Caiaque','Banana boat'];
export const manufacturers=['Fibrafort','Focker','Schaefer','Intermarine','Real Power Boats','NX Boats','Coral','Phantom','Cimitarra','FS Yachts','Ventura','Armatti','Sessa','Sea-Doo','Yamaha','Kawasaki','BRP','Mestra','Triton'];
export const models=['Focker 240','Focker 255','Focker 272','Focker 305','Focker 330','Phantom 300','Phantom 360','Phantom 400','Schaefer 375','Schaefer 510','NX 250','NX 290','NX 340','Coral 21','Coral 27','Cimitarra 340','Cimitarra 440','Sea-Doo GTI','Sea-Doo GTX','Sea-Doo RXT','Yamaha VX','Yamaha FX','Kawasaki STX','Intermarine 440','Intermarine 600','Real 260','Real 310','Fibrafort Focker 255'];
const regimes=[['NORMAM-211 — Esporte e recreio',/\bnormam[-\s]?211\b|\besporte\s+e?\s*recreio\b/],['NORMAM-212 — Moto aquática',/\bnormam[-\s]?212\b/],['NORMAM-202 — Navegação interior comercial',/\bnormam[-\s]?202\b/],['NORMAM-201 — Mar aberto comercial',/\bnormam[-\s]?201\b/]];
const empty=()=>({name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',capacity:'',hull_number:'',regulatory_regime:'',owner_name:'',owner_phone:'',owner_email:''});
const clip=(s,n)=>{const cleaned=s.replace(/[|;]+/g,' ').replace(/[.:,]+$/,'').trim();const cut=cleaned.search(/\s{2,}/);return (cut>0?cleaned.slice(0,cut):cleaned).replace(/\s+/g,' ').trim().slice(0,n);};
const escape=s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
const digits=s=>s.replace(/\D/g,'');
const blankish=s=>!s.trim()||/^[\s*.x×-]+$/i.test(s.trim());
function indexed(original){
 let folded='';
 for(const ch of original){
  const base=ch.normalize('NFD').replace(/\p{M}/gu,'').replace(/[º°]/g,'o').replace(/ª/g,'a').replace(/[–—]/g,'-').toLowerCase();
  folded+=base.slice(0,1)||' ';
 }
 return folded;
}
function skipLabel(folded,index,label){
 const before=folded.slice(Math.max(0,index-16),index);
 const after=folded.slice(index+label.length,index+label.length+24);
 if(label==='inscricao'&&(/titulo de\s*$/.test(before)||/^\s*de embarc/.test(after)))return true;
 if(label==='tipo'&&/^\s*de propuls/.test(after))return true;
 if(label==='nome'&&/^\s*da embarc/.test(after))return true;
 if((label==='marca'||label==='modelo')&&/[-/]/.test(folded.slice(index,index+48)))return true;
 if(['fabricante','estaleiro','marca','modelo'].includes(label)&&/marca/.test(folded.slice(Math.max(0,index-24),index+80))&&/modelo|model|brand|manufacturer/.test(folded.slice(Math.max(0,index-24),index+80)))return true;
 return false;
}
function valueAt(original,folded,index,length){
 let i=index+length;
 const tail=()=>folded.slice(i);
 const continuation=tail().match(/^(?:\s+(?:de|da|do|das|dos)\s+[a-z0-9]{2,24})+/);
 if(continuation&&!continuation[0].includes('\n'))i+=continuation[0].length;
 const bilingual=tail().match(/^\s*\/\s*[a-z][a-z0-9 .'()-]{0,70}/);
 if(bilingual&&!bilingual[0].includes('\n'))i+=bilingual[0].length;
 const punct=tail().match(/^\s*[:\-]\s*/);
 if(punct)i+=punct[0].length;
 else if((tail().split('\n')[0]??'').trim())return '';
 let rest=tail();
 if(!(rest.split('\n')[0]??'').trim()){
  const gap=rest.match(/^[ \t]*\n+[ \t]*/);
  if(!gap)return '';
  i+=gap[0].length;
  rest=tail();
 }
 const line=rest.split('\n')[0]??'';
 const cut=line.search(/\s{2,}|\s+(?=numero de |tipo d|nome da |ano de |data de |area de |registration number|type of vessel|name of vessel|year of build)/);
 const size=cut>0?cut:line.length;
 const value=clip([...original].slice(i,i+size).join(''),160);
 return blankish(value)||/numero de inscricao|tipo da embarcacao|nome da embarcacao|registration number|type of vessel|name of vessel/.test(indexed(value))?'':value;
}
function firstValue(original,labels){
 const folded=indexed(original);
 for(const label of labels){
  const re=new RegExp(escape(label),'g');
  let found;
  while((found=re.exec(folded))){
   if(skipLabel(folded,found.index,label))continue;
   const value=valueAt(original,folded,found.index,found[0].length);
   if(value)return value;
  }
 }
 return '';
}
function listed(text,options){
 const f=indexed(text).replace(/[/-]+/g,' ');
 return options.find(o=>new RegExp('\\b'+escape(indexed(o).replace(/[/-]+/g,' '))+'\\b').test(f))||'';
}
function canonType(raw){
 const f=indexed(raw).replace(/[/-]+/g,' ');
 if(/\bmoto\s*aquatica\b|\bpersonal water craft\b/.test(f))return 'Moto aquática';
 if(/\bjet\s*ski\b|\bjetski\b/.test(f))return 'Jet ski';
 return listed(raw,vesselTypes);
}
function phoneValue(raw){
 const cleaned=raw.replace(/[^\d+() -]/g,'').replace(/\s+/g,' ').trim().slice(0,30);
 const count=digits(cleaned).length;
 if(count<7||count>15||!/^[+]?[0-9 ()-]{7,30}$/.test(cleaned))return '';
 return cleaned;
}
function looseRegistration(folded){
 const coded=folded.match(/\b\d{3}[a-z]\d{8,14}\b/);
 if(coded)return coded[0].toUpperCase();
 const re=/\b\d{6,12}(?:-\d)?\b/g;let found;
 while((found=re.exec(folded))){
  if(found[0].startsWith('0'))continue;
  const around=folded.slice(Math.max(0,found.index-160),found.index+found[0].length+12);
  if(!/inscricao|registration|registro/.test(around))continue;
  if(/\bcpf\b|\bcnpj\b|\d{2}\/\d{2}\//.test(around))continue;
  return found[0];
 }
 return '';
}
function yearValue(raw){
 const years=raw.match(/\b(?:19|20)\d{2}\b/g)||[];
 return years.find(year=>year>='1970'&&Number(year)<=new Date().getFullYear()+1)||'';
}
function capacityValue(raw){
 const cap=Number((raw.match(/\d{1,3}/)||[])[0]);
 return Number.isInteger(cap)&&cap>=1&&cap<=500?String(cap):'';
}
function ownerName(original){
 const folded=indexed(original);
 const start=folded.search(/proprietario/);
 if(start>=0){
  const tail=folded.slice(start);
  const end=tail.search(/co-proprietario|co proprietario|observac/);
  const section=original.slice(start,end<0?undefined:start+end);
  const named=section.match(/nome\s*:\s*([^\n]+)/i);
  if(named){const person=personName(named[1]);if(person)return person;}
 }
 return personName(firstValue(original,['nome do proprietario','proprietario']));
}
function fieldValue(original,pattern){
 const folded=indexed(original);
 const found=pattern.exec(folded);
 return found?valueAt(original,folded,found.index,found[0].length):'';
}
function makerValue(raw){
 if(!raw)return '';
 const folded=indexed(raw);
 if(/[|/]|\bmarca\b|\bmodelo\b|manufacturer|brand|serial|engine|\bmotor\b/.test(folded))return '';
 return manufacturers.find(item=>indexed(item)===folded)||raw;
}
function modelValue(raw){
 if(!raw)return '';
 const folded=indexed(raw);
 if(/[|/]|\bmarca\b|manufacturer|brand|serial|engine/.test(folded))return '';
 return models.find(item=>indexed(item)===folded)||raw;
}
function hullValue(raw){
 const value=clip(raw,80).toUpperCase();
 return value&&!blankish(value)&&/\d/.test(value)?value:'';
}
function hullFallback(folded){
 const found=folded.match(/\bbr[a-z0-9]{8,16}\b/g)||[];
 return (found.find(item=>/\d/.test(item)&&/[a-z]/.test(item))||'').toUpperCase();
}
function nameValue(raw){
 const value=clip(raw,160);
 const folded=indexed(value);
 if(!value||/^\d{2}\/\d{2}\/\d{4}\b/.test(value))return '';
 if(/name of vessel|nome da embarcacao|type of vessel|registration number|numero de inscricao|hull number|esporte e recreio/.test(folded))return '';
 if(value.split(/\s+/).every(word=>word.replace(/[^a-z0-9]/gi,'').length<=2))return '';
 return value;
}
function personName(raw){
 const value=nameValue(String(raw).replace(/^\s*nome\s*:\s*/i,''));
 return /esporte|recreio|navegac|embarcac|proprietario|inscricao|activity/.test(indexed(value))?'':value;
}
function registrationValue(raw){
 const token=clip(raw,80).split(/\s+/)[0]||'';
 if(/^\d{3}[A-Za-z]\d{8,14}$/.test(token))return token.toUpperCase();
 if(/^\d{6,12}(?:-\d)?$/.test(token)&&!token.startsWith('0'))return token;
 return '';
}
function regimeOf(text){
 const folded=indexed(text);
 return regimes.find(([,re])=>re.test(folded))?.[0]||'';
}
export function readVesselDocument(text){
 const blank=empty();
 if(typeof text!=='string')return blank;
 const clean=text.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g,'');
 if(clean.trim().length<8)return blank;
 const folded=indexed(clean);
 const name=nameValue(firstValue(clean,['nome da embarcacao','nome do barco','nome da lancha','name of vessel']));
 const registrationRaw=firstValue(clean,['numero de inscricao','n de inscricao','registration number','numero do registro','inscricao','registro']);
 const registration=registrationValue(registrationRaw)||looseRegistration(folded);
 const build_year=yearValue(fieldValue(clean,/ano(?:\s+\S+){0,3}\s+constru\S*|year(?:\s+\S+){0,3}\s+build|ano de fabricacao|ano-modelo|ano modelo/)||firstValue(clean,['ano']));
 const typeRaw=firstValue(clean,['tipo da embarcacao','tipo de embarcacao','type of vessel','tipo']);
 const vessel_type=canonType(typeRaw)||canonType(folded);
 const makerRaw=firstValue(clean,['fabricante / estaleiro','estaleiro','fabricante','marca']);
 const manufacturer=makerValue(makerRaw);
 const modelRaw=firstValue(clean,['modelo']);
 const model=modelValue(modelRaw);
 const capacity=capacityValue(firstValue(clean,['capacidade maxima','capacidade','lotacao','numero de passageiros','number of passengers','passageiros'])||fieldValue(clean,/numero(?:\s+\S+){0,2}\s+passageir\S*|number(?:\s+\S+){0,2}\s+passenger\S*/));
 const hullRaw=firstValue(clean,['numero do casco','no do casco','n do casco','hull number','hin/cin','hin','cin','casco'])||fieldValue(clean,/n\S?\s+do\s+casco/);
 const hull_number=hullValue(hullRaw)||hullFallback(folded);
 const owner_name=ownerName(clean);
 const owner_phone=phoneValue(firstValue(clean,['whatsapp','celular','telefone','fone','tel']));
 const emailRaw=firstValue(clean,['e-mail','email']);
 const owner_email=(emailRaw.match(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/)||[])[0]?.slice(0,254)||'';
 return {name,registration,vessel_type,manufacturer,model,build_year,capacity,hull_number,regulatory_regime:regimeOf(clean),owner_name,owner_phone,owner_email};
}
function rowsOf(items){
 const rows=[];
 for(const item of items){
  const text=String(item.text??'').trim();
  if(!text||/^minuta$/i.test(text))continue;
  const y=Number(item.y)||0,x=Number(item.x)||0,w=Number(item.w)||Math.max(12,text.length*7),h=Number(item.h)||12;
  let row=rows.find(r=>Math.abs(r.y-y)<=Math.max(8,Math.min(r.h,h)*0.85)&&h<=r.h*2.2&&r.h<=h*2.2);
  if(!row){row={y,h,items:[]};rows.push(row);}
  row.items.push({text,x,y,w,h});
 }
 for(const row of rows)row.items.sort((a,b)=>a.x-b.x);
 return rows.sort((a,b)=>a.y-b.y);
}
function labelsIn(row){
 const specs=[['registration',/numero de inscricao|registration number/],['vessel_type',/tipo da embarcacao|tipo de embarcacao|type of vessel/],['name',/nome da embarcacao|name of vessel/],['build_year',/ano(?:\s+\S+){0,3}\s+constru\S*|year(?:\s+\S+){0,3}\s+build/],['capacity',/numero(?:\s+\S+){0,2}\s+passageir\S*|number(?:\s+\S+){0,2}\s+passenger\S*/],['hull_number',/n\S?\s+do\s+casco|numero\s+do\s+casco|hull\s+number/],['owner_name',/\bnome\b/]];
 let acc='';
 const spans=[];
 for(const word of row.items){
  if(acc)acc+=' ';
  const start=acc.length;
  acc+=word.text;
  spans.push({start,end:acc.length,word});
 }
 const folded=indexed(acc);
 const found=[];
 for(const [field,re] of specs){
  const pattern=new RegExp(re.source,'g');
  let match;
  while((match=pattern.exec(folded))){
   if(field==='owner_name'&&/^\s*(?:da|do|de)\b/.test(folded.slice(match.index+match[0].length,match.index+match[0].length+12)))continue;
   const covered=spans.filter(span=>span.end>match.index&&span.start<match.index+match[0].length);
   if(!covered.length)continue;
   const first=covered[0].word,last=covered.at(-1).word;
   const heights=covered.map(span=>span.word.h).sort((a,b)=>a-b);
   const ys=covered.map(span=>span.word.y).sort((a,b)=>a-b);
   found.push({field,x:first.x,y:ys[Math.floor((ys.length-1)/2)]||row.y,h:heights[Math.floor((heights.length-1)/2)]||row.h,w:last.x+last.w-first.x,inline:acc.slice(match.index+match[0].length)});
  }
 }
 return found;
}
function wordsFor(label,items,labels){
 const covered=(word)=>labels.some(item=>word.x+word.w>item.x+2&&word.x<item.x+item.w-2&&Math.abs(word.y-item.y)<=item.h*0.7);
 const sameRow=items.filter(word=>Math.abs(word.y-label.y)<=Math.max(6,label.h*0.65)&&word.x>=label.x+label.w-4&&word.x<=label.x+label.w+420&&!covered(word));
 const below=items.filter(word=>word.y>label.y+Math.max(4,label.h*0.45)&&word.y<label.y+Math.max(label.h*4,48)&&word.x+word.w>label.x-8&&word.x<label.x+Math.max(label.w,40)+36&&word.h<=label.h*2.4&&!covered(word));
 const take=pool=>{
  const chosen=[];
  for(const word of pool.filter(word=>/[a-z0-9]/i.test(word.text)).sort((a,b)=>a.x-b.x)){
   if(chosen.length&&word.x-(chosen.at(-1).x+chosen.at(-1).w)>42)break;
   chosen.push(word);
  }
  return chosen.map(word=>word.text).join(' ').trim();
 };
 const beside=take(sameRow);
 const under=take(below);
 const labelish=/inscricao|embarcacao|constru|passageir|casco|vessel|registration|passenger|hull|proprietario|validade|expiration|activity|navegac/.test(indexed(beside));
 const numeric=label.field==='build_year'||label.field==='capacity'||label.field==='registration'||label.field==='hull_number';
 if(under&&(!beside||labelish||(numeric&&!/\d/.test(beside))))return under;
 return beside||under;
}
export function readVesselLayout(items){
 if(!Array.isArray(items)||!items.length)return empty();
 const words=items.map(item=>({text:String(item?.text??'').replace(/\s+/g,' ').trim(),x:Number(item?.x)||0,y:Number(item?.y)||0,w:Number(item?.w)||0,h:Number(item?.h)||12})).filter(item=>item.text&&!/^minuta$/i.test(item.text));
 if(!words.length)return empty();
 const rows=rowsOf(words);
 const labels=rows.flatMap(labelsIn);
 const read=empty();
 for(const label of labels){
  if(read[label.field])continue;
  const inline=label.inline.match(/^\s*[:\-]\s*(\S.*?)\s*$/);
  const raw=(inline&&!blankish(inline[1])?inline[1].split(/\s{2,}|\s+(?=cpf\b|cnpj\b)/i)[0]:wordsFor(label,words,labels))||'';
  if(blankish(raw))continue;
  if(label.field==='build_year')read.build_year=yearValue(raw);
  else if(label.field==='capacity')read.capacity=capacityValue(raw);
  else if(label.field==='vessel_type')read.vessel_type=canonType(raw);
  else if(label.field==='registration')read.registration=registrationValue(raw);
  else if(label.field==='hull_number')read.hull_number=hullValue(raw);
  else if(label.field==='name')read.name=nameValue(raw);
  else if(label.field==='owner_name')read.owner_name=personName(raw);
 }
 const text=rows.map(row=>row.items.map(item=>item.text).join(' ')).join('\n');
 const parsed=readVesselDocument(text);
 for(const key of Object.keys(read))if(!read[key]&&parsed[key])read[key]=parsed[key];
 if(!read.hull_number)read.hull_number=hullFallback(indexed(text));
 if(!read.regulatory_regime)read.regulatory_regime=regimeOf(text);
 return read;
}
export function mergeVesselReads(list){
 const out=empty();
 for(const read of list){if(!read)continue;for(const key of Object.keys(out))if(!out[key]&&read[key])out[key]=read[key];}
 return out;
}
