import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {randomUUID} from 'node:crypto';

// Load the actual route and tool registries, replacing only the session and HTTP boundary.
const hooks=registerHooks({resolve(spec,context,next){
 const fixture=source=>({url:'data:text/javascript,'+encodeURIComponent(source),shortCircuit:true});
 if(spec==='next/server')return fixture('export const NextResponse=Response');
 if(spec.endsWith('/lib/supabase'))return fixture('export const configured=()=>true,supabase=()=>globalThis.fixtureDB');
 if(spec.startsWith('.')&&!/\.\w+$/.test(spec))return next(spec+'.ts',context);
 return next(spec,context);
}});
const {POST}=await import('../apps/web/app/api/mary/route.ts');
hooks.deregister();

const thread=randomUUID();
const ask=async message=>{
 const request=new Request('https://example.test/api/mary',{method:'POST',body:JSON.stringify({message,thread})});
 const res=await POST(request);
 return {status:res.status,...await res.json()};
};

test('ERP route previews natural writes and queries only authorized tools',async t=>{
 const calls=[];
 t.mock.method(globalThis,'fetch',async()=>assert.fail('External requests disabled'));
 const db={
  auth:{getUser:async()=>({data:{user:{id:randomUUID()}}})},
  from(name){
   assert.equal(name,'memberships');
   return {select(){return this},eq(){return this},maybeSingle:async()=>({data:{role:'operator'}})};
  },
  async rpc(name,args){
   calls.push(name);
   if(['consume_mary_request','remember_mary_context'].includes(name))return {data:true};
   if(name==='mary_read_shortcut')return {data:{intent:'tasks',period:'today'}};
   if(name==='mary_task_summary')return {data:[{status:'open',task_count:7}]};
   if(name==='staff_booking_summary')return {data:[]};
   throw Error('Unexpected call '+name);
  }
 };
 globalThis.fixtureDB=db;
 t.after(()=>{delete globalThis.fixtureDB});
 const proposal=await ask('Crie uma tarefa para Marina sobre revisar equipamento');
 assert.match(proposal.reply,/Nenhuma alteração foi feita/);
 assert.match(proposal.reply,/criar tarefa \| Marina/);
 assert.deepEqual(calls,['consume_mary_request','remember_mary_context']);
 const bundle=await ask('Mary, reservas e tarefas desta semana');
 assert.match(bundle.reply,/Nenhuma reserva/);
 assert.match(bundle.reply,/Abertas: 7/);
 assert.equal((await ask('tarefas e contas aprovadas hoje')).status,403);
 assert.match((await ask('Atalho | rotina')).reply,/Abertas: 7/);
 assert.equal(calls.includes('mary_obligation_summary'),false);
});
