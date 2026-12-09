export type CalendarBooking={id:string;code:string|null;department_id:string;kind:string;status:string;service_start:string;service_end:string};
export type CalendarMonth={today:string;day:string;start:string;next:string;prev:string;days:number;offset:number;dates:string[]};
export function localDay(now?:Date):string;
export function calendarMonth(input:unknown,now?:Date):CalendarMonth;
export function eventsForDay<T extends {service_start:string;service_end:string}>(rows:T[],day:string):T[];
