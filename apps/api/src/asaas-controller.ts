import {Body,Controller,ForbiddenException,Headers,HttpCode,Post,ServiceUnavailableException} from '@nestjs/common';
import {createClient} from '@supabase/supabase-js';
import {sandboxConfig,sandboxEvent,sandboxEvidence} from './asaas-sandbox.mjs';

@Controller('webhooks/asaas/sandbox')
export class AsaasSandboxController {
  @Post() @HttpCode(200)
  async receive(@Body() body:unknown,@Headers('asaas-access-token') token:string) {
    const config=sandboxConfig(process.env);
    const url=process.env.ASAAS_SANDBOX_SUPABASE_URL;
    const key=process.env.ASAAS_SANDBOX_SUPABASE_KEY;
    if (!config || !url || !key) throw new ServiceUnavailableException('Sandbox disabled');
    let event;
    try { event=sandboxEvent(body,token,config); }
    catch { throw new ForbiddenException('Invalid webhook'); }
    if (!event) return {received:true};
    try {
      const args=await sandboxEvidence(event,config);
      const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
      const {data,error}=await db.rpc('record_asaas_sandbox_evidence',args);
      if (error || data!==true) throw Error();
      return {received:true};
    } catch { throw new ServiceUnavailableException('Sandbox review pending'); }
  }
}
