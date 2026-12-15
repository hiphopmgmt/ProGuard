export const reliabilityLabels:Readonly<Record<string,string>>;
export function reliabilityCommand(message:string):{days:number;valid:boolean}|null;
export function validateReliability(raw:unknown,days:number,now?:Date):{days:number;as_of:string;events:number;without_send:number;totals:Record<string,number>;needsReview:number;by_kind:{kind:string;total:number;delivered:number;review:number}[];review:{id:string;job_id:string;kind:string;department:string;outcome:string;created_at:string}[]};
export function reliabilityReply(raw:unknown,days:number):string;
