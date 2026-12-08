export const staffRoles:Record<string,string>;
export function staffState(m:{role:string;department_id:string|null;active:boolean}|null):string;
export function uuid(v:unknown):v is string;
export function cents(v:unknown):string;
export function dateOnly(v:unknown):string;
export function matchingMovements<T extends {department_id:string;direction:string;amount_minor:string;settlement_date:string}>(line:{department_id:string;direction:string;amount_minor:string;posted_on:string},movements:T[]):T[];
export function checkoutMode(v:unknown):boolean;
