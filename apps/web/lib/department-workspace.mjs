export const departments={marina:'Marina',garagem:'Garagem Náutica',zeladoria:'Zeladoria Náutica',aluguel:'Aluguel de Embarcações','venda-embarcacoes':'Venda de Embarcações','late-28':'Restaurante Laté 28',pousada:'Pousada',eventos:'Eventos',habilitacao:'Habilitação Náutica'};
export function departmentForSlug(slug){return typeof slug==='string'&&Object.hasOwn(departments,slug)?departments[slug]:null;}
export function slugForDepartment(name){return Object.entries(departments).find(([,v])=>v===name)?.[0]||null;}
