export type FinanceCompany={slug:string;name:string;id:string};
export const financeCompanies:FinanceCompany[];
export function resolveFinanceCompany(slug:unknown):FinanceCompany;
export function financeCompanyQuery(slug:unknown,extra?:Record<string,string|undefined>):string;
