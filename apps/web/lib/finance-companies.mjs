export const financeCompanies=[
 {slug:'proguard',name:'ProGuard',id:'7c0a1e10-0001-4000-8000-000000000001'},
 {slug:'compra-e-venda',name:'Compra e Venda',id:'7c0a1e10-0001-4000-8000-000000000002'},
 {slug:'porto-do-bonfim',name:'Porto do Bonfim',id:'7c0a1e10-0001-4000-8000-000000000003'},
 {slug:'proboats',name:'ProBoats',id:'7c0a1e10-0001-4000-8000-000000000004'},
 {slug:'pousada',name:'Pousada',id:'7c0a1e10-0001-4000-8000-000000000005'}
];
export function resolveFinanceCompany(slug){
 const key=typeof slug==='string'?slug.trim().toLowerCase():'';
 return financeCompanies.find(company=>company.slug===key)||financeCompanies[0];
}
export function financeCompanyQuery(slug,extra={}){
 const company=resolveFinanceCompany(slug);
 const query=new URLSearchParams();
 if(company.slug!=='proguard')query.set('empresa',company.slug);
 for(const [key,value] of Object.entries(extra))if(value)query.set(key,String(value));
 const text=query.toString();
 return text?'?'+text:'';
}
