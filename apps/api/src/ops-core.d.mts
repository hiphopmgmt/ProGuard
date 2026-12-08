export type OpsResult={status:'throttled'}|{status:'completed';expired_holds:number;cancelled_messages:number;uncertain_messages:number;changed_alerts:number};
export function opsConfig(env:Record<string,string|undefined>,source?:string):{url:string;key:string;secret?:string}|null;
export function parseOpsTrigger(raw:Buffer,signature:unknown,timestamp:unknown,secret:unknown,now?:number):string;
export function validateOpsResult(v:unknown):OpsResult;
export function runOpsTick(db:unknown,source?:string,runId?:string):Promise<OpsResult>;
