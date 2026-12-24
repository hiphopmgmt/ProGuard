export const vesselTypes=['Lancha','Jet ski','Moto aquática','Catamarã','Veleiro','Barco','Bote','Iate','Escuna','Caiaque','Banana boat'];
export const manufacturers=['Fibrafort','Focker','Schaefer','Intermarine','Real Power Boats','NX Boats','Coral','Phantom','Cimitarra','FS Yachts','Ventura','Armatti','Sessa','Sea-Doo','Yamaha','Kawasaki','BRP','Mestra','Triton'];
export const models=['Focker 240','Focker 255','Focker 272','Focker 305','Focker 330','Phantom 300','Phantom 360','Phantom 400','Schaefer 375','Schaefer 510','NX 250','NX 290','NX 340','Coral 21','Coral 27','Cimitarra 340','Cimitarra 440','Sea-Doo GTI','Sea-Doo GTX','Sea-Doo RXT','Yamaha VX','Yamaha FX','Kawasaki STX','Intermarine 440','Intermarine 600','Real 260','Real 310','Fibrafort Focker 255'];
const regimes=[['NORMAM-211 — Esporte e recreio',/\bnormam[-\s]?211\b|\besporte\s+e?\s*recreio\b/],['NORMAM-212 — Moto aquática',/\bnormam[-\s]?212\b/],['NORMAM-202 — Navegação interior comercial',/\bnormam[-\s]?202\b/],['NORMAM-201 — Mar aberto comercial',/\bnormam[-\s]?201\b/]];
const empty=()=>({name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',capacity:'',hull_number:'',regulatory_regime:'',owner_name:'',owner_phone:'',owner_email:'',length_m:'',beam_m:'',gross_tonnage:'',passenger_limit:'',crew_limit:'',engine_count:'',propulsion:'',hull_material:'',navigation_area:'',activity:'',title_expiry:'',registration_date:'',jurisdiction:'',motor_1_brand:'',motor_1_power_hp:'',motor_1_serial:'',motor_2_brand:'',motor_2_serial:'',motor_3_brand:'',motor_3_serial:'',motor_4_brand:'',motor_4_serial:'',hull_color:''});
const clip=(s,n)=>{const cleaned=s.replace(/[|;]+/g,' ').replace(/[.:,]+$/,'').trim();const cut=cleaned.search(/\s{2,}/);return (cut>0?cleaned.slice(0,cut):cleaned).replace(/\s+/g,' ').trim().slice(0,n);};
const escape=s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
const digits=s=>s.replace(/\D/g,'');
const blankish=s=>!s.trim()||/^[\s*.x×/\\|-]+$/i.test(s.trim());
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
 else if((tail().split('\n')[0]??'').replace(/[/\s|]+/g,''))return '';
 let rest=tail();
 if(!(rest.split('\n')[0]??'').trim()){
  const gap=rest.match(/^[ \t]*\n+[ \t]*/);
  if(!gap)return '';
  i+=gap[0].length;
  rest=tail();
 }
 for(let hop=0;hop<3;hop++){
  const line=rest.split('\n')[0]??'';
  const cut=line.search(/\s{2,}|\s+(?=numero de |tipo d|nome da |ano de |data de |area de |registration number|type of vessel|name of vessel|year of build)/);
  const size=cut>0?cut:line.length;
  const value=clip([...original].slice(i,i+size).join(''),160);
  const foldedValue=indexed(value);
  const labelLine=!value||blankish(value)||/numero de inscricao|tipo da embarcacao|nome da embarcacao|registration number|type of vessel|name of vessel|year of build|hull material|expiration date|quantity of|number of |serial number|manufacturer|type of propulsion/.test(foldedValue);
  if(!labelLine)return value;
  const gap=rest.slice(line.length).match(/^\n+[ \t]*/);
  if(!gap)return '';
  i+=line.length+gap[0].length;
  rest=tail();
 }
 return '';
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
 const coded=folded.replace(/\b(\d{3})[il]([a-z]\d{8,14})\b/g,'$1$2').match(/\b\d{3}[a-z]\d{8,14}\b/);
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
  const named=section.match(/nom[ei]\s*[:;]\s*([^\n]+)/i);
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
 const value=clip(raw,80);
 const token=(value.match(/\b[A-Za-z]{2}[A-Za-z0-9-]{6,}\b/)||[])[0]||value;
 const hull=token.toUpperCase();
 return hull&&!blankish(hull)&&/\d/.test(hull)&&/[A-Z]/.test(hull)&&!/MOTOR|SERIE|POTENCIA|FABRICANTE|INSCRICAO/.test(hull)?hull:'';
}
function hullFallback(folded){
 const found=folded.match(/\bbr[a-z0-9]{8,16}\b/g)||[];
 return (found.find(item=>/\d/.test(item)&&/[a-z]/.test(item))||'').toUpperCase();
}
function nameValue(raw){
 const value=clip(raw,160);
 const folded=indexed(value);
 if(!value||/^\d{2}\/\d{2}\/\d{4}\b/.test(value))return '';
 if(/^(?:endereco|bairro|cidade|estado|cep|cpf|cnpj|nome|numero|proprietario|fabricante)\s*:|name of vessel|nome da embarcacao|type of vessel|registration number|numero de inscricao|hull number|esporte e recreio|motor\s*\/?\s*serie|potencia|nome fabricante/.test(folded))return '';
 if(value.split(/\s+/).every(word=>word.replace(/[^a-z0-9]/gi,'').length<=2))return '';
 if(/\b[a-z]{2}\d{4,}\b/i.test(value)||/\b\d{3}[a-z]\d{8,}\b/i.test(value))return '';
 return value.replace(/[~|]+/g,' ').replace(/\s+/g,' ').trim();
}
function personName(raw){
 const value=nameValue(String(raw).replace(/^\s*nom[ei]\s*[:;]\s*/i,''));
 if(/[#*]/.test(value)||value.replace(/[^a-z]/gi,'').length<5)return '';
 return /esporte|recreio|navegac|embarcac|proprietario|inscricao|activity/.test(indexed(value))?'':value;
}
function registrationValue(raw){
 // Registration codes can be split across OCR tokens. Only join pieces
 // at the start of a labeled value, never neighboring personal IDs.
 const line=String(raw).trim().replace(/^[|:\s]+/,'').replace(/[–—]/g,'-');
 if(/^\d{3}\.\d{3}\.\d{3}-\d\d\b/.test(line))return '';
 const repaired=line.replace(/[^0-9a-z]+/gi,' ').replace(/\b(\d{3})[il]([a-z]\d{8,14})\b/i,'$1$2');
 const letter=repaired.match(/\b\d{3}[a-z]\d{8,14}\b/i)?.[0]||'';
 const match=letter?[letter]:line.match(/^(?:\d[. \t]*){3}(?:[a-z][ \t]*)?\d(?:[. \t]*\d)*(?:\s*-\s*\d)?(?=$|[\s|,;])/i);
 if(!match)return '';
 const token=match[0].replace(/[.\s]/g,'');
 if(/^\d{3}[A-Za-z]\d{8,14}$/.test(token))return token.toUpperCase();
 if(/^\d{6,12}(?:-\d)?$/.test(token))return token;
 return '';
}
function decimalValue(raw,max){
 const match=String(raw).replace(/(\d),(\d)/g,'$1.$2').match(/\b\d{1,4}(?:\.\d{1,3})?\b/);
 if(!match)return '';
 const n=Number(match[0]);
 return n>0&&n<=max?match[0]:'';
}
function countValue(raw,max){
 const match=String(raw).match(/\b\d{1,3}\b/);
 if(!match)return '';
 const n=Number(match[0]);
 return Number.isInteger(n)&&n>=0&&n<=max?String(n):'';
}
function isoDate(raw){
 const match=String(raw).match(/\b(\d{2})\/(\d{2})\/(\d{4})\b/);
 if(!match)return '';
 const day=Number(match[1]),month=Number(match[2]),year=Number(match[3]);
 const date=new Date(Date.UTC(year,month-1,day));
 return date.getUTCFullYear()===year&&date.getUTCMonth()===month-1&&date.getUTCDate()===day?match[3]+'-'+match[2]+'-'+match[1]:'';
}
function plainValue(raw){
 const value=clip(String(raw),160);
 const folded=indexed(value);
 return !value||blankish(value)||value.includes('/')||/numero de |tipo da |nome da |registration number|type of vessel|name of vessel|year of build|expiration date|serial number|place of issue|date of issue|quantidade|quantity of|number of /.test(folded)?'':value;
}
function shortText(raw){
 const value=plainValue(raw);
 return !value||value.split(/\s+/).length>4?'':value;
}
function propulsionValue(raw){
 const value=shortText(raw);
 return /\bmotor\b|\bvela\b|\bremo\b|\bmisto\b|\bsail\b/.test(indexed(value))?value:'';
}
function materialValue(raw){
 const found=String(raw).match(/fibra de vidro|alum[ií]nio|a[cç]o|madeira|infl[aá]vel|borracha|carbono|steel|aluminum|wood/i);
 return found?found[0].replace(/\s+/g,' ').trim():'';
}
function areaValue(raw){
 const value=shortText(raw);
 return /navegac|interior|mar aberto|costeir|abrigad/.test(indexed(value))?value:'';
}
function brandValue(raw){
 const text=String(raw).trim();
 const folded=indexed(text);
 if(!text||/marca|modelo|brand|model|fabricante|manufacturer|serial|serie|motor|engine/.test(folded))return '';
 const words=text.split(/\s+/);
 const first=(words[0]||'').replace(/[^A-Za-z]/g,'');
 if(!/^[A-Z]{4,16}$/.test(first)||!/[AEIOU]/.test(first)||new Set(first).size<3||words.length>4||words.slice(1).some(word=>word.replace(/[^A-Za-z]/g,'').length>4))return '';
 if(['CHECK','AREA','LOCAL','DATA','NOME','TIPO','CASCO','HULL','CODE','CODES','GOOGLE','APPLE','FIBRA','VIDRO','BRASIL','TITULO','ISSUE','DATE','YEAR','BUILD','VESSEL','PLACE','OWNER','NAME','NUMBER','TYPE','QUANTITY','NAVIGATION','ACTIVITY'].includes(first))return '';
 return first;
}
function serialValue(raw){
 const token=(String(raw).match(/[A-Za-z0-9](?:[A-Za-z0-9]*-){0,3}[A-Za-z0-9]{4,}/)||[])[0]||'';
 return token&&/[A-Za-z]/.test(token)&&/\d/.test(token)&&!/^BR/i.test(token)&&!/serie|serial|motor|engine/.test(indexed(token))?token.slice(0,80):'';
}
function engineBlocks(original){
 const lines=String(original).split(/\n/);
 const folded=lines.map(indexed);
 const starts=[];
 folded.forEach((line,index)=>{
  const nums=[...line.matchAll(/\b(?:motor|engine)\s*([1-4])\b/g)].map(match=>match[1]);
  if(nums.length)starts.push({n:nums.length===1?nums[0]:String(starts.length+1),index});
 });
 const out={};
 for(let i=0;i<starts.length;i++){
  const slice=lines.slice(starts[i].index+1,(starts[i+1]?.index??starts[i].index+8));
  const brand=slice.map(brandValue).find(Boolean)||'';
  const serialAt=slice.findIndex(line=>/serie|serial/.test(indexed(line)));
  const serial=(serialAt>=0?slice.slice(serialAt+1,serialAt+3):[]).map(serialValue).find(Boolean)||'';
  const slot=starts[i].n;
  if(brand)out['motor_'+slot+'_brand']=brand;
  if(serial)out['motor_'+slot+'_serial']=serial;
 }
 return out;
}
const wordSet=list=>new Set(list.split(' ').map(word=>indexed(word).replace(/[^a-z0-9]/g,'')));
const colorWords=wordSet('branco branca preto preta azul vermelho vermelha verde amarelo amarela cinza cinzento cinzenta prata prateado prateada laranja bege marrom dourado dourada vinho rosa roxo roxa grafite chumbo areia creme gelo champanhe champagne bordo turquesa coral perola marfim grena caqui oliva palha white black blue red green yellow gray grey silver orange beige brown gold pink purple navy cream ivory graphite burgundy wine');
const colorModifiers=wordSet('marinho marina claro clara escuro escura metalico metalica perolado perolada fosco fosca brilhante nacarado metalizado metalizada pastel off light dark metallic');
const colorJoins=wordSet('e com de do da and with');
const colorBlocked=wordSet('casco hull color colour cor embarcacao material fabricante modelo marca motor serie serial titulo vessel name');
const colorSwatch={branco:'#f5f6f7',branca:'#f5f6f7',white:'#f5f6f7',gelo:'#f7f5f2',creme:'#f3ead3',cream:'#f3ead3',marfim:'#f3ead3',ivory:'#f3ead3',perola:'#f4efe6',champagne:'#e8dcc4',champanhe:'#e8dcc4',preto:'#2b2b2b',preta:'#2b2b2b',black:'#2b2b2b',azul:'#1d4e89',blue:'#1d4e89',vermelho:'#9f2d2d',vermelha:'#9f2d2d',red:'#9f2d2d',vinho:'#6e2430',bordo:'#6e2430',grena:'#6e2430',burgundy:'#6e2430',wine:'#6e2430',verde:'#1f7a4d',green:'#1f7a4d',oliva:'#6b7032',amarelo:'#d7b13a',amarela:'#d7b13a',yellow:'#d7b13a',palha:'#e6d7a2',laranja:'#e07a2f',orange:'#e07a2f',coral:'#e07a5f',rosa:'#d47a9a',pink:'#d47a9a',roxo:'#5c3d8f',roxa:'#5c3d8f',purple:'#5c3d8f',marrom:'#6b4423',brown:'#6b4423',bege:'#d9c7a3',beige:'#d9c7a3',areia:'#c2b280',caqui:'#b7a36a',dourado:'#c4a35a',dourada:'#c4a35a',gold:'#c4a35a',prata:'#b7bcc4',prateado:'#b7bcc4',prateada:'#b7bcc4',silver:'#b7bcc4',grafite:'#4e555d',chumbo:'#4e555d',graphite:'#4e555d',cinza:'#9aa3ad',cinzento:'#9aa3ad',cinzenta:'#9aa3ad',gray:'#9aa3ad',grey:'#9aa3ad',turquesa:'#2a9d8f',navy:'#0c2340'};
const colorPhrases=[['azul marinho','#0c2340'],['navy blue','#0c2340'],['off white','#f7f5f2']];
const neutralHex='#e4e4e4';
function colorKey(word){return indexed(word).replace(/[^a-z0-9]/g,'');}
function colorPhrase(text){
 const words=text.split(/[\s-]+/).map(colorKey).filter(Boolean);
 if(!words.length||words.length>4)return false;
 if(words.some(word=>colorBlocked.has(word)||(!colorWords.has(word)&&!colorModifiers.has(word)&&!colorJoins.has(word))))return false;
 return words.some(word=>colorWords.has(word));
}
function hullColorValue(raw){
 const value=clip(String(raw??''),40);
 if(!value||blankish(value))return '';
 const parts=value.split('/').map(part=>part.trim()).filter(Boolean);
 if(!parts.length||parts.length>2||!parts.every(colorPhrase))return '';
 return value;
}
function hullColorFrom(clean){
 const labeled=fieldValue(clean,/\bcor do casco\b|\bcor da embarcacao\b|\bcor do barco\b|\bhull colou?r\b|\bcolou?r of the hull\b/);
 if(labeled)return hullColorValue(labeled);
 return hullColorValue(firstValue(clean,['cor do casco','cor da embarcacao','cor do barco','hull color','hull colour','color of the hull','colour of the hull']));
}
export function hullPaint(value){
 if(!hullColorValue(value))return {hex:neutralHex,known:false};
 const phrase=' '+indexed(String(value)).replace(/[^a-z0-9]+/g,' ').replace(/\s+/g,' ').trim()+' ';
 const named=colorPhrases.find(([name])=>phrase.includes(' '+name+' '));
 if(named)return {hex:named[1],known:true};
 const word=phrase.trim().split(' ').find(item=>colorSwatch[item]);
 return word?{hex:colorSwatch[word],known:true}:{hex:neutralHex,known:false};
}
function titleFields(clean){
 const passengers=fieldValue(clean,/numero(?:\s+\S+){0,2}\s+passageir\S*|number(?:\s+\S+){0,2}\s+passenger\S*/)||firstValue(clean,['numero de passageiros','passageiros']);
 return {
  length_m:decimalValue(fieldValue(clean,/comprimento|\blength\b/)||firstValue(clean,['comprimento','length']),200),
  beam_m:decimalValue(fieldValue(clean,/\bboca\b|breadth/)||firstValue(clean,['boca','breadth']),80),
  gross_tonnage:decimalValue(fieldValue(clean,/arqueacao bruta|\bab\s*\/\s*gt\b/)||firstValue(clean,['ab / gt','ab/gt','arqueacao bruta']),5000),
  passenger_limit:countValue(passengers,500),
  crew_limit:countValue(fieldValue(clean,/numero(?:\s+\S+){0,2}\s+tripulant\S*|number(?:\s+\S+){0,2}\s+crew\S*/)||firstValue(clean,['numero de tripulantes','tripulantes']),100),
  engine_count:countValue(fieldValue(clean,/quantidade de motores|quantity of engines/)||firstValue(clean,['quantidade de motores','quantity of engines']),12),
  propulsion:propulsionValue(fieldValue(clean,/tipo de propulsao|type of propulsion/)||firstValue(clean,['tipo de propulsao','propulsao'])),
  hull_material:materialValue(fieldValue(clean,/material\s+\S+\s+casco|hull material/)||firstValue(clean,['material do casco','hull material'])),
  hull_color:hullColorFrom(clean),
  navigation_area:areaValue(fieldValue(clean,/area de navegacao|navigation area/)||firstValue(clean,['area de navegacao','navigation area'])),
  activity:shortText(fieldValue(clean,/\batividade\b|\bactivity\b/)||firstValue(clean,['atividade','activity'])),
  title_expiry:isoDate(fieldValue(clean,/data de validade|expiration date/)||firstValue(clean,['data de validade','expiration date'])),
  registration_date:isoDate(fieldValue(clean,/data de emissao|oata de emissao|date of issu/)||firstValue(clean,['data de emissao','date of issue'])),
  jurisdiction:shortText(fieldValue(clean,/local de emissao|place of issue/)||firstValue(clean,['local de emissao','place of issue'])),
  motor_1_brand:'',motor_1_power_hp:'',motor_1_serial:'',motor_2_brand:'',motor_2_serial:'',motor_3_brand:'',motor_3_serial:'',motor_4_brand:'',motor_4_serial:'',
  ...engineBlocks(clean)
 };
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
 const labeled=folded.match(/(?:n(?:umero|[o.]?)?\s*(?:d[ae]\s*)?)?\binscricao\b(?:\s*(?:\/|\|)\s*(?:registration number|registro))?\s*[:–-]?\s*(\d[^\n]*)/);
 const registration=registrationValue(labeled?.[1]||'')||registrationValue(registrationRaw)||looseRegistration(folded);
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
 return {name,registration,vessel_type,manufacturer,model,build_year,capacity,hull_number,regulatory_regime:regimeOf(clean),owner_name,owner_phone,owner_email,...titleFields(clean)};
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
 const specs=[['registration',/(?:numero|no?\.?)\s+(?:d[ae]\s+)?inscricao|registration number|^inscricao\b/],['vessel_type',/tipo da embarcacao|tipo de embarcacao|type of vessel/],['name',/nome da embarcacao|name of vessel/],['build_year',/ano(?:\s+\S+){0,3}\s+constru\S*|year(?:\s+\S+){0,3}\s+build/],['capacity',/numero(?:\s+\S+){0,2}\s+passageir\S*|number(?:\s+\S+){0,2}\s+passenger\S*/],['crew_limit',/numero(?:\s+\S+){0,2}\s+tripu\S*|number(?:\s+\S+){0,2}\s+crew\S*/],['length_m',/comprimento|\blength\b/],['beam_m',/\bboca\b|breadth/],['gross_tonnage',/arqueacao bruta|\bab\s*\/\s*gt\b/],['engine_count',/quantidade de motores|quantity of engines/],['propulsion',/tipo de propulsao|type of propulsion|propulsao|propulsion/],['hull_material',/material\s+\S+\s+casco|hull material/],['hull_color',/\bcor do casco\b|\bcor da embarcacao\b|\bcor do barco\b|\bhull colou?r\b|\bcolou?r of the hull\b/],['navigation_area',/area de navegacao|navigation area/],['activity',/\batividade\b|\bactivity\b/],['title_expiry',/data de validade|expiration date/],['registration_date',/data de emissao|oata de emissao|date of issu/],['jurisdiction',/local de emissao|place of issue/],['hull_number',/n\S?\s+do\s+casco|numero\s+do\s+casco|hull\s+number/],['owner_name',/\bnome\b/]];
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
 const under=take(rowsOf(below)[0]?.items||[]);
 if(label.field==='name'&&under)return under;
 const labelish=/inscricao|embarcacao|constru|passageir|casco|vessel|registration|passenger|hull|proprietario|validade|expiration|activity|navegac|propulsion|material/.test(indexed(beside));
 const numeric=label.field==='build_year'||label.field==='capacity'||label.field==='registration'||label.field==='hull_number'||label.field==='length_m'||label.field==='beam_m'||label.field==='gross_tonnage'||label.field==='engine_count'||label.field==='crew_limit';
 if(under&&(!beside||labelish||(numeric&&!/\d/.test(beside))))return under;
 return beside||under;
}
function linesBelow(label,items,labels){
 const covered=(word)=>labels.some(item=>word.x+word.w>item.x+2&&word.x<item.x+item.w-2&&Math.abs(word.y-item.y)<=item.h*0.7);
 const pool=items.filter(word=>word.y>label.y+Math.max(4,label.h*0.45)&&word.y<label.y+Math.max(label.h*8,110)&&word.x+word.w>label.x-8&&word.x<label.x+Math.max(label.w,40)+36&&word.h<=label.h*2.4&&!covered(word));
 return rowsOf(pool).slice(0,4).map(row=>row.items.map(item=>item.text).join(' ').trim()).filter(line=>line&&!blankish(line));
}
function storeField(read,field,raw){
 if(!raw||blankish(raw))return false;
 if(field==='build_year'){const year=yearValue(raw);if(!year)return false;read.build_year=year;return true;}
 if((field==='capacity'||field==='crew_limit')&&/^[oO]$/.test(raw.trim()))raw='0';
 if(field==='capacity'){const people=countValue(raw,500),cap=capacityValue(raw);if(cap)read.capacity=cap;if(people)read.passenger_limit=people;return Boolean(cap||people);}
 if(field==='crew_limit'||field==='engine_count'){if(field==='engine_count'&&/motor|engine/i.test(raw))return false;const count=countValue(raw,field==='engine_count'?12:100);if(!count)return false;read[field]=count;return true;}
 if(field==='length_m'||field==='beam_m'||field==='gross_tonnage'){const size=decimalValue(raw,field==='beam_m'?80:field==='gross_tonnage'?5000:200);if(!size)return false;read[field]=size;return true;}
 if(field==='title_expiry'||field==='registration_date'){const date=isoDate(raw);if(!date)return false;read[field]=date;return true;}
 if(field==='vessel_type'){const type=canonType(raw);if(!type)return false;read.vessel_type=type;return true;}
 if(field==='registration'){const code=registrationValue(raw);if(!code)return false;read.registration=code;return true;}
 if(field==='hull_number'){const hull=hullValue(raw);if(!hull)return false;read.hull_number=hull;return true;}
 if(field==='hull_color'){const color=hullColorValue(raw);if(!color)return false;read.hull_color=color;return true;}
 if(field==='name'){const next=nameValue(raw);if(!next||canonType(next))return false;read.name=next;return true;}
 if(field==='owner_name'){const person=personName(raw);if(!person)return false;read.owner_name=person;return true;}
 const text=field==='propulsion'?propulsionValue(raw):field==='hull_material'?materialValue(raw):field==='navigation_area'?areaValue(raw):shortText(raw);
 if(!text)return false;read[field]=text;return true;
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
  const candidates=[];
  if(inline&&!blankish(inline[1]))candidates.push(inline[1].split(/\s{2,}|\s+(?=cpf\b|cnpj\b)/i)[0]);
  const direct=wordsFor(label,words,labels);
  if(direct)candidates.push(direct);
  const lines=linesBelow(label,words,labels);
  for(const line of (label.field==='registration'?lines.slice(0,1):lines))if(!candidates.includes(line))candidates.push(line);
  candidates.some(raw=>storeField(read,label.field,raw));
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

// Older TIEM cards have boxed captions above each value on the left and
// colon-separated particulars on the right. Match captions, never absolute
// pixel positions. OCR reading order can interleave both halves of the card.
export function readSmallCraftCard(items){
 const words=items.filter(w=>/[\p{L}\d]/u.test(w.text)&&w.h>0);
 if(!words.length)return null;
 const scale=words.map(w=>w.h).sort((a,b)=>a-b)[Math.floor(words.length/2)];
 const clean=words.filter(w=>w.h<scale*2.3);
 // Group by baseline so accents and small capitals stay on the same row.
 const lines=[];
 for(const w of clean.sort((a,b)=>(a.y+a.h)-(b.y+b.h))){
  const row=lines.at(-1);
  if(row&&w.y+w.h-row[0].y-row[0].h<scale*.65)row.push(w);
  else lines.push([w]);
 }
 for(const row of lines)row.sort((a,b)=>a.x-b.x);
 const join=parts=>parts.map(w=>w.text).join(' ');
 const captions=lines.map(row=>indexed(join(row))).join('\n');
 const key=captions.replace(/[^a-z0-9]/g,'');
 if(!/embarcacaomiuda/.test(key)&&
    !(/nomefabricante|qtddepassageiros|datainscricao|tipodepropulsao/.test(key)&&/construtor|predominante|caracteristicasdocasco|coproprietario/.test(key)))return null;
 const fields=empty();
 const ownerLines=[];
 const mid=w=>w.x+w.w/2;
 const labels=[
  ['name',/n[o0]me\s*d[ae]\s*embarc[a4]ca[o0]/],
  ['registration',/\bn[o.]?\s*de\s*inscrica[o0]/],
  ['registration_date',/data\s*(?:de\s*)?ins\s*cricao/],
  ['title_expiry',/\bv[i]?\s*alidade\b/],
  ['vessel_type',/tipo\s*d[ae]\s*embarcacao/],
  ['propulsion',/tipo\s*de\s*propulsao/],
  ['motor_1_power_hp',/potencia\s*\(hp\)/],
  ['motor_1_serial',/\b1[o0.]?\s*motor\s*[/ -]?\s*serie|motor\s*[/ -]\s*serie/],
  ['motor_1_brand',/nome\s*fabricante/],
  ['capacity',/\b(?:qtd\.?\s*(?:de\s*)?|numero de )passageiros/],
  ['crew_limit',/\b(?:qtd\.?\s*(?:de\s*)?|numero de )tripulantes/],
  ['navigation_area',/area de navegacao/],
  ['activity',/atividade\s*\/\s*servico/]
 ];
 for(const row of lines){
  const text=indexed(join(row));
  for(const [field,pattern] of labels){
   const match=text.match(pattern);
   if(!match||fields[field])continue;
   let offset=0;
   const span=row.filter(w=>{
    const start=offset;offset+=w.text.length+1;
    return start<match.index+match[0].length&&offset-1>match.index;
   });
   if(!span.length)continue;
   const left=span[0].x,right=span.at(-1).x+span.at(-1).w,center=(left+right)/2;
   const bottom=Math.max(...span.map(w=>w.y+w.h));
   const radius=field==='name'?Math.max(10*scale,right-left):Math.max(2*scale,(right-left)*.7);
   const pool=clean.filter(w=>w.y>=bottom-.32*scale&&w.y<bottom+1.65*scale&&Math.abs(mid(w)-center)<radius);
   const below=rowsOf(pool)[0]?.items;
   if(!below)continue;
   let value=join(below).trim();
   if(field==='name'){
    if(Math.abs((below[0].x+below.at(-1).x+below.at(-1).w)/2-center)>scale*3||
       /[:/]|propuls|fabricante|proprietario|endereco|cidade|validade|inscricao|motor|passageiro|tripulante|tipo da/.test(indexed(value)))continue;
   }
   if(field==='motor_1_power_hp'){fields[field]=decimalValue(value,10000);continue;}
   if(field==='motor_1_brand'){fields[field]=brandValue(value);continue;}
   if(field==='motor_1_serial'){fields[field]=serialValue(value);continue;}
   if(field==='registration_date'||field==='title_expiry')value=value.replace(/^(\d\d)\/?(\d\d)\/?(\d{4})$/,'$1/$2/$3');
   storeField(fields,field,value);
  }
 }
 // The owner block starts to the right of the vessel caption. It ends
 // before co-ownership, even when the OCR output interleaves other rows.
 const owner=clean.find(w=>/^proprietario$/.test(indexed(w.text)));
 const ownerLabel=owner&&clean.find(w=>/^nome:?$/i.test(w.text)&&w.y>owner.y+owner.h*.5&&w.y<owner.y+scale*3&&Math.abs(mid(w)-mid(owner))<scale*26);
 if(ownerLabel){
  for(const row of lines){
   const part=row.filter(w=>w.y>owner.y+owner.h*.5&&w.y<owner.y+scale*12&&mid(w)>ownerLabel.x-scale*3);
   const raw=join(part);
   if(/co[- ]?proprietario|caracteristicas do casco/.test(indexed(raw)))break;
   const label=indexed(raw).match(/\b(nom[ei]|cpf\s*[/i]?\s*cnpj|pf\s*[/i]?\s*cnpj|endereco)\s*[:;]/);
   if(!label)continue;
   const value=raw.slice(label.index+label[0].length).trim();
   if(label[1]==='nome'||label[1]==='nomi'){
    if(ownerLines.length)break;
    fields.owner_name=personName(value);
   }
   if(value)ownerLines.push(raw.slice(label.index));
  }
 }
 const inline=[
  ['manufacturer',/\bconstrutor\s*:?\s*/],
  ['build_year',/ano de construcao\s*:?\s*/],
  ['length_m',/comprimento total\s*:?\s*/],
  ['hull_material',/mat(?:erial|\.)?\s*(?:de )?construcao (?:do )?casco\s*:?\s*/],
  ['hull_number',/serie do casco\s*\/\s*chassi\s*:?\s*/],
  ['hull_color',/cor predominante (?:do )?casco\s*:?\s*/]
 ];
 for(const row of lines){
  const text=join(row);
  for(const [field,re] of inline){
   const m=indexed(text).match(re);
   if(!m)continue;
   const raw=text.slice(m.index+m[0].length).trim();
   if(field==='manufacturer'){
    if(/^[\p{L}][\p{L}\d .&-]{1,49}$/u.test(raw))fields[field]=makerValue(raw);
   }else storeField(fields,field,raw);
  }
 }
 if(!fields.motor_1_serial){
  const motor=clean.find(w=>/motor\s*[/]?\s*serie/.test(indexed(w.text)));
  const serial=motor&&clean.filter(w=>w.y>motor.y+motor.h*.4&&w.y<motor.y+motor.h*3.2&&Math.abs(mid(w)-mid(motor))<Math.max(motor.w,scale*6)).map(w=>serialValue(w.text)).find(Boolean);
  if(serial)fields.motor_1_serial=serial;
 }
 if(!fields.hull_color){
  const joined=clean.map(w=>w.text).join(' ');
  const color=joined.match(/\b((?:branca|branco|azul|preta|preto)\s+e\s+(?:branca|branco|azul|preta|preto))\b/i)||joined.match(/\b(branca|branco|azul|preta|preto)\b/i);
  if(color)fields.hull_color=color[1].toUpperCase();
 }
 return {fields,ownerLines};
}
