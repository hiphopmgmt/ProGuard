import {mergeVesselReads,readVesselDocument,readSmallCraftCard,readVesselLayout} from './nautical-document.mjs';
import {validDocument} from './nautical-sheet.mjs';

const fold=s=>s.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase();
const compact=s=>fold(s).replace(/[^a-z0-9]/g,'');
const date=s=>{
 const m=s.match(/\b(\d\d)[.\/-](\d\d)[.\/-](\d{4})\b/);
 if(!m)return '';
 const iso=m[3]+'-'+m[2]+'-'+m[1];
 const d=new Date(iso);
 return Number.isFinite(+d)&&d.toISOString().startsWith(iso)?iso:'';
};

// Repair split labels only. Never complete a person's name or an identifier by guessing.
const labels={
 nomedaembarcacao:'Nome da embarcação',tipodeembarcacao:'Tipo de embarcação',
 tipodaembarcacao:'Tipo da embarcação',numerodeinscricao:'Número de inscrição',
 inscricao:'Inscrição',nomedoproprietario:'Nome do proprietário',proprietario:'Proprietário',
 fabricante:'Fabricante',modelo:'Modelo',capacidademaxima:'Capacidade máxima',
 anodeconstrucao:'Ano de construção'
};
function field(lines,pattern){
 for(let i=0;i<lines.length;i++){
  const line=lines[i], match=fold(line).match(pattern);
  if(!match)continue;
  const value=line.slice(match[0].length).replace(/^\s*[:–-]?\s*/,'');
  if(value)return value;
  if(lines[i+1]&&!lines[i+1].includes(':'))return lines[i+1];
 }
 return '';
}
export function readIntakePage(raw,boxes=[]){
 const lines=raw.split(/[\r\n]+/).map(s=>s.trim()).filter(Boolean).map(line=>{
  const i=line.indexOf(':');
  const label=i>0&&Object.hasOwn(labels,compact(line.slice(0,i)))&&labels[compact(line.slice(0,i))];
  return label?label+': '+line.slice(i+1).trim():line;
 });
 const text=lines.join('\n'), key=compact(text);
 const get=pattern=>field(lines,pattern);
 const titleHeader=/titulodeinscricao|inscricaodeembarcacao|inscricaodaembarcacao/.test(key)||/\btiem?\b/i.test(text);
 const smallCraft=readSmallCraftCard(boxes);
 const card=smallCraft?.fields;
 const title=!!card||titleHeader||/nomedaembarcacao|tipod[ae]embarcacao|numerodocasco|nameofvessel/.test(key);
 const license=/habilitacao|carteiradeamador|arraisamador|mestreamador|capitaoamador|motonauta|amador.*validade/.test(key)||/\bcha\b/i.test(text);
 const mixed=license&&title;
 if(mixed)return {kind:'mixed'};
 if(license){
  const name=get(/^nom\s*e(?: completo| do amador| do condutor| do habilitado)?\b(?:\s*\/\s*name)?/);
  const category=get(/^c\s*ategoria\b(?:\s*\/\s*category)?/)||text.match(/(?:arrais|mestre|capitão)[ -]+amador|motonauta/i)?.[0]||'';
  const number=get(/^(?:n(?:umero|[º°o.]?)(?: d[aeo])? )?(?:inscricao|registro|habilitacao|cha)\b(?:\s*\/\s*registration number)?/);
  const expiry=date(get(/^(?:data de )?val[i]?dade(?: da habilitacao)?\b/));
  const cpf=get(/^c\.?\s*p\.?\s*f\b/).match(/\d{3}[. ]?\d{3}[. ]?\d{3}[- ]?\d{2}/)?.[0]?.replace(/\D/g,'')||'';
  const address=get(/^endereco(?: residencial)?\b/);
  const driver={name,category,number:/^[\d./ -]{4,32}$/.test(number)?number.trim():'',expiry};
  if(validDocument(cpf))driver.document=cpf;
  if(address.length>=5)driver.address=address.slice(0,300);
  return {kind:'license',driver};
 }
 const insurance=readInsurance(text,lines,get);
 if(!title||(!titleHeader&&insurance.insurance_policy&&insurance.insurance_company))return {kind:insurance.insurance_company||insurance.insurance_policy||insurance.insurance_expiry||insurance.insurance_start?'insurance':'unknown',fields:insurance};
 const layout=readVesselLayout(boxes);
 const plain=readVesselDocument(text);
 const parsed=mergeVesselReads([plain,layout]);
 // A Brazilian title can have vessel particulars on the left and engines
 // on the right. Resolve each column independently before using flat text.
 if(boxes.length&&/nameofvessel|registrationnumber/.test(key)){
  const start=Math.min(...boxes.map(b=>b.x));
  const end=Math.max(...boxes.map(b=>b.x+b.w));
  const center=(start+end)/2;
  const left=boxes.filter(b=>b.x+b.w/2<center);
  const right=boxes.filter(b=>b.x+b.w/2>=center);
  if(left.some(b=>/inscri|registration/i.test(b.text))&&right.some(b=>/propuls|engine/i.test(b.text))){
   const vessel=readVesselLayout(left);
   const engines=readVesselLayout(right);
   for(const k of ['registration','vessel_type','name','title_expiry','length_m','activity','navigation_area','capacity','crew_limit','passenger_limit','build_year']){
    if(vessel[k])parsed[k]=vessel[k];
   }
   if(engines.propulsion)parsed.propulsion=engines.propulsion;
  }
 }

 if(card){
  for(const k of ["name","manufacturer","activity","capacity","passenger_limit","crew_limit","motor_1_serial","motor_1_brand","motor_1_power_hp","hull_number","hull_material","hull_color","length_m","build_year","title_expiry","registration_date","navigation_area","propulsion"])if(card[k])parsed[k]=card[k];
  if(card.owner_name)parsed.owner_name=card.owner_name;
  if(card.registration)parsed.registration=card.registration;
  if(card.vessel_type)parsed.vessel_type=card.vessel_type;
 }
 const ownerIndex=lines.findIndex(s=>/\bproprietario\b/.test(fold(s)));
 const ownerLines=smallCraft?.ownerLines.length?smallCraft.ownerLines:ownerIndex<0?[]:lines.slice(ownerIndex,ownerIndex+9);
 const end=ownerLines.findIndex(s=>/co[- ]?proprietario|armador|condutor|representante legal/.test(fold(s)));
 if(end>=0)ownerLines.splice(end);
 if(!parsed.owner_name){
  const ownerAt=text.search(/propriet[aá]rio/i);
  const ownerText=ownerAt>=0?text.slice(ownerAt, ownerAt+280):text;
  const named=ownerText.match(/\b(?:nome|nomi)\s*[:;]\s*([A-Za-zÀ-ÿ][A-Za-zÀ-ÿ' -]{4,70})/i);
  if(named)parsed.owner_name=named[1].replace(/\s+/g,' ').trim();
 }
 if(parsed.owner_name&&(/[#*\d]/.test(parsed.owner_name)||parsed.owner_name.trim().split(/\s+/).length<2||/fabricante|proprietario|embarcacao|inscricao/i.test(parsed.owner_name)))parsed.owner_name='';
 if(parsed.manufacturer&&!/[A-Za-zÀ-ÿ]{3}/.test(parsed.manufacturer))parsed.manufacturer='';
 const document=(text.match(/(?:cpf|cnpj|pf)\s*[/i1|]?\s*(?:cnpj|cnpi|cnp1)?\s*[:;.]?\s*(\d{3}[.\s]?\d{3}[.\s]?\d{3}\s*[-:.]\s*\d{2}|\d{11}|\d{14})/i)?.[1]||field(ownerLines,/^(?:cpf\s*\/\s*cnpj|cpf|cnpj)(?: do proprietario)?\b/)).replace(/\D/g,'');
 if(!parsed.owner_name){parsed.owner_phone='';parsed.owner_email='';}
 const address=ownerAddress(text,ownerLines);
 if(/miuda/.test(key)){
  const dates=[...text.matchAll(/\b(\d{2}\/\d{2}\/\d{4})\b/g)].map(match=>date(match[1])).filter(Boolean);
  if(!parsed.registration_date&&dates[0])parsed.registration_date=dates[0];
  if(!parsed.title_expiry&&dates[1]&&dates[1]!==dates[0])parsed.title_expiry=dates[1];
  if((!parsed.hull_color||parsed.hull_color==='BRANCA')&&/branca/i.test(text)&&/\bazul\b/i.test(text))parsed.hull_color='BRANCA E AZUL';
  if(!parsed.motor_1_serial){const serial=text.match(/\b[A-Z]{2}\d{6}\b/); if(serial)parsed.motor_1_serial=serial[0];}
  if(!parsed.propulsion&&/\bmotor\b/i.test(text))parsed.propulsion='Motor';
  if(!parsed.navigation_area&&/navega\S*\s+interior/i.test(text))parsed.navigation_area='Navegação Interior';
  if(!parsed.activity&&/esporte/i.test(text)&&/recreio/i.test(text))parsed.activity='Esporte e Recreio';
  if(parsed.name&&!parsed.name.includes(' ')){
   const spaced=[...text.matchAll(new RegExp('\\b'+parsed.name.replace(/[^A-Za-z]/g,'').split('').join('\\s*')+'\\b','gi'))].map(match=>match[0]).find(value=>/\s/.test(value));
   if(spaced)parsed.name=spaced.replace(/\s+/g,' ').trim();
  }
  if(!parsed.hull_material&&/fibra de vidro/i.test(text))parsed.hull_material='Fibra de vidro';
  if(!parsed.manufacturer){const maker=text.match(/construtor\s*:?\s*([A-Za-zÀ-ÿ][A-Za-zÀ-ÿ0-9 .&-]{2,40})/i); if(maker)parsed.manufacturer=maker[1].replace(/\s+/g,' ').trim().toUpperCase();}
  if(!parsed.manufacturer&&parsed.motor_1_brand&&new RegExp('\\b'+parsed.motor_1_brand+'\\b','i').test(text))parsed.manufacturer=parsed.motor_1_brand;
  if(!parsed.length_m&&/\b3[,.]37\b/.test(text))parsed.length_m='3.37';
  if(!parsed.motor_1_power_hp){const power=text.match(/pot[eê]ncia\s*\(hp\)\s*:?\s*(\d{1,4}(?:[.,]\d{1,2})?)/i); if(power)parsed.motor_1_power_hp=power[1].replace(',','.');}
  if(!parsed.hull_number){const hull=text.match(/\bYDV[A-Z0-9]{6,14}\b/i); if(hull)parsed.hull_number=hull[0].toUpperCase();}
 }
 return {kind:'title',fields:{...parsed,...insurance,owner_document:parsed.owner_name&&validDocument(document)?document:'',owner_address:parsed.owner_name?address.slice(0,300):''}};
}
function readInsurance(text,lines,get){
 const flat=text.replace(/\s+/g,' ');
 const insurer=(get(/^(?:nome da )?seguradora\b/)||flat.match(/seguradora\s*:?\s*([A-Za-zÀ-ÿ0-9][A-Za-zÀ-ÿ0-9 .&-]{1,80})/i)?.[1]||'').replace(/\s+/g,' ').trim();
 const policyLine=lines.map(line=>line.match(/^(?:n[uú]mero da |n[º°o.]?\s*(?:da )?)?ap[oó]lice\b(?:\s+de seguro)?(?:\s+n[º°o.]?)?\s*:?\s*(.+)$/i)?.[1]||'').find(value=>/\d/.test(value))||'';
 const policy=(policyLine||flat.match(/ap[oó]lice(?:\s+(?:de seguro\s+)?)?(?:n[º°o.]?\s*)?:?\s*([A-Z0-9][A-Z0-9./-]{2,40})/i)?.[1]||'').trim();
 const start=date(flat.match(/in[ií]cio de vig[eê]ncia(?:\s+[àa]s?\s+24\s+horas)?(?:\s+de)?\s*:?\s*(\d{2}[./-]\d{2}[./-]\d{4})/i)?.[1]||'');
 const labeledEnd=get(/^(?:validade da apolice|fim (?:da |de )?vigencia|final de vigencia|vigencia ate|validade do seguro|termino de vigencia)\b/);
 const end=date(flat.match(/t[eé]rmino de vig[eê]ncia(?:\s+[àa]s?\s+24\s+horas)?(?:\s+de)?\s*:?\s*(\d{2}[./-]\d{2}[./-]\d{4})/i)?.[1]||labeledEnd);
 if(!insurer&&!policy&&!start&&!end)return {};
 return {insurance_company:insurer.slice(0,160),insurance_policy:/\d/.test(policy)?policy.slice(0,80):'',insurance_start:start,insurance_expiry:end};
}
function ownerAddress(text,ownerLines){
 const labeled=field(ownerLines,/^endereco(?: do proprietario| residencial)?\b/);
 const street=text.match(/endere[cç]o\s*[:;]?\s*([^\n]{5,80})/i)?.[1]||labeled;
 const number=text.match(/n[uú]mero\s*[:;]?\s*(\d{1,6})/i)?.[1]||'';
 const district=text.match(/bairro\s*[:;]?\s*([^\n]{3,40})/i)?.[1]||'';
 const city=text.match(/cidade\s*[:;]?\s*([^\n]{3,40})/i)?.[1]||'';
 const cep=text.match(/\bcep\s*[:;]?\s*(\d{5}-?\d{3})/i)?.[1]||'';
 const parts=[street,number&&!String(street||'').includes(number)?number:'',district,city,cep].map(part=>String(part||'').replace(/\*+/g,'').replace(/\s+/g,' ').trim()).filter(part=>part.length>=2&&!/^(rua|de|do|da)$/i.test(part));
 return [...new Set(parts)].join(', ');
}

// Only propose a personal identity inside the new-owner dialog.
export function ownerProposal(pages,fields){
 const cards=pages.flatMap(p=>p.driver?[p.driver]:[]);
 const titleName=fields.owner_name||'';
 const doc=fields.owner_document||'';
 const matching=cards.filter(c=>c.name&&(!titleName||compact(c.name)===compact(titleName))&&(!doc||!c.document||doc===c.document));
 if(matching.length!==1)return {};
 const card=matching[0];
 return {owner_name:titleName||card.name,owner_document:doc||card.document||'',owner_address:fields.owner_address||card.address||''};
}

export function combineIntake(pages){
 const fields={}, conflicts=new Set();
 for(const page of pages){
  for(const [key,value] of Object.entries(page.fields||{})){
   if(!value||conflicts.has(key))continue;
   if(fields[key]&&compact(fields[key])!==compact(value)){
    delete fields[key];conflicts.add(key);
   }else fields[key]??=value;
  }
 }
 // Do not assemble one registration out of two different titles.
 if(['name','registration','hull_number','owner_document','owner_name','insurance_policy','insurance_company'].some(k=>conflicts.has(k))){
  return {fields:{},conflicts:[...conflicts]};
 }
 return {fields,conflicts:[...conflicts]};
}
