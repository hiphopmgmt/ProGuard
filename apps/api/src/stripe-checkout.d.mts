export type CheckoutConfig={secret:string;webhook:string;version:string;live:boolean;success:string;cancel:string};
export type StripeEvent={event:string;session:string;id:string;kind:'paid'|'expired'};
export function checkoutConfig(env:Record<string,string|undefined>):CheckoutConfig|null;
export function checkoutParams(job:unknown,c:CheckoutConfig,now?:number):URLSearchParams;
export function createCheckout(job:unknown,c:CheckoutConfig,fetcher?:typeof fetch,now?:number):Promise<{session:string;url:string;expires:string}>;
export function parseStripeEvent(raw:Buffer,signature:unknown,c:CheckoutConfig,now?:number):StripeEvent|null;
export function verifyCheckoutEvent(e:StripeEvent,c:CheckoutConfig,fetcher?:typeof fetch,now?:number):Promise<Record<string,unknown>>;
export function checkoutTick(db:unknown,c:CheckoutConfig,fetcher?:typeof fetch):Promise<{status:string}>;
