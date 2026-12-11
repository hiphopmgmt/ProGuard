export function quoteAcceptanceCommand(message:string):{valid:boolean;id?:string;evidence?:string}|null;
export function acceptQuote(cmd:{valid:boolean;id?:string;evidence?:string},role:string,rpc:(name:string,args:Record<string,unknown>)=>Promise<unknown>,now?:Date):Promise<{status:number;reply:string}>;
