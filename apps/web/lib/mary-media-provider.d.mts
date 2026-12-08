import type {MediaInfo,VisionResult} from './mary-media-policy.mjs';
export type MediaConfig={enabled:boolean;privacyApproved:boolean;key?:string;transcriptionModel?:string;visionModel?:string;speechModel?:string;voice:string};
export function providerReady(config:MediaConfig,operation:string,consent:boolean):boolean;
export function transcribe(bytes:Uint8Array,info:MediaInfo,config:MediaConfig,consent:boolean,fetcher?:typeof fetch):Promise<string>;
export function analyzeImage(bytes:Uint8Array,info:MediaInfo,config:MediaConfig,consent:boolean,fetcher?:typeof fetch):Promise<VisionResult>;
export function synthesize(text:string,config:MediaConfig,consent:boolean,fetcher?:typeof fetch):Promise<Uint8Array<ArrayBuffer>>;
