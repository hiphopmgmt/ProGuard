import {Controller,Post,Req,Headers,HttpCode,ForbiddenException,ServiceUnavailableException} from '@nestjs/common';
import {createClient} from '@supabase/supabase-js';
import {opsConfig,parseOpsTrigger,runOpsTick} from './ops-core.mjs';
@Controller('integrations/n8n')
export class OpsController{
 @Post('tick') @HttpCode(200) async tick(@Req() req:{rawBody?:Buffer},@Headers('x-proguard-signature') signature:string,@Headers('x-proguard-timestamp') timestamp:string){
  let config;try{config=opsConfig(process.env,'n8n')}catch{throw new ServiceUnavailableException('Integration unavailable');}if(!config)throw new ServiceUnavailableException('Integration disabled');
  let runId;try{if(!req.rawBody)throw Error();runId=parseOpsTrigger(req.rawBody,signature,timestamp,config.secret)}catch{throw new ForbiddenException('Invalid trigger');}
  try{const db=createClient(config.url,config.key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});const result=await runOpsTick(db,'n8n',runId);return {status:result.status};}catch{throw new ServiceUnavailableException('Tick failed');}
 }
}
