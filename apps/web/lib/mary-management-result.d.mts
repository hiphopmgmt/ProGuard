export const categories:Record<string,string>;
export function categoryOptions(direction:string):string[];
export function managementCommand(v:unknown):{period:string}|null;
export type ManagementResult={basis:string;from:string;to_exclusive:string;count:number;revenue:string;deduction:string;direct_cost:string;operating_expense:string;financial_income:string;financial_expense:string;income_tax:string;non_result:string;management_result:string;unclassified_created_in_period:number;unclassified_receivable:string;unclassified_payable:string;obligations:{id:string;description:string;direction:string;amount_minor:string;department_id:string;classification_id:string|null;competence_on:string|null;category:string|null;version:number|null}[];pending:{id:string;obligation_id:string;description:string;direction:string;amount_minor:string;competence_on:string;category:string;evidence:string;version:number;own_request:boolean}[]};
export function validateManagementResult(v:unknown):ManagementResult;
export function managementReply(v:unknown):string;
