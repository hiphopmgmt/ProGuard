import type {VesselRead} from './nautical-document.mjs';
export type IntakeFields=Partial<VesselRead & Record<'owner_document'|'owner_address'|'insurance_company'|'insurance_policy'|'insurance_start'|'insurance_expiry',string>>;
export type IntakePage={ocr?:boolean;kind:'mixed'|'license'|'insurance'|'title'|'unknown';fields?:IntakeFields;driver?:{name:string;category:string;number:string;expiry:string;document?:string;address?:string}};
export function readIntakePage(text:string,boxes?:{text:string;x:number;y:number;w:number;h:number}[]):IntakePage;
export function combineIntake(pages:IntakePage[]):{fields:IntakeFields;conflicts:string[]};
export function ownerProposal(pages:IntakePage[],fields:IntakeFields):IntakeFields;
