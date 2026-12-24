export type FinanceCompany={slug:string;name:string;id:string};
export const financeCompanies:FinanceCompany[];
export function resolveFinanceCompany(slug:unknown):FinanceCompany;
export function emptyCompanyReport<T>(report:T|null):T|null;
export function financeCompanyQuery(slug:unknown,extra?:Record<string,string|undefined>):string;
