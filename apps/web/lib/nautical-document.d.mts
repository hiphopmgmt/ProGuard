export const vesselTypes:string[];
export const manufacturers:string[];
export const models:string[];
export type VesselRead={name:string;registration:string;vessel_type:string;manufacturer:string;model:string;build_year:string;capacity:string;hull_number:string;regulatory_regime:string;owner_name:string;owner_phone:string;owner_email:string;length_m:string;beam_m:string;gross_tonnage:string;passenger_limit:string;crew_limit:string;engine_count:string;propulsion:string;hull_material:string;navigation_area:string;activity:string;title_expiry:string;registration_date:string;jurisdiction:string;motor_1_brand:string;motor_1_serial:string;motor_2_brand:string;motor_2_serial:string;motor_3_brand:string;motor_3_serial:string;motor_4_brand:string;motor_4_serial:string;hull_color:string};
export function hullPaint(value:string):{hex:string;known:boolean};
export function readVesselDocument(text:string):VesselRead;
export function readVesselLayout(items:{text:string;x:number;y:number;w?:number;h?:number}[]):VesselRead;
export function mergeVesselReads(list:(Partial<VesselRead>|null|undefined)[]):VesselRead;
