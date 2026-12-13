import { PGlite } from "@electric-sql/pglite";
import assert from "node:assert/strict";
import fs from "node:fs";
const db = new PGlite();
const sql = (prefix) =>
  fs.readFileSync(
    "supabase/migrations/" +
      fs.readdirSync("supabase/migrations").find((x) => x.startsWith(prefix)),
    "utf8",
  );
const thread = "00000000-0000-4000-8000-000000000001";
await db.exec(`
create role anon; create role authenticated;
create schema auth;create schema proguard_private;
set search_path=proguard_private,public;
create function auth.jwt() returns jsonb language sql as $$select '{"role":"service_role"}'::jsonb$$;
create table public.customers(id uuid,department_id uuid,archived_at timestamptz);
create table mary_customer_links(thread_id uuid,customer_id uuid,state text,expires_at timestamptz,closed_at timestamptz);
create table mary_privacy_requests(customer_id uuid,kind text);
create table nautical_vessels(id uuid default gen_random_uuid(),name text,registration text,department_id uuid,owner_id uuid);
create table mary_threads(id uuid primary key,state text,channel text,account_ref text,recipient_ref text,sender_ref text,department_id uuid);
create table channel_inbox(id uuid primary key default gen_random_uuid(),status text,message_kind text,message_text text,channel text,provider_account_id text,provider_recipient_id text,sender_ref text,department_id uuid,provider_event_at timestamptz,received_at timestamptz default clock_timestamp());
create table mary_inbound_drafts(inbox_id uuid,thread_id uuid,reason text,draft text,intent text);
create table mary_public_kb_control(enabled boolean,enabled_at timestamptz);
insert into mary_public_kb_control values(true,now()-interval '1 day');
create table meta_channel_accounts(channel text,provider_account_id text,provider_recipient_id text,department_id uuid,active boolean,outbound_enabled boolean);
create table mary_staff_whatsapp_receipts(inbox_id uuid,thread_id uuid,reply text,staff_user uuid,department_id uuid);
create table mary_handoff_cases(inbox_id uuid,thread_id uuid,department_id uuid,state text);
create table mary_semantic_jobs(inbox_id uuid,action text);
create function mary_public_question_normalize(text) returns text language sql as $$select lower($1)$$;
create function mary_public_match(text) returns table(topic text,answer text) language sql as $$select null::text,null::text$$;
create function mary_audio_text(uuid) returns text language sql as $$select null::text$$;
create function mary_semantic_render(uuid,uuid) returns text language sql as $$select null::text$$;
create function mary_staff_channel_allowed(uuid,uuid,uuid) returns boolean language sql as $$select false$$;
create function mary_bounded_conversation_reply(text,text,text,text,text,text,boolean) returns text language sql as $$select null::text$$;
create function meta_allowed(uuid,text,text) returns boolean language sql as $$select true$$;
insert into mary_threads values('${thread}','review_only','whatsapp','1172289471849809','1418409091364984','fixture','${thread}');
insert into meta_channel_accounts select channel,account_ref,recipient_ref,department_id,true,true from mary_threads;
insert into public.customers values('${thread}','${thread}',null);
insert into mary_customer_links values('${thread}','${thread}','verified',now()+interval '1 day',null);
`);
await db.exec(
  sql("20261210183930").split(
    "alter table proguard_private.mary_contextual_turns enable",
  )[0],
);
await db.exec(sql("20261211184041").split("revoke execute")[0]);
await db.exec(sql("20261213000500"));
let id;
async function ask(text) {
  id = (
    await db.query(
      "insert into channel_inbox(status,message_kind,message_text,channel,provider_account_id,provider_recipient_id,sender_ref,department_id,provider_event_at) select 'queued','text',$1,channel,account_ref,recipient_ref,sender_ref,department_id,clock_timestamp() from mary_threads returning id",
      [text],
    )
  ).rows[0].id;
  const reply = (
    await db.query("select mary_contextual_turn($1,$2) as reply", [id, thread])
  ).rows[0].reply;
  await db.query(
    "insert into mary_inbound_drafts values($1,$2,'contextual_turn',$3,'customer_support')",
    [id, thread, reply],
  );
  return reply;
}
const candidate = () =>
  db.query("select * from mary_public_candidate($1)", [id]);
const launch = () => ask("solicitar descida");
const add = (name) =>
  db.query(
    "insert into nautical_vessels(name,registration,department_id,owner_id) values($1,$1,$2,$2)",
    [name, thread],
  );
await db.exec(
  `insert into nautical_vessels(name,registration,department_id,owner_id) values('Private','ABC','${thread}',gen_random_uuid())`,
);
assert.doesNotMatch(await launch(), /Private|número/);
await add("Aurora");
assert.match(await launch(), /Aurora.*\n\nPara qual dia/);
await add("Brisa");
const menu = await launch();
assert.match(menu, /1\. Aurora.*\n2\. Brisa/);
assert.doesNotMatch(menu, /Private/);
assert.equal((await candidate()).rows[0].answer, menu);
assert.match(await ask("9"), /Responda/);
assert.match(await ask("2"), /Brisa.*\n\nPara qual dia/);
assert.equal(
  (
    await db.query(
      "select launch_vessel=v.id ok from mary_contextual_turns,nautical_vessels v where inbox_id=$1 and v.name='Brisa'",
      [id],
    )
  ).rows[0].ok,
  true,
);
await launch();
await add("Coral");
assert.equal((await candidate()).rows.length, 0);
assert.match(await ask("1"), /cadastro mudou/);
for (const v of ["Duna", "Estrela", "Flor"]) await add(v);
assert.match(await launch(), /mais/);
assert.match(await ask("mais"), /6\. Flor/);
assert.match(await ask("6"), /Flor/);
await launch();
await db.exec("update mary_customer_links set state='revoked'");
assert.equal((await candidate()).rows.length, 0);
assert.doesNotMatch(await ask("1"), /Aurora|Brisa|Flor/);
await db.close();
console.log("Launch selection and outbound revalidation passed");
