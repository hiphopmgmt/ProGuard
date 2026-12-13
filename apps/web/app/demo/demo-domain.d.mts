export type Client={id:string;name:string;contact:string};
export type Vessel={owner?:string|null;id:string;name:string;capacity:number;price:number;stage:string};
export type Booking={id:string;client:string;date:string;slot:string;resource:number;status:string;payment:string;amount:number};
export type DemoState={plan?:import('../../lib/mary-reminders.mjs').ReminderPlan|null;dues:{id:string;client:string;amount:number;paid:number;label:string}[];viewer:string;clients:Client[];fleet:Vessel[];bookings:Booking[];records:{id:string;label:string;amount:number}[];tasks:{id:string;title:string;done:boolean}[];notices:{id:string;title:string;detail:string;read:boolean}[];chat:{role:'mary'|'user';text:string}[];lastSlot:import('../../lib/mary-dialogue.mjs').Slot|null;subject:string|null;next:number};
export type DemoAction={type:'reminder';preview?:boolean}|{type:"simulatePix";code:string}|{type:'viewer';id:string}|{type:'reset'}|{type:'client';name:string}|{type:'book';client:string;date:string;slot:string}|{type:'confirm'|'cancel'|'advance'|'task'|'read';id:string}|{type:'finance';label:string;amount:number}|{type:'chat';message:string};
export const vessels:Omit<Vessel,'stage'>[];
export function initialDemo():DemoState;
export function money(cents:number):string;
export function demoAction(state:DemoState,action:DemoAction,now?:number):DemoState;

export function demoBalance(s:DemoState):{total:number;code:string|null;items:{id:string;label:string;remaining:number}[]};
