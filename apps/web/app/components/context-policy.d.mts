export type ContextAction={module:string;view:string;label:string;desc:string;kind:string};
export function titleCase(s:string):string;
export function normalize(s:string):string;
export function dateKey(value:string,year?:number):string|null;
export function monthShift(date:string,dir:number):string;
export function swipeDirection(dx:number,dy:number):number;
export function contextualActions(id:string,views:string[]):ContextAction[];
export function exactCustomerRows<T extends {cells:string[]}>(rows:T[],index:number,name:string):T[];

export function erpSubItems(section:string,role?:string):{label:string;url:string}[];
export function hasSecondaryNav(links:readonly unknown[]):boolean;

export type ErpContextAction={label:string;url:string;description:string;icon:string};
export function erpContextActions(path:string,role?:string):ErpContextAction[];
