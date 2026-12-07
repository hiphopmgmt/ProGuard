export function parseMoney(raw) {
 const s=String(raw||'').trim().replace(/^R\$\s*/i,'').replace(/\s/g,'');
 if(!/^(?:\d{1,3}(?:\.\d{3})+|\d+),\d{2}$/.test(s))return null;
 const [whole,cents]=s.replace(/\./g,'').split(',');const n=Number(whole)*100+Number(cents);
 return Number.isSafeInteger(n)&&n>0&&n<=1e12?n:null;
}
export function dateISO(raw){
 const s=String(raw||'').trim();let m=/^(\d{2})\/(\d{2})\/(\d{4})$/.exec(s);
 const iso=m?m[3]+'-'+m[2]+'-'+m[1]:s;
 if(!/^\d{4}-\d{2}-\d{2}$/.test(iso))return '';
 const d=new Date(iso+'T00:00:00Z');return Number.isFinite(d.valueOf())&&d.toISOString().slice(0,10)===iso?iso:'';
}
export function extractFields(text) {
 const source=String(text||'').slice(0,100000),lines=source.split(/\r?\n/).map(s=>s.trim()).filter(Boolean);
 const evidence={};const capture=(key,rx)=>{for(const line of lines){const m=line.match(rx);if(m?.[1]){evidence[key]=line;return m[1].trim()}}return ''};
 const type=/comprovante|transa[cç][aã]o pix|end.to.end/i.test(source)?'Comprovante':/boleto|linha digit[aá]vel/i.test(source)?'Boleto':/nota fiscal|danfe|nf-e|nfc-e/i.test(source)?'Nota fiscal':/fatura|invoice/i.test(source)?'Fatura':/recibo/i.test(source)?'Recibo':'Outro';
 const amounts=lines.flatMap(line=>{const m=line.match(/^(?:valor\s+(?:total|pago|da transa[cç][aã]o|do documento)|total(?:\s+(?:a pagar|da nota))?)\s*[:\-]?\s*(R\$\s*)?((?:\d{1,3}(?:\.\d{3})+|\d+),\d{2})\s*$/i);return m?[{line,value:parseMoney(m[2])}]:[]}).filter(x=>x.value!==null);
 const unique=[...new Set(amounts.map(x=>x.value))];const amount=unique.length===1?unique[0]:null;if(amount!==null)evidence.amount=amounts[0].line;
 const party=capture('party',/^(?:fornecedor|benefici[aá]rio|recebedor|emitente|favorecido|raz[aã]o social)\s*[:\-]\s*(.{2,160})$/i);
 const taxId=capture('taxId',/^(?:CNPJ|CPF)(?:\s+(?:do\s+)?(?:recebedor|benefici[aá]rio|emitente))?\s*[:\-]?\s*([\d./-]{11,18})\s*$/i);
 const issue=dateISO(capture('issue',/^(?:emiss[aã]o|data(?:\s+(?:de pagamento|da transa[cç][aã]o|de emiss[aã]o))?)\s*[:\-]?\s*(\d{2}\/\d{2}\/\d{4}|\d{4}-\d{2}-\d{2})/i));
 const due=dateISO(capture('due',/^(?:vencimento|data de vencimento)\s*[:\-]?\s*(\d{2}\/\d{2}\/\d{4}|\d{4}-\d{2}-\d{2})/i));
 const reference=capture('reference',/^(?:n[uú]mero(?:\s+(?:da nota|do documento))?|refer[eê]ncia|id da transa[cç][aã]o|end.to.end(?: id)?)\s*[:\-]\s*([A-Za-z0-9./-]{2,80})/i);
 const method=/\bpix\b/i.test(source)?'PIX':/boleto/i.test(source)?'Boleto':/cart[aã]o/i.test(source)?'Cartão':'';
 const warnings=[];if(unique.length>1)warnings.push('Valores totais divergentes');if(!amount)warnings.push('Valor não identificado com segurança');if(!party)warnings.push('Contraparte não identificada');if(type==='Comprovante')warnings.push('Comprovante não confirma liquidação: conciliar com banco');if(!issue&&!due)warnings.push('Data não identificada');
 return {type,party,taxId,amount,issue,due,reference,method,evidence,warnings};
}

export function matchTransactions(transactions, obligations){
 const normalize=v=>String(v||'').trim().toLowerCase().replace(/\s+/g,' ');
 const viable=(t,o)=>Number.isSafeInteger(t.amount)&&t.amount>0&&t.amount===o.amount&&t.direction===o.direction&&Boolean(normalize(t.party))&&normalize(t.party)===normalize(o.party)&&Boolean(dateISO(t.date))&&dateISO(t.date)===dateISO(o.date)&&Boolean(normalize(t.reference))&&normalize(t.reference)===normalize(o.reference);
 const counts=new Map();const candidates=transactions.map(t=>{const list=obligations.filter(o=>viable(t,o));if(list.length===1)counts.set(list[0].id,(counts.get(list[0].id)||0)+1);return {t,list}});
 return candidates.map(({t,list})=>{const unique=list.length===1&&counts.get(list[0].id)===1&&transactions.filter(x=>x.id===t.id).length===1;return {transactionId:t.id,obligationId:unique?list[0].id:null,status:unique?'candidate':list.length?'ambiguous':'unmatched',reason:unique?'Referência, contraparte, valor, natureza e data coincidem':list.length?'Mais de uma associação possível ou transação repetida':'Sem correspondência exata; revisar manualmente'}});
}
