import type {Slot} from './data';

type Point={x:number;y:number};
type Face={d:string;fill:string;opacity:number};
export type SceneBay={
  code:string; block:string; kind:string; anchor:'start'|'end';
  labelRoom:number|null; rowHeight:number; label:Point; center:Point; outline:string; codePx:number;
};
export type JetStamp={
  key:string; facing:number; hull:string; opacity:number;
  paint:{hull:string;panel:string;seat:string;hood:string};
  x:number; y:number; w:number; h:number;
};
export type LaunchStamp={x:number;y:number;w:number;h:number;facing:number;opacity:number;hull:string;panel:string};
export type Scene={
  launches:LaunchStamp[];
  width:number; height:number; columns:string[][]; bays:SceneBay[];
  ground:Face[]; shadows:Face[]; solids:Face[]; stamps:JetStamp[]; empty:boolean;
};

export function composeScene(slots:Slot[],pair:boolean,width:number,height:number,options?:{heat?:boolean;phone?:boolean;view?:{x:number;y:number;zoom:number}}):Scene;
export function clampPan(x:number,y:number,viewW:number,viewH:number,width:number,height:number,zoom:number):Point;
export function panToCenter(x:number,y:number,viewW:number,viewH:number,width:number,height:number,zoom:number):Point;
export function clampZoom(value:number):number;
export function baySummary(slot:Slot,flags?:{heat:boolean;selected:boolean;highlighted:boolean}):string;
export function paintOf(value:string|null):{hull:string;accent:string|null;label:string;neutral:boolean};
export function kindOf(type:string|null):string;
export type JetOverride={hull?:string;panel?:string;seat?:string;hood?:string};
export function jetOverride(value:unknown):JetOverride|null;
export function jetPaint(value:string|null,override?:JetOverride|null):{hull:string;panel:string;seat:string;hood:string;accent:string|null;label:string;neutral:boolean};
export function renderCraft(kind:string,input:string|null|{document?:string|null;paint?:JetOverride|null},width:number,height:number,view?:string):{width:number;height:number;paths:Face[]};
export function jetPicture(input:string|null|{hull:string;panel:string;seat:string;hood:string}):{width:number;height:number;paths:Face[];key:string};

export function launchPaint(input:string|null,override?:JetOverride|null):{hull:string;panel:string};
export function isLaunch(type:string|null):boolean;
