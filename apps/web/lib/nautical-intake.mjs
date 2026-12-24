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
 const insurer=get(/^(?:nome da )?seguradora\b/);
 const policy=get(/^(?:numero da |n[º°o.]? (?:da )?)?apolice\b(?: de seguro)?(?: n[º°o.]?)?/);
 const insurance=insurer||policy?{
  insurance_company:insurer.slice(0,160),
  insurance_policy:/\d/.test(policy)?policy.slice(0,80):'',
  insurance_expiry:date(get(/^(?:validade da apolice|fim (?:da |de )?vigencia|final de vigencia|vigencia ate|validade do seguro)\b/))
 }:{};
 if(!title||(!titleHeader&&policy&&insurer))return {kind:insurer||policy?'insurance':'unknown',fields:insurance};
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
  for(const k of ["name","manufacturer","activity","capacity","passenger_limit","crew_limit","motor_1_serial","motor_1_brand","motor_1_power_hp","hull_number","hull_material","hull_color","length_m","build_year","title_expiry","registration_date","navigation_area","propulsion"])parsed[k]=card[k];
  if(card.owner_name)parsed.owner_name=card.owner_name;
  if(card.registration)parsed.registration=card.registration;
  if(card.vessel_type)parsed.vessel_type=card.vessel_type;
 }
 const ownerIndex=lines.findIndex(s=>/\bproprietario\b/.test(fold(s)));
 const ownerLines=smallCraft?.ownerLines.length?smallCraft.ownerLines:ownerIndex<0?[]:lines.slice(ownerIndex,ownerIndex+9);
 const end=ownerLines.findIndex(s=>/co[- ]?proprietario|armador|condutor|representante legal/.test(fold(s)));
 if(end>=0)ownerLines.splice(end);
 if(!ownerLines.length)parsed.owner_name='';
 const document=field(ownerLines,/^(?:cpf\s*\/\s*cnpj|cpf|cnpj)(?: do proprietario)?\b/).replace(/\D/g,'');
 if(!parsed.owner_name){parsed.owner_phone='';parsed.owner_email='';}
 const address=field(ownerLines,/^endereco(?: do proprietario| residencial)?\b/);
 return {kind:'title',fields:{...parsed,...insurance,owner_document:parsed.owner_name&&validDocument(document)?document:'',owner_address:parsed.owner_name?address.slice(0,300):''}};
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
