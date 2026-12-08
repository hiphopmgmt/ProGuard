export type UiRow={id:string;cells:string[]};
export function matches(value:unknown,query:unknown):boolean;
export function selectRows<T extends UiRow>(rows:T[],opts:{query?:string;status?:string;sort?:number;ascending?:boolean}):T[];
export function pageRows<T extends UiRow>(rows:T[],page:number,size:number):{pages:number;current:number;rows:T[]};
export function fieldKind(label:string):string;
export function validCell(label:string,value:string):boolean;
export function swipeBack(dx:number,dy:number):boolean;
export function evaluateRule(r:{enabled:boolean;trigger:string;department:string;action:string},e:{trigger:string;department:string}):'ignored'|'approval'|'planned';