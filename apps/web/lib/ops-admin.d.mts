export const releaseChecks:Record<string,string>;export const checkStates:Record<string,string>;export const reconcileLabels:Record<string,string>;
export function releaseProgress(rows:unknown):{passed:number;total:number;rows:{key:string;label:string;status:string;evidence:string;updated_at:string|null}[]};
export function validCheck(key:string,status:string,evidence:string):boolean;
export function validReconciliation(conclusion:string,evidence:string):boolean;
