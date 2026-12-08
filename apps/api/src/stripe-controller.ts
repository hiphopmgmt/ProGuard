import {Controller,Post,Req,Headers,HttpCode,ForbiddenException,ServiceUnavailableException} from '@nestjs/common';
import {createClient} from '@supabase/supabase-js';import {checkoutConfig,parseStripeEvent,verifyCheckoutEvent} from './stripe-checkout.mjs';
@Controller('webhooks/stripe')
export class StripeController{
 @Post() @HttpCode(200) async receive(@Req() req:{rawBody?:Buffer},@Headers('stripe-signature') signature:string){
 let config;try{config=checkoutConfig(process.env)}catch{throw new ServiceUnavailableException('Checkout unavailable');}
 const url=process.env.SUPABASE_URL,key=process.env.STRIPE_SUPABASE_KEY;if(!config||!url||!key)throw new ServiceUnavailableException('Checkout disabled');
 let event;try{if(!req.rawBody)throw Error();event=parseStripeEvent(req.rawBody,signature,config)}catch{throw new ForbiddenException('Invalid webhook');}
 if(!event)return {received:true};
 try{const data=await verifyCheckoutEvent(event,config);const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});const result=await db.rpc('record_payment_checkout_event',data);if(result.error||result.data!==true)throw Error();return {received:true};}catch{throw new ServiceUnavailableException('Checkout reconciliation pending');}
 }
}
