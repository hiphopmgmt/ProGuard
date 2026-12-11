export type OperationCommand={intent:string;fields:string[]};
export const commandsHelp:string;
export function operationsCommand(message:string):OperationCommand|null;
export function runOperationsCommand(cmd:OperationCommand,role:string,actor:string,repo:{
 maintenance:()=>Promise<unknown>;
 asset:(id:string)=>Promise<unknown>;
 workOrder:(args:Record<string,unknown>)=>Promise<unknown>;
 garageService:(id:string)=>Promise<unknown>;
 garageCandidates:(id:string,start:string,end:string)=>Promise<unknown>;
 documents:(cutoff:string)=>Promise<unknown>;
 document:(id:string)=>Promise<unknown>;
 knowledge:(query:string)=>Promise<unknown>;
},now?:Date):Promise<{reply:string;status:number}>;
