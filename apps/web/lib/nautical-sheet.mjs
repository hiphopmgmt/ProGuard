export const GARAGE_PLANS=['Avulso — R$ 600,00 por mês','Anual — R$ 420,00 por mês'];
export const GARAGE_LEVELS=[
 {code:'MPB',label:'MPB'},
 {code:'A',label:'Bloco A'},
 {code:'B',label:'Bloco B'},
 {code:'C',label:'Bloco C'},
 {code:'D',label:'Bloco D'},
 {code:'E',label:'Bloco E'},
 {code:'F',label:'Bloco F'},
 {code:'LANCHA-ESTACAO',label:'Lancha Estação'},
 {code:'LANCHAS-MPB',label:'Lanchas MPB'},
 {code:'RESERVA-BONFIM',label:'Reserva Bonfim'},
 {code:'JET-FORA',label:'Jet Fica Fora'},
 {code:'BOX',label:'Box Armazenamento'}
];
export const FUEL_STOPS=[
 {value:0,mark:'E',label:'Sem combustível'},
 {value:25,mark:'1/4',label:'Reserva'},
 {value:50,mark:'1/2',label:'Meio tanque'},
 {value:75,mark:'3/4',label:'Quase cheio'},
 {value:100,mark:'F',label:'Cheio'}
];
export function jetSki(type){return /jet|moto\s*aqu[aá]tica/i.test(String(type||''));}
export function snapFuel(value){
 const n=Number(value);
 if(!Number.isFinite(n))return 0;
 return FUEL_STOPS.reduce((best,stop)=>Math.abs(stop.value-n)<Math.abs(best.value-n)?stop:best).value;
}
export function fuelStop(value){const snapped=snapFuel(value);return FUEL_STOPS.find(stop=>stop.value===snapped)||FUEL_STOPS[0];}
export function berthIntent(block,code){
 const rawBlock=String(block||'').trim();
 const rawCode=String(code||'').trim();
 if(!rawBlock&&!/^[A-Za-z][0-9]{1,3}$/.test(rawCode))return null;
 return validBerth(rawBlock,rawCode);
}
export function validBerth(block,code){
 const b=String(block||'').trim().toUpperCase();
 const c=String(code||'').trim().toUpperCase();
 if(!b&&!c)return {ok:true,block:'',code:''};
 if(/^[A-Z]$/.test(b)){
  if(!/^[A-Z][0-9]{1,3}$/.test(c)||c[0]!==b)return {ok:false,block:b,code:c};
  return {ok:true,block:b,code:c};
 }
 if(!/^[A-Z][A-Z0-9-]{0,24}$/.test(b)||!/^[A-Z0-9][A-Z0-9-]{0,16}$/.test(c))return {ok:false,block:b,code:c};
 return {ok:true,block:b,code:c};
}
export function slipPending(flags){
 const items=[];
 const finance=Number(flags&&flags.finance)||0;
 const expired=Number(flags&&flags.expired)||0;
 if(finance>0)items.push(finance+' financeira(s)');
 if(flags&&flags.engine)items.push('Giro Motor');
 if(expired>0)items.push(expired+' documento(s)');
 if(flags&&flags.fuel)items.push('Abastecimento');
 return items.length?items.join(' · '):'Nenhuma';
}
function digit(sum){const rest=sum%11;return rest<2?0:11-rest;}
export function validDocument(value){
 const digits=String(value||'').replace(/\D/g,'');
 if(/^(\d)\1+$/.test(digits))return false;
 if(digits.length===11){
  const n=digits.split('').map(Number);
  const a=digit(n.slice(0,9).reduce((sum,item,index)=>sum+item*(10-index),0));
  const b=digit(n.slice(0,10).reduce((sum,item,index)=>sum+item*(11-index),0));
  return a===n[9]&&b===n[10];
 }
 if(digits.length===14){
  const n=digits.split('').map(Number);
  const w1=[5,4,3,2,9,8,7,6,5,4,3,2],w2=[6,5,4,3,2,9,8,7,6,5,4,3,2];
  const a=digit(n.slice(0,12).reduce((sum,item,index)=>sum+item*w1[index],0));
  const b=digit(n.slice(0,13).reduce((sum,item,index)=>sum+item*w2[index],0));
  return a===n[12]&&b===n[13];
 }
 return false;
}
function textOf(bytes,limit){
 let out='';
 const size=Math.min(bytes.length,limit);
 for(let i=0;i<size;i++)out+=String.fromCharCode(bytes[i]);
 return out;
}
export function inspectBytes(bytes){
 const list=bytes instanceof Uint8Array?bytes:new Uint8Array(bytes||[]);
 if(list.length<16)return {ok:false,message:'Arquivo vazio ou curto demais.'};
 if(list.length>10*1024*1024)return {ok:false,message:'O arquivo passa de 10 MB.'};
 if(list[0]===0x4d&&list[1]===0x5a)return {ok:false,message:'Executável recusado.'};
 if(list[0]===0x7f&&list[1]===0x45&&list[2]===0x4c&&list[3]===0x46)return {ok:false,message:'Executável recusado.'};
 const jpeg=list[0]===0xff&&list[1]===0xd8&&list[2]===0xff;
 const png=list[0]===0x89&&list[1]===0x50&&list[2]===0x4e&&list[3]===0x47;
 const pdf=textOf(list,5)==='%PDF-';
 const webp=textOf(list,4)==='RIFF'&&textOf(list.slice(8,12),4)==='WEBP';
 if(!jpeg&&!png&&!pdf&&!webp)return {ok:false,message:'Use JPG, PNG, WEBP ou PDF.'};
 if(pdf&&/\/JavaScript|\/JS\b|\/Launch|\/OpenAction|\/AA\b|\/EmbeddedFile/.test(textOf(list,800000)))return {ok:false,message:'PDF com conteúdo ativo recusado.'};
 return {ok:true,kind:pdf?'pdf':png?'png':webp?'webp':'jpeg'};
}
export function heatLevel(trips, max){
 const n=Number(trips)||0, top=Number(max)||0;
 if(n<=0||top<=0)return 0;
 const ratio=n/top;
 if(ratio>=0.85)return 4;
 if(ratio>=0.6)return 3;
 if(ratio>=0.35)return 2;
 return 1;
}
export function fuelPriority(percent, trips90, requested){
 const trips=Number(trips90)||0;
 const asked=requested===true||requested==='Solicitado';
 const n=percent==null||percent===''?null:Number(percent);
 if(n==null||!Number.isFinite(n))return asked||trips>0?'Sem nível registrado':'Sem registro';
 if(n<=25||asked)return 'Comprar agora';
 if(n<=50&&trips>=3)return 'Comprar neste mês';
 if(n<=50)return 'Acompanhar';
 return 'Estoque confortável';
}
