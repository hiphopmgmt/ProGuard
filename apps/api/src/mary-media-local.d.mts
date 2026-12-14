export type AttachmentReview={reviewOnly:true;reason:string;summary:string;clarification:string};
export function mediaLocalReady(env:NodeJS.ProcessEnv,mime:string):boolean;
export function reviewLocalMedia(input:{bytes:Uint8Array;mime:string;consent:boolean;caption?:string;locale?:"pt-BR"|"en"|"es"},env:NodeJS.ProcessEnv):Promise<AttachmentReview>;
