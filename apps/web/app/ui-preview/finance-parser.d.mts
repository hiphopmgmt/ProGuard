export type Extracted={type:string;party:string;taxId:string;amount:number|null;issue:string;due:string;reference:string;method:string;evidence:Record<string,string>;warnings:string[]};
export function parseMoney(raw:unknown):number|null;
export function dateISO(raw:unknown):string;
export function extractFields(text:string):Extracted;

export type MatchInput={id:string;amount:number;direction:string;party:string;date:string;reference:string};
export function matchTransactions(transactions:MatchInput[],obligations:MatchInput[]):{transactionId:string;obligationId:string|null;status:'candidate'|'ambiguous'|'unmatched';reason:string}[];
