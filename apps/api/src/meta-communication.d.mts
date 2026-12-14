export function parseCommunication(raw:Buffer,signature:unknown,secret:string,channel:string,account:string,recipient:string,includeMedia?:boolean):{channel:string;bodySha256:string;events:Record<string,unknown>[];receipts:Record<string,unknown>[]};
export function sendConfig(env:Record<string,string|undefined>,channel:string):{channel:string;account:string;recipient:string;token:string;version:string}|null;
export function buildSend(job:unknown,config:unknown):{url:string;body:unknown};
export function sendMeta(job:unknown,config:unknown,fetcher?:typeof fetch):Promise<{outcome:string;provider:string|null;code:string|null}>;
export function deliverOne(db:unknown,config:unknown,fetcher?:typeof fetch):Promise<{status:string}>;
