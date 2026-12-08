import 'reflect-metadata';
import { Module, Controller, Get, Post, Patch, Query, Headers, Body, Param, UnauthorizedException, ForbiddenException, BadRequestException, ConflictException, ServiceUnavailableException, NotFoundException } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { createClient } from '@supabase/supabase-js';
import { validateCustomer,isUuid } from './validation.mjs';
import {MetaIngressController} from './meta-controller.js';
import {OpsController} from './ops-controller.js';
import {StripeController} from './stripe-controller.js';
import {validateWorkflow} from './workflows.mjs';
async function authorized(header:string|undefined,roles=['admin','manager','operator']){
 const match=/^Bearer ([^ ]+)$/.exec(header||'');if(!match)throw new UnauthorizedException();
 const url=process.env.SUPABASE_URL,key=process.env.SUPABASE_PUBLISHABLE_KEY;if(!url||!key)throw new ServiceUnavailableException('Supabase not configured');
 const db=createClient(url,key,{global:{headers:{Authorization:`Bearer ${match[1]}`}},auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await db.auth.getUser(match[1]);if(error||!data.user)throw new UnauthorizedException();
 const {data:m,error:e}=await db.from('memberships').select('role,department_id,active').eq('user_id',data.user.id).eq('active',true).maybeSingle();
 if(e||!m||!roles.includes(m.role))throw new ForbiddenException();
 // Data API RLS independently enforces MFA assurance and department scope.
 return db;
}
function dbError(error:{code:string}|null){if(!error)return;if(error.code==='42501')throw new ForbiddenException();if(error.code==='PGRST116')throw new NotFoundException();if(['23505','23P01'].includes(error.code))throw new ConflictException('Conflicting or duplicate operation');if(['23503','23514','22P02','22023'].includes(error.code))throw new BadRequestException('Invalid data or state');throw new ServiceUnavailableException('Database operation failed');}
function clean(body:unknown){try{return validateCustomer(body)}catch{throw new BadRequestException('Invalid customer data')}}
function checkId(id:string){if(!isUuid(id))throw new BadRequestException('Invalid customer id');}
function workflow(kind:string,body:unknown){try{return validateWorkflow(kind,body)}catch{throw new BadRequestException('Invalid workflow payload')}}
@Controller()
class AppController {
 @Get('health') health(){return {status:'alive',database:'not checked'};}
 @Get('customers') async list(@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('customers').select('id,name,email,phone,department_id,created_at').is('archived_at',null).order('created_at',{ascending:false}).limit(100);dbError(error);return data;}
 @Get('departments') async departments(@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('departments').select('id,name').order('name');dbError(error);return data;}
 @Post('customers') async create(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('customers').insert(clean(body)).select('id').single();dbError(error);return data;}
 @Patch('customers/:id') async update(@Param('id') id:string,@Body() body:unknown,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {department_id,...patch}=clean(body);const {data,error}=await db.from('customers').update(patch).eq('id',id).eq('department_id',department_id).is('archived_at',null).select('id').single();dbError(error);return data;}
 @Post('customers/:id/archive') async archive(@Param('id') id:string,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {data,error}=await db.from('customers').update({archived_at:new Date().toISOString()}).eq('id',id).is('archived_at',null).select('id').single();dbError(error);return data;}
 @Get('crm/notes/:id') async notes(@Param('id') id:string,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {data,error}=await db.from('crm_notes').select('id,customer_id,author_id,body,created_at').eq('customer_id',id).order('created_at',{ascending:false}).limit(100);dbError(error);return data;}
 @Post('crm/notes') async note(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('crm_notes').insert(workflow('note',body)).select('id').single();dbError(error);return data;}
 @Get('tasks') async tasks(@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('operational_tasks').select('id,department_id,title,description,due_at,status,created_at').order('created_at',{ascending:false}).limit(100);dbError(error);return data;}
 @Post('tasks') async task(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('operational_tasks').insert(workflow('task',body)).select('id').single();dbError(error);return data;}
 @Patch('tasks/:id/status') async taskStatus(@Param('id') id:string,@Body() body:unknown,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {data,error}=await db.from('operational_tasks').update(workflow('task_status',body)).eq('id',id).select('id,status').single();dbError(error);return data;}
 @Get('finance/drafts') async financeDrafts(@Headers('authorization') auth?:string){const db=await authorized(auth,['admin','finance']);const {data,error}=await db.from('finance_drafts').select('id,department_id,direction,amount_minor,currency,description,due_date,status,created_at').order('created_at',{ascending:false}).limit(100);dbError(error);return data;}
 @Post('finance/drafts') async financeDraft(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth,['admin','finance']);const {data,error}=await db.from('finance_drafts').insert(workflow('finance',body)).select('id,status').single();dbError(error);return data;}
 @Get('finance/draft-summary') async financeSummary(@Query('from') from:string,@Query('to') to:string,@Headers('authorization') auth?:string){const db=await authorized(auth,['admin','finance']);const {data,error}=await db.rpc('finance_draft_summary',workflow('date_period',{from,to}));dbError(error);return {basis:'drafts_only',data};}
 @Get('bookings') async bookings(@Query('from') from:string,@Query('to') to:string,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.rpc('list_staff_bookings',workflow('period',{from,to}));dbError(error);return data;}
 @Post('bookings/hold') async hold(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.rpc('create_booking_hold',workflow('hold',body));dbError(error);return data;}
 @Post('bookings/:id/release') async release(@Param('id') id:string,@Body() body:unknown,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {data,error}=await db.rpc('release_booking_hold',{p_id:id,...workflow('release',body)});dbError(error);return data;}
 @Get('mary/reviews') async reviews(@Headers('authorization') auth?:string){const db=await authorized(auth,['admin','manager','operator','finance']);const {data,error}=await db.from('mary_review_requests').select('id,department_id,channel,action_type,summary,status,created_at,reviewed_at').order('created_at',{ascending:false}).limit(100);dbError(error);return data;}
 @Post('mary/reviews') async review(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth,['admin','manager','operator','finance']);const {data,error}=await db.from('mary_review_requests').insert(workflow('review',body)).select('id,status').single();dbError(error);return data;}
 @Patch('mary/reviews/:id/decision') async reviewDecision(@Param('id') id:string,@Body() body:unknown,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth,['admin','manager','finance']);const {data,error}=await db.from('mary_review_requests').update(workflow('review_decision',body)).eq('id',id).select('id,status,reviewed_at').single();dbError(error);return data;}

 @Get('catalog/services') async services(@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.rpc('list_staff_services');dbError(error);return data;}
 @Get('catalog/services/:id/resources') async resources(@Param('id') id:string,@Query('from') from:string,@Query('to') to:string,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const p=workflow('period',{from,to});const {data,error}=await db.rpc('find_exclusive_resources',{p_service:id,p_start:p.p_from,p_end:p.p_to});dbError(error);return {basis:'candidate_exclusive_resources',confirmation_required:true,data};}
 @Get('mary/erp/booking-summary') async maryBookings(@Query('from') from:string,@Query('to') to:string,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.rpc('staff_booking_summary',workflow('period',{from,to}));dbError(error);return {basis:'authorized_booking_records_by_service_start',data};}

 @Get('finance/obligations') async obligations(@Headers('authorization') auth?:string){const db=await authorized(auth,['admin','finance']);const {data,error}=await db.from('finance_obligations').select('id,draft_id,department_id,direction,amount_minor,currency,description,due_date,created_at').order('created_at',{ascending:false}).limit(100);dbError(error);return {basis:'approved_obligations_not_settlement',data};}
 @Post('finance/drafts/:id/review') async financeReview(@Param('id') id:string,@Body() body:unknown,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth,['admin','finance']);const {data,error}=await db.rpc('review_finance_draft',{p_id:id,...workflow('finance_decision',body)});dbError(error);return data;}

}
@Module({controllers:[AppController,MetaIngressController,OpsController,StripeController]}) class AppModule{}
const app=await NestFactory.create(AppModule,{rawBody:true});app.setGlobalPrefix('v1');await app.listen(Number(process.env.PORT||3001),'0.0.0.0');
