import {createHash,timingSafeEqual} from 'node:crypto';
import {inspectMedia} from './mary-media-policy.mjs';
export const DOCUMENT_BUCKET='proguard-documents',DOCUMENT_MAX=3000000;
const exts={'application/pdf':'pdf','image/png':'png','image/jpeg':'jpg'};
export function documentInfo(bytes,name,type){
 if(!(bytes instanceof Uint8Array)||bytes.length<1||bytes.length>DOCUMENT_MAX)throw Error('Invalid size');
 const info=inspectMedia(bytes,name,type);if(!Object.hasOwn(exts,info.mime))throw Error('Invalid document type');
 return {mime:info.mime,bytes:bytes.byteLength,sha:createHash('sha256').update(bytes).digest('hex'),filename:'document.'+exts[info.mime]};
}
export function documentPath(path,id,mime){
 if(typeof path!=='string'||typeof id!=='string'||!Object.hasOwn(exts,mime))return false;
 const uuid='[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
 return new RegExp('^'+uuid+'/'+uuid+'\\.'+exts[mime]+'$','i').test(path)&&path.startsWith(id.toLowerCase()+'/');
}
export function verifyDocument(bytes,metadata,id){
 if(!metadata||!documentPath(metadata.path,id,metadata.mime)||!Number.isSafeInteger(metadata.byte_count)||bytes.byteLength!==metadata.byte_count||typeof metadata.sha256!=='string'||!/^[a-f0-9]{64}$/.test(metadata.sha256))throw Error('Invalid metadata');
 const info=documentInfo(bytes,'document.'+exts[metadata.mime],metadata.mime);
 if(!timingSafeEqual(Buffer.from(info.sha,'hex'),Buffer.from(metadata.sha256,'hex')))throw Error('Document integrity mismatch');
 return info;
}
