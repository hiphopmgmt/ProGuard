export const DOCUMENT_BUCKET:string;export const DOCUMENT_MAX:number;
export type DocumentInfo={mime:string;bytes:number;sha:string;filename:string};
export function documentInfo(bytes:Uint8Array,name:string,type:string):DocumentInfo;
export function documentPath(path:unknown,id:string,mime:string):boolean;
export function verifyDocument(bytes:Uint8Array,metadata:unknown,id:string):DocumentInfo;
