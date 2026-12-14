export function localReady(env:NodeJS.ProcessEnv):boolean;
export function transcribeLocal(bytes:Uint8Array,mime:string,env:NodeJS.ProcessEnv):Promise<string>;
export function transcribeForReview(bytes:Uint8Array,mime:string,env:NodeJS.ProcessEnv,locale?:"pt-BR"|"en"|"es",maxSeconds?:60|120):Promise<{text:string;lowConfidence:boolean}>;
