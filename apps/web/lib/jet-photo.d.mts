export type PhotoPaint=Record<'hull'|'panel'|'seat'|'hood',string>;
export function photoPaint(data:Uint8ClampedArray,width:number,height:number):PhotoPaint|null;
export function validPhotoPaint(value:unknown):value is PhotoPaint;
