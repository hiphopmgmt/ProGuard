const prefixes=Object.freeze({lancha:'RL',restaurante:'RR',jetski:'RJ',catamaran:'RC',pousada:'RP',evento:'RE',garagem:'RG',zeladoria:'RZ'});
export function timestamp(value){
 if(typeof value!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(value))throw new Error('UTC ISO timestamp required');
 const t=Date.parse(value);if(!Number.isFinite(t)||new Date(t).toISOString()!==value)throw new Error('Invalid timestamp');return t;
}
export function interval(start,end,beforeMinutes=0,afterMinutes=0){
 const s=timestamp(start),e=timestamp(end);if(e<=s)throw new Error('Invalid interval');
 if(![beforeMinutes,afterMinutes].every(n=>Number.isSafeInteger(n)&&n>=0&&n<=10080))throw new Error('Invalid buffer');
 const a=s-beforeMinutes*60000,b=e+afterMinutes*60000;if(!Number.isFinite(new Date(a).valueOf())||!Number.isFinite(new Date(b).valueOf()))throw new Error('Interval overflow');return {start:a,end:b};
}
export function overlaps(a,b){return a.start<b.end&&b.start<a.end;}
export function bookingCode(kind,start,sequence){
 if(!Object.hasOwn(prefixes,kind))throw new Error('Unknown service');timestamp(start);
 if(!Number.isSafeInteger(sequence)||sequence<1||sequence>999)throw new Error('Daily sequence exhausted or invalid');
 const date=new Intl.DateTimeFormat('en-GB',{timeZone:'America/Fortaleza',day:'2-digit',month:'2-digit',year:'2-digit'}).formatToParts(new Date(start));
 const part=type=>date.find(p=>p.type===type).value;return '#'+prefixes[kind]+part('day')+part('month')+part('year')+String(sequence).padStart(3,'0');
}
export function assertRentalDuration(kind,start,end){const r=interval(start,end);if(['lancha','jetski','catamaran'].includes(kind)&&r.end-r.start<3600000)throw new Error('Rental requires at least one hour');return r;}
// Inputs are trusted internal domain facts, never customer-provided proof or flags.
// Mary v1: payment evidence never confirms a booking. CONFIRM requires a verified
// human approval from an authorized ERP actor; caller must derive it server-side.
export function nextBookingState(booking,event,now){
 const t=timestamp(now),s=booking.status;
 const holding=['HELD','PENDING_PAYMENT'].includes(s);
 const expired=holding&&timestamp(booking.holdExpiresAt)<=t;
 if(event==='HOLD'&&s==='DRAFT'&&booking.allocationValid===true&&timestamp(booking.holdExpiresAt)>t)return 'HELD';
 if(event==='REQUEST_PAYMENT'&&s==='HELD'&&!expired&&booking.allocationValid===true&&booking.payAtVenueAuthorized!==true&&booking.paymentVerified!==true)return 'PENDING_PAYMENT';
 if(event==='EXPIRE'&&holding&&expired)return 'EXPIRED';
 if(event==='CONFIRM'&&holding){if(!expired&&booking.humanApprovalVerified===true&&booking.allocationValid===true&&(booking.paymentVerified===true||booking.payAtVenueAuthorized===true))return 'CONFIRMED';throw new Error('Confirmation prerequisites not met');}
 if(event==='VERIFIED_PAYMENT'&&booking.paymentVerified===true){if(holding&&!expired&&booking.allocationValid===true)return 'PENDING_PAYMENT';if(holding||s==='EXPIRED'||s==='CANCELLED')return 'NEEDS_RECONCILIATION';if(s==='CONFIRMED'||s==='NEEDS_RECONCILIATION')return s;}
 if(event==='CANCEL'&&['DRAFT','HELD','PENDING_PAYMENT','CONFIRMED'].includes(s))return 'CANCELLED';
 if(event==='CHECK_IN'&&s==='CONFIRMED')return 'CHECKED_IN';
 if(event==='START'&&['CONFIRMED','CHECKED_IN'].includes(s))return 'IN_PROGRESS';
 if(event==='COMPLETE'&&['CHECKED_IN','IN_PROGRESS'].includes(s))return 'COMPLETED';
 if(event==='NO_SHOW'&&s==='CONFIRMED')return 'NO_SHOW';
 throw new Error('Invalid booking transition');
}
