import 'reflect-metadata';
import { Module, Controller, Get, Post, Patch, Headers, Body, Param, UnauthorizedException, ForbiddenException, BadRequestException, ServiceUnavailableException, NotFoundException } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { createClient } from '@supabase/supabase-js';
import { validateCustomer,isUuid } from './validation.mjs';
async function authorized(header:string|undefined){
 const match=/^Bearer ([^ ]+)$/.exec(header||'');if(!match)throw new UnauthorizedException();
 const url=process.env.SUPABASE_URL,key=process.env.SUPABASE_PUBLISHABLE_KEY;if(!url||!key)throw new ServiceUnavailableException('Supabase not configured');
 const db=createClient(url,key,{global:{headers:{Authorization:`Bearer ${match[1]}`}},auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await db.auth.getUser(match[1]);if(error||!data.user)throw new UnauthorizedException();
 const {data:m,error:e}=await db.from('memberships').select('role,department_id,active').eq('user_id',data.user.id).eq('active',true).maybeSingle();
 if(e||!m||!['admin','manager','operator'].includes(m.role))throw new ForbiddenException();
 // Data API RLS independently enforces MFA assurance and department scope.
 return db;
}
function dbError(error:{code:string}|null){if(!error)return;if(error.code==='42501')throw new ForbiddenException();if(error.code==='PGRST116')throw new NotFoundException();if(['23503','23514','22P02'].includes(error.code))throw new BadRequestException('Invalid customer data');throw new ServiceUnavailableException('Database operation failed');}
function clean(body:unknown){try{return validateCustomer(body)}catch{throw new BadRequestException('Invalid customer data')}}
function checkId(id:string){if(!isUuid(id))throw new BadRequestException('Invalid customer id');}
@Controller()
class AppController {
 @Get('health') health(){return {status:'alive',database:'not checked'};}
 @Get('customers') async list(@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('customers').select('id,name,email,phone,department_id,created_at').is('archived_at',null).order('created_at',{ascending:false}).limit(100);dbError(error);return data;}
 @Get('departments') async departments(@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('departments').select('id,name').order('name');dbError(error);return data;}
 @Post('customers') async create(@Body() body:unknown,@Headers('authorization') auth?:string){const db=await authorized(auth);const {data,error}=await db.from('customers').insert(clean(body)).select('id').single();dbError(error);return data;}
 @Patch('customers/:id') async update(@Param('id') id:string,@Body() body:unknown,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {department_id,...patch}=clean(body);const {data,error}=await db.from('customers').update(patch).eq('id',id).eq('department_id',department_id).is('archived_at',null).select('id').single();dbError(error);return data;}
 @Post('customers/:id/archive') async archive(@Param('id') id:string,@Headers('authorization') auth?:string){checkId(id);const db=await authorized(auth);const {data,error}=await db.from('customers').update({archived_at:new Date().toISOString()}).eq('id',id).is('archived_at',null).select('id').single();dbError(error);return data;}
}
@Module({controllers:[AppController]}) class AppModule{}
const app=await NestFactory.create(AppModule);app.setGlobalPrefix('v1');await app.listen(Number(process.env.PORT||3001),'0.0.0.0');
