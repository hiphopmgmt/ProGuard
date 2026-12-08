export type OpsAlert={department_id:string;department_name:string;kind:string;occurrence_count:number;state:string;revision:number;updated_at:string;reviewed_at:string|null;can_escalate:boolean};
export type OpsAlerts={last_scan:string|null;alerts:OpsAlert[]};
export const alertInfo:Record<string,{label:string;level:string;href:string}>;
export const states:Record<string,string>;
export function validateAlerts(v:unknown):OpsAlerts;
export function opsCommand(message:unknown):boolean;
export function opsReply(raw:unknown,now?:Date):string;
