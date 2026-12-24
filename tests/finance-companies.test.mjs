import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile,readdir} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {btree_gist} from '@electric-sql/pglite/contrib/btree_gist';
import {financeCompanies,resolveFinanceCompany,financeCompanyQuery,emptyCompanyReport} from '../apps/web/lib/finance-companies.mjs';
import {validateReport} from '../apps/web/lib/mary-finance.mjs';

test('finance company switch defaults to ProGuard and keeps the selected slug',()=>{
 assert.deepEqual(financeCompanies.map(company=>company.name),['ProGuard','Compra e Venda','Porto do Bonfim','ProBoats','Pousada']);
 assert.equal(resolveFinanceCompany(undefined).slug,'proguard');
 assert.equal(resolveFinanceCompany('porto-do-bonfim').name,'Porto do Bonfim');
 assert.equal(resolveFinanceCompany('unknown').slug,'proguard');
 assert.equal(financeCompanyQuery('proguard',{period:'last30'}),'?period=last30');
 assert.equal(financeCompanyQuery('proboats',{period:'today'}),'?empresa=proboats&period=today');
 const sample={from:'2026-12-01',to_exclusive:'2026-12-24',as_of:'2026-12-23',currency:'BRL',basis:'erp_verified_movements',departments:[{id:'dept',name:'Pousada'}],cash:{incoming_minor:'42000',outgoing_minor:'0',net_minor:'42000',count:1},previous:{incoming_minor:'0',outgoing_minor:'0',count:0},open:{receivable_minor:'0',payable_minor:'0',overdue_receivable_minor:'0',overdue_payable_minor:'0',next7_receivable_minor:'0',next7_payable_minor:'0',undated_count:0},pending:{settlements:0,drafts:0,duplicate_evidence_groups:0},daily:[{date:'2026-12-23',incoming_minor:'42000',outgoing_minor:'0'}],by_department:[{id:'dept',name:'Pousada',incoming_minor:'42000',outgoing_minor:'0',count:1}],alerts:[]};
 const empty=validateReport(emptyCompanyReport(sample));
 assert.equal(empty.cash.incoming_minor,'0');
 assert.equal(empty.daily.length,0);
 assert.equal(empty.by_department[0].count,0);
});

test('finance report separates verified cash by company',async t=>{
 const db=new PGlite({extensions:{btree_gist}});
 t.after(()=>db.close());
 await db.exec(`
  create role anon; create role authenticated; create role service_role;
  create schema auth; grant usage on schema auth to authenticated;
  create schema storage; create schema extensions;
  create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,raw_user_meta_data jsonb);
  create function auth.uid() returns uuid language sql as $$ select (current_setting('request.jwt.claims',true)::jsonb->>'sub')::uuid $$;
  create function auth.jwt() returns jsonb language sql as $$ select current_setting('request.jwt.claims',true)::jsonb $$;
  create table storage.objects(name text,bucket_id text,metadata jsonb,archived_at timestamptz,is_delete_marker boolean);
 `);
 const migrations=new URL('../supabase/migrations/',import.meta.url);
 for(const name of (await readdir(migrations)).filter(n=>n.endsWith('.sql')).sort()){
  try{await db.exec(await readFile(new URL(name,migrations),'utf8'));}
  catch(cause){throw new Error(name+' failed: '+cause.message,{cause});}
 }
 const admin='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 const reviewer='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 await db.exec(`
  insert into auth.users(id,email,email_confirmed_at) values
   ('${admin}','finance-admin@example.test',now()),
   ('${reviewer}','finance-review@example.test',now());
  insert into public.memberships(user_id,role,active) values ('${admin}','admin',true),('${reviewer}','admin',true);
 `);
 const dept=(await db.query(`select id from public.departments where name='Pousada'`)).rows[0].id;
 const today=(await db.query(`select (now() at time zone 'America/Fortaleza')::date::text as day`)).rows[0].day;
 async function asUser(id,sql,params=[]){
  await db.query(`select set_config('request.jwt.claims',$1,false)`,[JSON.stringify({sub:id,role:'authenticated',aal:'aal2'})]);
  await db.exec('set role authenticated');
  try{return await db.query(sql,params);}
  finally{await db.exec('reset role');}
 }
 const proguard=financeCompanies[0].id,pousada=financeCompanies[4].id;
 const draftA=(await asUser(admin,`insert into public.finance_drafts(department_id,direction,amount_minor,description,company_id) values ($1,'receivable',15000,'Hospedagem ProGuard',$2) returning id`,[dept,proguard])).rows[0].id;
 const draftB=(await asUser(admin,`insert into public.finance_drafts(department_id,direction,amount_minor,description,company_id) values ($1,'receivable',42000,'Hospedagem Pousada',$2) returning id`,[dept,pousada])).rows[0].id;
 await asUser(reviewer,`select public.review_finance_draft($1,'approved','Conferido')`,[draftA]);
 await asUser(reviewer,`select public.review_finance_draft($1,'approved','Conferido')`,[draftB]);
 const obligations=(await db.query(`select id,company_id,description from public.finance_obligations order by description`)).rows;
 assert.equal(obligations[0].company_id,pousada);
 assert.equal(obligations[1].company_id,proguard);
 for(const row of obligations){
  const settlement=(await asUser(admin,`select public.submit_settlement($1,$2,$3,'pix',$4,$5) as id`,[row.id,row.company_id===proguard?15000:42000,today,'extrato '+row.description,crypto.randomUUID()])).rows[0].id;
  await asUser(reviewer,`select public.review_settlement($1,'verified','Extrato conferido')`,[settlement]);
 }
 const from=today.slice(0,8)+'01';
 const next=(await db.query(`select ($1::date+1)::text as day`,[today])).rows[0].day;
 const all=(await asUser(admin,`select public.finance_report(null,$1,$2) as report`,[from,next])).rows[0].report;
 const onlyProguard=(await asUser(admin,`select public.finance_report(null,$1,$2,$3) as report`,[from,next,proguard])).rows[0].report;
 const onlyPousada=(await asUser(admin,`select public.finance_report(null,$1,$2,$3) as report`,[from,next,pousada])).rows[0].report;
 const onlyBoats=(await asUser(admin,`select public.finance_report(null,$1,$2,$3) as report`,[from,next,financeCompanies[3].id])).rows[0].report;
 assert.equal(all.cash.incoming_minor,'57000');
 assert.equal(onlyProguard.cash.incoming_minor,'15000');
 assert.equal(onlyPousada.cash.incoming_minor,'42000');
 assert.equal(onlyBoats.cash.incoming_minor,'0');
 assert.equal(onlyPousada.pending.drafts,0);
 const pousadaBalances=(await asUser(admin,`select description from public.finance_obligation_balances($1)`,[pousada])).rows;
 assert.deepEqual(pousadaBalances.map(row=>row.description),['Hospedagem Pousada']);
});
