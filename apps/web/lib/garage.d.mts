export type Measure='length_m'|'beam_m'|'height_m'|'displacement_kg';
export type Kind='jet'|'boat'|'catamaran'|'other';
export type Rules=Partial<Record<Measure,number>> & {
  types?:Kind[]; covered?:boolean; trailer?:'any'|'required'|'forbidden';
};
export type Slot=Partial<Record<Measure,string|null>> & {
  code:string; block:string; rules:Rules; occupied:boolean; vessel_id:string|null;
  name:string|null; registration:string|null; owner_name:string|null; vessel_type:string|null;
  stage:string|null; fuel_percent:number|null; last_engine_turn:string|null; last_use:string|null;
  finance_pending:number; engine_due:boolean; expired:number; fuel_alert:boolean; trips:number;
  jet_paint?:import('./jet-photo.mjs').PhotoPaint|null; photo_revision?:string|null;
  has_photo:boolean; version:number|null; heat:number; warning:boolean; restricted:boolean;
  manufacturer:string|null; model:string|null; hull_color:string|null; trailer:string|null;
  pending:number; maintenance:number; overdue:number; incompatible:string|null;
  department_id:string|null; planned_departure:string|null; planned_return:string|null;
};
export type GarageData={
  blocks:{code:string;label:string}[]; slips:Slot[]; unslotted:Slot[];
  schedule:{vessel_id:string;name:string;code:string|null;time:string;label:string;late:boolean;planned:string|null;stage:string;owner_name?:string|null;responsible?:string|null;destination?:string|null;occupancy?:number|null;planned_departure?:string|null;planned_return?:string|null}[];
  manage:boolean; admin:boolean;
};
export const dimensions:Record<Measure,string>;
export const kinds:Record<Kind,string>;
export const stages:Record<string,string>;
export function garageData(snapshot:unknown,role:string):GarageData|null;
export function vesselKind(type:string|null):Kind|null;
export function mismatch(slot:Slot,vessel:Slot):string|null;
export function matches(slot:Slot,query:string):boolean;
export function askMary(query:string,slots:Slot[],now?:number):{codes:string[];message:string};
