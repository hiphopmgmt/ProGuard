// Deterministic, local-only extraction from untrusted OCR/PDF text.
// This is a review suggestion, never document authentication or a write payload.
import {validDate} from './mary-media-policy.mjs';
const normalize=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim();
const labels={title_expiry:'Validade do título',csn_expiry:'Validade do CSN',insurance_expiry:'Validade do seguro',registration_date:'Data de inscrição',length_m:'Comprimento (m)',beam_m:'Boca (m)',passenger_limit:'Passageiros autorizados',fuel_tank_l:'Capacidade total de combustível (L)',engine_count:'Quantidade de motores'};
const types={tie:'Título de Inscrição de Embarcação',tiem:'Título de Inscrição de Embarcação Miúda',csn:'Certificado de Segurança da Navegação',cha:'Carteira de Habilitação de Amador',insurance:'Seguro náutico'};
const headerRules=[
 ['tiem',/^(titulo de inscricao de embarcacao miuda|tiem)(?:\s*[-:]\s*.*)?$/],
 ['tie',/^(titulo de inscricao de embarcacao|tie)(?:\s*[-:]\s*.*)?$/],
 ['csn',/^(certificado de seguranca da navegacao|csn)(?:\s*[-:]\s*.*)?$/],
 ['cha',/^(carteira de habilitacao de amador|cha)(?:\s*[-:]\s*.*)?$/],
 ['insurance',/^(apolice de seguro nautico|seguro nautico)(?:\s*[-:]\s*.*)?$/]
];
const fields=[
 ['registration_date',/^(?:data de inscricao)\s*:\s*(.+)$/,'date'],
 ['length_m',/^(?:comprimento total|comprimento)\s*:\s*(.+)$/,'m'],
 ['beam_m',/^boca\s*:\s*(.+)$/,'m'],
 ['passenger_limit',/^(?:passageiros autorizados|numero de passageiros autorizados)\s*:\s*(.+)$/,'people'],
 ['fuel_tank_l',/^(?:capacidade total de combustivel|capacidade do tanque de combustivel)\s*:\s*(.+)$/,'l'],
 ['engine_count',/^(?:quantidade de motores propulsores|quantidade de motores)\s*:\s*(.+)$/,'integer']
];
function parseDate(v){
 const m=/^(\d{2})\/(\d{2})\/(\d{4})$/.exec(v);
 const iso=m?m[3]+'-'+m[2]+'-'+m[1]:v;
 return validDate(iso)&&iso!==null&&Number(iso.slice(0,4))>=1900?iso:null;
}
function parseValue(v,kind){
 if(kind==='date')return parseDate(v);
 if(kind==='integer'||kind==='people'){
  const m=(kind==='people'?/^(\d{1,3})(?:\s+passageiros?)?$/:/^(\d{1,2})$/).exec(v);
  if(!m)return null;const n=Number(m[1]);return n>=1&&n<=(kind==='people'?500:16)?n:null;
 }
 const m=/^(\d{1,6}(?:[,.]\d{1,3})?)\s*(m|l|litros?)$/.exec(v);
 if(!m|| (kind==='m'?m[2]!=='m':m[2]==='m'))return null;
 const n=Number(m[1].replace(',','.'));return n>0&&n<=(kind==='m'?500:1000000)?n:null;
}
export function extractNauticalReview(source){
 if(typeof source!=='string'||source.length>100000)throw Error('Invalid OCR source');
 const lines=source.split(/\r?\n/).slice(0,3000).map(normalize);
 const found=new Set();
 for(const line of lines.slice(0,40))for(const [type,pattern] of headerRules)if(pattern.test(line))found.add(type);
 if(!found.size)return null;
 const warnings=[];const suggestions=[];
 if(found.size!==1)return {type:'ambiguous',label:'Documentos náuticos distintos',suggestions,warnings:['Mais de um tipo de documento identificado. Separe os arquivos antes da revisão.'],reviewOnly:true};
 const type=[...found][0];
 const rules=type==='tie'||type==='tiem'?fields.slice():[];
 const expiry={tie:'title_expiry',tiem:'title_expiry',csn:'csn_expiry',insurance:'insurance_expiry'}[type];
 if(expiry)rules.push([expiry,/^(?:validade|valido ate|data de validade|vencimento)\s*:\s*(.+)$/,'date']);
 if(type==='cha')warnings.push('Habilitação identificada. Verifique categoria, titularidade e validade no documento original; nenhum dado pessoal foi extraído como sugestão.');
 for(const [key,pattern,kind] of rules){
  const hits=lines.map(line=>pattern.exec(line)).filter(Boolean);
  if(!hits.length)continue;
  const values=hits.map(m=>parseValue(m[1].trim(),kind));
  if(values.some(v=>v===null)||new Set(values).size!==1){warnings.push(labels[key]+': campo inválido ou conflitante. Revisão manual necessária.');continue;}
  suggestions.push({key,label:labels[key],value:values[0],requiresApproval:true});
 }
 if(!suggestions.length&&type!=='cha')warnings.push('Nenhum campo técnico inequívoco identificado. Confira a imagem original.');
 return {type,label:types[type],suggestions,warnings,reviewOnly:true};
}
export function nauticalReviewText(review){
 if(!review||review.reviewOnly!==true)throw Error('Invalid review');
 return ['Documento náutico · '+review.label,...review.suggestions.map(f=>f.label+': '+String(f.value)),...review.warnings,'Sugestões de leitura local. Conferir embarcação, documento original e validade com responsável autorizado. Não comprova autenticidade nem altera o ERP.'].join('\n');
}
