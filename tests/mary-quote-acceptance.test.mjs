import test from 'node:test';
import assert from 'node:assert/strict';
import {quoteAcceptanceCommand,acceptQuote} from '../apps/web/lib/mary-quote-acceptance.mjs';
const id='7d4d4272-a44d-48b3-a465-ef66080bf71b',booking='d16c1a38-cf0d-4b30-9fb5-1d5a6b3a6c7d',now=new Date('2026-12-11T18:00:00Z');
const command='Registrar aceite de cotação | '+id+' | aceite registrado no atendimento | CONFIRMO';
test('explicit confirmation and authorized role required before calling RPC',async()=>{
 const rpc=()=>assert.fail('RPC invoked');assert.equal(quoteAcceptanceCommand('quero reservar'),null);assert.equal((await acceptQuote(quoteAcceptanceCommand(command),'finance',rpc)).status,403);assert.equal((await acceptQuote(quoteAcceptanceCommand(command.replace('CONFIRMO','sim')),'manager',rpc)).status,400);
});
test('transactional conversion reports temporary hold, never confirmed booking',async()=>{
 const r=await acceptQuote(quoteAcceptanceCommand(command),'operator',async(name,args)=>{assert.equal(name,'convert_mary_quote');assert.deepEqual(args,{p_id:id,p_evidence:'aceite registrado no atendimento'});return {id:booking,version:1,status:'HELD',hold_expires_at:'2026-12-11T18:15:00Z'};},now);
 assert.match(r.reply,/bloqueio temporário/);assert.match(r.reply,/confirmação exige revisão humana/);
});
test('replayed or expired results are not described as fresh holds',async()=>{
 for(const state of ['HELD','EXPIRED','CONFIRMED']){const r=await acceptQuote(quoteAcceptanceCommand(command),'manager',async()=>({id:booking,version:2,status:state,hold_expires_at:'2026-12-11T17:00:00Z'}),now);assert.match(r.reply,/nenhuma nova confirmação/);}
 let calls=0;await assert.rejects(acceptQuote(quoteAcceptanceCommand(command),'manager',async()=>{calls++;throw Error('timeout')},now));assert.equal(calls,1);
});
