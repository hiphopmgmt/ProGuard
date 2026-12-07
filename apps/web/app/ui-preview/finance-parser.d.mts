export type Extracted={type:string;party:string;taxId:string;amount:number|null;issue:string;due:string;reference:string;method:string;evidence:Record<string,string>;warnings:string[]};
export function parseMoney(raw:unknown):number|null;
export function dateISO(raw:unknown):string;
export function extractFields(text:string):Extracted;
