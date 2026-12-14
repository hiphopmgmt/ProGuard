import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { withDatabase } from "./db-run.mjs";
import { maryFinanceStore } from "../../apps/api/src/mary-finance-pix.mjs";

await withDatabase(async ({sql,sqlAsync})=>{
 const dept="(select id from public.departments where name='Marina')";
 const manager=randomUUID(), service=randomUUID(), resource=randomUUID();
 const customers=[randomUUID(),randomUUID()];
 sql(`insert into auth.users(id) values('${manager}');
 insert into public.memberships(user_id,role,department_id) values('${manager}','manager',${dept});
 insert into public.customers(id,name,department_id) values('${customers[0]}','Synthetic A',${dept}),('${customers[1]}','Synthetic B',${dept});
 insert into proguard_private.services(id,department_id,code,name,kind,pricing_unit,minimum_minutes,active)
 values('${service}',${dept},'S4-RACE','Race fixture','jetski','hour',60,true);
 insert into proguard_private.booking_resources(id,department_id,name,kind,active) values('${resource}',${dept},'Unit one','jetski',true);
 insert into proguard_private.service_resources(service_id,resource_id) values('${service}','${resource}');`);
 const attempts=await Promise.allSettled(customers.map(customer=>sqlAsync(`
  set request.jwt.claims='{"sub":"${manager}","role":"authenticated","aal":"aal2"}';
  select public.create_booking_hold('${customer}','${service}','${resource}',
   date_trunc('day',now())+interval '2 days',date_trunc('day',now())+interval '2 days 1 hour','${randomUUID()}');
 `)));
 assert.equal(attempts.filter(r=>r.status==='fulfilled').length,1);
 assert.match(attempts.find(r=>r.status==='rejected').reason.stderr,/exclusion constraint/);
 assert.equal(sql(`select count(*) from proguard_private.booking_allocations where resource_id='${resource}' and blocks`),'1');
 const store=maryFinanceStore(async (query,args)=>{
  assert.equal(query,"select proguard_private.mary_pix_sandbox($1::text,$2::jsonb) as value");
  const [action,payload]=args;
  assert.equal(action,'claim_charge');
  assert.equal(payload,'{}');
  return {rows:[{value:JSON.parse(sql("set role mary_pix_sandbox_worker; select coalesce(proguard_private.mary_pix_sandbox('claim_charge','{}'),'null'::jsonb)"))}]};
 });
 assert.equal(await store.claimCharge(),null);
 assert.equal(sql("select has_function_privilege('mary_pix_sandbox_worker','proguard_private.mary_pix_claim_charge(text)','execute')"),'f');
 assert.equal(sql("select has_function_privilege('mary_pix_sandbox_worker','proguard_private.mary_pix_receipt(uuid,uuid)','execute')"),'f');
 console.log('Concurrent reservation protection and sandbox principal isolation passed');
});
