export const notificationKinds:Readonly<Record<string,string>>;
export const deliveryLabels:Readonly<Record<string,string>>;
export type NotificationDelivery={id:string;status:string;created_at:string};
export type NotificationJob={id:string;department:string;kind:string;state:'open'|'resolved';task_id:string|null;created_at:string;delivery:string;deliveries:NotificationDelivery[];acknowledged_at?:string|null;acknowledgement_count?:number;source_event_id?:string|null;event_detail?:{vessel_name:string;event_at:string;planned_departure:string|null;planned_return:string|null}|null;stats:{total:number;delivered:number;pending:number;failed:number;uncertain:number;cancelled:number}};
export function notificationCommand(message:string):boolean;
export function notificationSummary(raw:unknown):{jobs:NotificationJob[];totals:NotificationJob['stats'];enhanced:boolean;open:number;waiting:number};
export function notificationReply(raw:unknown):string;
