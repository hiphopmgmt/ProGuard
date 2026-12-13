export type MediaRef={account:string;recipient:string;media:string;kind:'audio'|'image'|'document'|'video'};
export type MediaDownloadConfig={account:string;recipient:string;token:string;version:string};
export function downloadConfig(env:Record<string,string|undefined>):MediaDownloadConfig|null;
export function validateMediaMetadata(value:unknown,ref:MediaRef):{url:string;mime:string;size:number;hash:string;name:string};
export function retrieveWhatsAppMedia(ref:MediaRef,config:MediaDownloadConfig,fetcher?:typeof fetch):Promise<{bytes:Uint8Array<ArrayBuffer>;mime:string;name:string}>;
