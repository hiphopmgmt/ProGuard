export const vesselTypes:string[];
export const manufacturers:string[];
export const models:string[];
export type VesselRead={name:string;registration:string;vessel_type:string;manufacturer:string;model:string;build_year:string;owner_name:string};
export function readVesselDocument(text:string):VesselRead;
