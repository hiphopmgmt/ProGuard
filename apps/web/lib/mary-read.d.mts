export type MaryRange={intent:'bookings'|'finance_drafts';from:string;to:string;fromUtc:string;toUtc:string};
export function maryReadIntent(message:string,now?:Date):MaryRange|null;
export function bookingReadReply(rows:{status:string;booking_count:number|string}[],range:MaryRange):string;
export function financeReadReply(rows:{direction:string;currency:string;total_minor:number|string;draft_count:number|string}[],range:MaryRange):string;
