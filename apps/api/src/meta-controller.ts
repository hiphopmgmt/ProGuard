import {Controller,Get,Post,Param,Query,Headers,Req,HttpCode,ForbiddenException,BadRequestException,ServiceUnavailableException} from '@nestjs/common';
import {createClient} from '@supabase/supabase-js';
import {validChallenge} from './meta-ingress.mjs';
import {parseCommunication} from './meta-communication.mjs';
function config(channel:string){
 if(!['whatsapp','instagram'].includes(channel))throw new BadRequestException('Invalid channel');
 if(process.env.META_INGRESS_ENABLED!=='true')throw new ServiceUnavailableException('Ingress disabled');
 const prefix=channel==='whatsapp'?'META_WA_':'META_IG_';
 const secret=process.env[prefix+'APP_SECRET'],token=process.env[prefix+'VERIFY_TOKEN'],account=process.env[prefix+'ACCOUNT_ID'],recipient=process.env[prefix+'RECIPIENT_ID'];
 const url=process.env.SUPABASE_URL,key=process.env.META_INGRESS_SUPABASE_KEY;
 if(!secret||!token||!account||!recipient||!url||!key)throw new ServiceUnavailableException('Ingress not configured');
 return {secret,token,account,recipient,url,key};
}
@Controller('webhooks/meta')
export class MetaIngressController{
 @Get(':channel') verify(@Param('channel') channel:string,@Query('hub.mode') mode:string,@Query('hub.verify_token') token:string,@Query('hub.challenge') challenge:string){
  const c=config(channel);if(!validChallenge(mode,token,challenge,c.token))throw new ForbiddenException();return challenge;
 }
 @Post(':channel') @HttpCode(200) async receive(@Param('channel') channel:string,@Headers('x-hub-signature-256') signature:string,@Req() req:{rawBody?:Buffer}){
  const c=config(channel);if(!req.rawBody)throw new BadRequestException('Raw body required');
  const media=channel==='whatsapp'&&process.env.MARY_WHATSAPP_MEDIA_ENABLED==='true'&&process.env.MARY_MULTIMODAL_PRIVACY_APPROVED==='true';
  let batch;try{batch=parseCommunication(req.rawBody,signature,c.secret,channel,c.account,c.recipient,media)}catch{throw new ForbiddenException('Invalid webhook');}
  if(!batch.events.length&&!batch.receipts.length)return {received:true};
  // Dedicated server-side key; never used by staff request path or sent to browsers.
  const db=createClient(c.url,c.key,{auth:{persistSession:false,autoRefreshToken:false}});
  const {error}=await db.rpc(media&&batch.events.some(e=>e.review)?'receive_mary_review_media':'receive_meta_communication',{p_channel:channel,p_account:c.account,p_recipient:c.recipient,p_hash:batch.bodySha256,p_events:batch.events,p_receipts:batch.receipts});
  if(error)throw new ServiceUnavailableException('Ingress persistence failed');
  return {received:true};
 }
}
