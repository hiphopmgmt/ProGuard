export type NauticalReview={type:'tie'|'tiem'|'csn'|'cha'|'insurance'|'ambiguous';label:string;suggestions:{key:string;label:string;value:string|number;requiresApproval:true}[];warnings:string[];reviewOnly:true};
export function extractNauticalReview(source:string):NauticalReview|null;
export function nauticalReviewText(review:NauticalReview):string;
