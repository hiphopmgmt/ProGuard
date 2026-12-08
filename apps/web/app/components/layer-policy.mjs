// Shared priority policy: the last opened layer at the highest priority owns Escape/focus.
export function topLayer(layers){return layers.reduce((top,item)=>!top||item.priority>=top.priority?item:top,null)}
export function canRestoreFocus(before,after,contains){return !after||after===before||contains}
export function isHorizontalSwipe(dx,dy){return dx>65&&dx>Math.abs(dy)*1.5}
