import {money,dateKey,addDays} from './mary-finance.mjs';
export const categories={revenue:'Receita reconhecida',deduction:'Deduções',direct_cost:'Custos diretos',operating_expense:'Despesas operacionais',financial_income:'Receitas financeiras',financial_expense:'Despesas financeiras',income_tax:'Tributos sobre resultado',non_result:'Fora do resultado'};
export function categoryOptions(direction){return direction==='receivable'?['revenue','financial_income','non_result']:direction==='payable'?['deduction','direct_cost','operating_expense','financial_expense','income_tax','non_result']:[];}
export function managementCommand(v){
 if(typeof v!=='string'||v.length>2000)return null;
 const s=v.normalize('NFD').replace(/[\u0300-\u036f]/g,'').trim().toLowerCase();
 const m=/^(?:mary,? )?(?:resultado gerencial|demonstrativo gerencial|dre gerencial|lucro)(?: (?:de |do |dos |no )?(hoje|ontem|ultimos 7 dias|ultimos 30 dias|ultimos 90 dias|este mes|mes passado))?[?.!]*$/.exec(s);
 if(!m)return null;const periods={'hoje':'today','ontem':'yesterday','ultimos 7 dias':'last7','ultimos 30 dias':'last30','ultimos 90 dias':'last90','este mes':'month','mes passado':'previous_month'};
 return {period:periods[m[1]]||'month'};
}
export function validateManagementResult(v){
 if(!v||v.basis!=='approved_obligation_classifications'||!dateKey(v.from)||!dateKey(v.to_exclusive)||v.to_exclusive<=v.from||!Number.isSafeInteger(v.count)||v.count<0||!Number.isSafeInteger(v.unclassified_created_in_period)||v.unclassified_created_in_period<0||!Array.isArray(v.obligations)||!Array.isArray(v.pending)||v.obligations.length>200||v.pending.length>100)throw Error('Invalid result');
 for(const k of [...Object.keys(categories),'unclassified_receivable','unclassified_payable'])if(typeof v[k]!=='string'||!/^\d+$/.test(v[k]))throw Error('Invalid amount');
 if(typeof v.management_result!=='string'||! /^-?\d+$/.test(v.management_result))throw Error('Invalid result');
 const total=BigInt(v.revenue)-BigInt(v.deduction)-BigInt(v.direct_cost)-BigInt(v.operating_expense)+BigInt(v.financial_income)-BigInt(v.financial_expense)-BigInt(v.income_tax);
 if(total!==BigInt(v.management_result))throw Error('Inconsistent result');
 return v;
}
export function managementReply(raw){const v=validateManagementResult(raw);
 return ['Demonstrativo gerencial por competência · '+v.from+' a '+addDays(v.to_exclusive,-1),v.count?Object.entries(categories).filter(([k])=>k!=='non_result').map(([k,label])=>label+': '+money(v[k])).join('\n')+'\nResultado dos registros classificados: '+money(v.management_result):'Nenhuma obrigação classificada e aprovada no período. Não é possível apurar resultado.', '🟡 Cobertura não certificada. '+v.unclassified_created_in_period+' obrigação(ões) criada(s) no período ainda sem classificação aprovada. Esse número não mede todas as lacunas de competência.', 'Fonte: ERP, obrigações aprovadas e classificadas pela equipe. Não equivale a lucro contábil, DRE fiscal ou saldo bancário.'].join('\n\n');
}
