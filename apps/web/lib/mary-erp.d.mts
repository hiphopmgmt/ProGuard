export class MaryErpError extends Error{reply:string;status:number;}
export function maryErpHandled(message:unknown):boolean;
export function executeMaryErp(db:object,role:string,message:string):Promise<{status:number;reply:string}|null>;

export function maryModules(role:string):{slug:string;label:string;read:string}[];
export function maryReadAlias(message:string,role:string):string;
