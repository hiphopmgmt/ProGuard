export function shown(value:string|number):string;
export function titleRows(vessel:{technical_profile?:Record<string,string|number|null>;capacity?:number|null}):[string,string][];
export function cardLines(vessel:{technical_profile?:Record<string,string|number|null>;capacity?:number|null}):{identity:string[];measure:string[]};
