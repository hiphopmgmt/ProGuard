export const MONTHLY_PLAN_AMOUNT={Mensal:600,Anual:420};

export function emptyOwnerAddress(){
 return {cep:'',street:'',number:'',unit:'',complement:'',district:'',city:'',region:''};
}

export function cepDigits(value){
 return String(value||'').replace(/\D/g,'').slice(0,8);
}

export function formatCep(value){
 const digits=cepDigits(value);
 return digits.length>5?digits.slice(0,5)+'-'+digits.slice(5):digits;
}

export function composeOwnerAddress(parts){
 const cep=formatCep(parts?.cep);
 const street=String(parts?.street||'').trim();
 const number=String(parts?.number||'').trim();
 const unit=String(parts?.unit||'').trim();
 const complement=String(parts?.complement||'').trim();
 const district=String(parts?.district||'').trim();
 const city=String(parts?.city||'').trim();
 const region=String(parts?.region||'').trim().toUpperCase().slice(0,2);
 const line=[street,number].filter(Boolean).join(', ');
 const extra=[unit,complement].filter(Boolean).join(', ');
 const place=[district,[city,region].filter(Boolean).join('/')].filter(Boolean).join(', ');
 return [line,extra,place,cep?'CEP '+cep:''].filter(Boolean).join(' · ').slice(0,300);
}

export function parseOwnerAddress(value){
 const next=emptyOwnerAddress();
 const text=String(value||'').replace(/\s+/g,' ').trim();
 if(!text)return next;
 const cep=text.match(/\b(\d{5}-?\d{3})\b/);
 if(cep)next.cep=formatCep(cep[1]);
 const number=text.match(/\b(?:n[ºo°.]?\s*|,\s*)(\d{1,6}[A-Za-z]?)\b/);
 if(number)next.number=number[1];
 const unit=text.match(/\b(?:apto|apartamento|bloco|bl\.?|sala)\s*[:.]?\s*([A-Za-z0-9-]{1,20})/i);
 if(unit)next.unit=unit[0].replace(/\s+/g,' ').trim();
 const street=text.split(',')[0].replace(/\b\d{5}-?\d{3}\b/,'').trim();
 if(street.length>=2)next.street=street.slice(0,120);
 if(!next.street)next.complement=text.slice(0,120);
 return next;
}

export function planKind(plan){
 return /anual/i.test(String(plan||''))?'Anual':'Mensal';
}

export function monthlyPlanAmount(plan){
 return MONTHLY_PLAN_AMOUNT[planKind(plan)];
}

export function fortalezaDate(now=new Date()){
 const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
 const read=type=>Number(parts.find(part=>part.type===type)?.value);
 return {year:read('year'),month:read('month'),day:read('day')};
}

export function proportionalUntilNextFirst(monthly,now=new Date()){
 const {year,month,day}=fortalezaDate(now);
 const daysInMonth=new Date(Date.UTC(year,month,0)).getUTCDate();
 const remainingDays=daysInMonth-day+1;
 const amount=Math.round(Number(monthly)*remainingDays/daysInMonth*100)/100;
 const nextMonth=month===12?1:month+1;
 const nextYear=month===12?year+1:year;
 return {amount,remainingDays,daysInMonth,nextFirst:String(nextYear).padStart(4,'0')+'-'+String(nextMonth).padStart(2,'0')+'-01'};
}

export function formatBrl(amount){
 return Number(amount).toLocaleString('pt-BR',{style:'currency',currency:'BRL'});
}
