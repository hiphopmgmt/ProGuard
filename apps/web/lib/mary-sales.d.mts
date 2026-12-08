export const localTime:(v:string)=>string;
export function parseLocal(v:unknown):string|null;
export function intBetween(v:unknown,min:number,max:number):number;
export function availabilityCommand(message:string):{p_service:string;p_start:string;p_end:string;p_party:number}|null;
export const reasonLabels:Record<string,string>;
export const quoteLabels:Record<string,string>;
export function moneyMinor(v:unknown):string;
export function availabilityReply(v:unknown):string;
