import test from "node:test";
import assert from "node:assert/strict";
import {maryFinanceSandbox} from "../apps/api/src/mary-finance-pix.mjs";

const thread="7d4d4272-a44d-48b3-a465-ef66080bf71b";
const obligation="d16c1a38-cf0d-4b30-9fb5-1d5a6b3a6c7d";
const charge="e1fb3b92-a4d1-4b7b-8113-09394d5a16fa";
const now=Date.parse("2026-12-14T12:00:00Z");
const due="2026-12-14";
const env={ASAAS_MODE:"sandbox",ASAAS_SANDBOX_ENABLED:"true",ASAAS_SANDBOX_APPROVED:"true",
 ASAAS_SANDBOX_API_KEY:"synthetic-sandbox-key-".repeat(2),
 ASAAS_SANDBOX_WEBHOOK_TOKEN:"synthetic-webhook-token-".repeat(2)};
const author=(id,amount_minor,paid_minor=0)=>({id,amount_minor,paid_minor,currency:"BRL",customer_id:"cus_synthetic"});
const items=[author("first",75000),author(obligation,25000,5000)];

test("ERP Pix adapter uses approved 950 BRL consolidated or 200 BRL individual balance",async()=>{
 for(const selected of [null,obligation]){
  let reads=0,calls=0;
  const amount=selected?20000:95000;
  const activeItems=selected?[items[1]]:items;
  const sandbox=maryFinanceSandbox({env,clock:()=>now,query:async(sql,[operation,payload])=>{
   assert.match(sql,/mary_pix_sandbox\(\$1/);
   assert.equal(operation,"balance");
   assert.deepEqual(JSON.parse(payload),{thread,obligation:selected});
   reads++;
   return {rows:[{value:{thread,authorized:true,complete:true,customer_id:"cus_synthetic",items:activeItems,
    job:{id:charge,mode:"sandbox",customer_id:"cus_synthetic",provider_payment_id:"pay_synthetic",
      approved:true,due_date:due,amount_minor:amount,allocations:activeItems.map(i=>[i.id,i.amount_minor-i.paid_minor])}}}]};
  },fetcher:async(url)=>{
   calls++;
   assert.match(url,/^https:\/\/api-sandbox\.asaas\.com\//);
   return Response.json(url.endsWith("pixQrCode")?{payload:"000201010212synthetic",
     expirationDate:"2026-12-14 20:00:00"}:
    {object:"payment",id:"pay_synthetic",customer:"cus_synthetic",externalReference:charge,billingType:"PIX",
      value:amount/100,dueDate:due,deleted:false,status:"PENDING"});
  }});
  assert.equal((await sandbox.copy(thread,selected)).amount_minor,amount);
  assert.equal(reads,2);
  assert.equal(calls,2);
 }
});
