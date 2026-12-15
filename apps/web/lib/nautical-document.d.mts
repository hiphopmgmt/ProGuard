export const vesselTypes:string[];
export const manufacturers:string[];
export const models:string[];
export type VesselRead={name:string;registration:string;vessel_type:string;manufacturer:string;model:string;build_year:string;capacity:string;hull_number:string;regulatory_regime:string;owner_name:string;owner_phone:string;owner_email:string};
export function readVesselDocument(text:string):VesselRead;
export function readVesselLayout(items:{text:string;x:number;y:number;w?:number;h?:number}[]):VesselRead;
export function mergeVesselReads(list:(VesselRead|null|undefined)[]):VesselRead;
