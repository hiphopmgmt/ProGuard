export function topLayer<T extends {priority:number}>(layers:T[]):T|null;
export function canRestoreFocus<T>(before:T|null,after:T|null,contains:boolean):boolean;
export function isHorizontalSwipe(dx:number,dy:number):boolean;
