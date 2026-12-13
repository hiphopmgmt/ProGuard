import { PGlite } from "@electric-sql/pglite";
import fs from "node:fs";
import assert from "node:assert/strict";
const db = new PGlite();
const read = (f) =>
  fs.readFileSync("supabase/migrations/" + f + ".sql", "utf8");
const original = read(
  "20261208150627_mary_intelligence_core_context_budget_knowledge",
);
const section = (from, to) =>
  original.slice(
    original.indexOf(from),
    original.indexOf(to, original.indexOf(from)),
  );
const a = "00000000-0000-4000-8000-000000000001",
  b = a.replace(/1$/, "2");
await db.exec(
  `create schema auth;create schema proguard_private;create table auth.users(id uuid primary key);insert into auth.users values ('${a}'),('${b}');
create function auth.uid() returns uuid language sql as $$select current_setting('test.actor')::uuid$$;
create function proguard_private.mary_core_role() returns text language sql as $$select 'operator'::text$$;
set test.actor='${a}';
` +
    section(
      "create table proguard_private.mary_core_context",
      "revoke all on proguard_private.mary_core_context",
    ) +
    section(
      "create function proguard_private.mary_core_intent_allowed",
      "revoke all on function proguard_private.mary_core_intent_allowed",
    ) +
    section(
      "create function proguard_private.remember_mary_context",
      "revoke all on function proguard_private.remember_mary_context",
    ) +
    section(
      "create function proguard_private.read_mary_context",
      "revoke all on function proguard_private.read_mary_context",
    ),
);
const save = (id, intent) =>
  db.query(`select proguard_private.remember_mary_context($1,$2,'today')`, [
    id,
    intent,
  ]);
const load = async (id) =>
  (await db.query("select proguard_private.read_mary_context($1) as ctx", [id]))
    .rows[0].ctx?.intent;
await save(a, "tasks");
await db.exec(read("20261213000100_mary_chat_scope"));
await save(b, "bookings");
assert.equal(await load(a), "tasks");
assert.equal(await load(b), "bookings");
await assert.rejects(save(b, "verified_cash"));
await db.exec(`set test.actor='${b}'`);
assert.equal(await load(a), undefined);
await save(a, "bookings");
await db.exec(`set test.actor='${a}'`);
assert.equal(await load(a), "tasks");
await save(a, "none");
assert.equal(await load(a), undefined);
assert.equal(await load(b), "bookings");
await db.exec(
  "update proguard_private.mary_core_context set updated_at=now()-interval '31 minutes'",
);
assert.equal(await load(b), undefined);
// Isolate the three migrations from external services. Stub only dependency contracts.
await db.exec(`create role anon;create role authenticated;create role service_role;
create table proguard_private.bookings(id uuid primary key,department_id uuid,version bigint,status text,service_start timestamptz,hold_expires_at timestamptz);
insert into proguard_private.bookings values('${a}','${a}',2,'CONFIRMED',now()+interval '2 days',null);
create function public.can_access_crm(uuid) returns boolean language sql as $$select $1=auth.uid()$$;
create function proguard_private.create_mary_staff_task(uuid,text,text,timestamptz,uuid) returns uuid language sql as $$select $5$$;
create table proguard_private.channel_inbox(id uuid,channel text,provider_account_id text,provider_recipient_id text,department_id uuid,message_kind text,media_ref text);
insert into proguard_private.channel_inbox values('${a}','whatsapp','1','2','${a}','video','3');
create table proguard_private.meta_channel_accounts(channel text,provider_account_id text,provider_recipient_id text,department_id uuid,active boolean);
insert into proguard_private.meta_channel_accounts values('whatsapp','1','2','${a}',true);
create table proguard_private.audit_events(actor_id uuid,entity_id uuid,entity_type text,operation text);
create table proguard_private.mary_media_jobs(id uuid default gen_random_uuid(),actor_id uuid,inbox_id uuid,operation text,digest text,byte_count integer);
create function proguard_private.consume_mary_request() returns boolean language sql as $$select true$$;
create function proguard_private.reserve_mary_model_call(integer) returns boolean language sql as $$select true$$;`);
await db.exec(read("20261213000200_mary_video_review"));
await db.exec(read("20261213000300_mary_reschedule_review"));
const review = (version) =>
  db.query(
    "select public.mary_reschedule_review($1,$2,now()+interval '3 days',$3) as id",
    [a, version, b],
  );
assert.equal((await review(2)).rows[0].id, b);
await assert.rejects(review(1));
const download = () =>
  db.query("select proguard_private.authorize_wa_media($1) as ref", [a]);
assert.equal((await download()).rows[0].ref.kind, "video");
const job = (op) =>
  db.query("select proguard_private.begin_mary_media($1,$2,$3,123,2)", [
    op,
    a,
    "a".repeat(64),
  ]);
await job("vision");
await assert.rejects(job("transcription"));
await db.exec(`set test.actor='${b}'`);
await assert.rejects(review(2));
await assert.rejects(download());
await assert.rejects(job("vision"));
await db.exec(`create table public.memberships(user_id uuid,role text,department_id uuid,active boolean);
insert into public.memberships values ('${a}','operator','${a}',true),('${b}','operator','${b}',true);
set test.actor='${a}';`);
await db.exec(read("20261213000400_mary_durable_chats"));
async function history(
  action,
  id = null,
  question = null,
  answer = null,
  before = null,
) {
  return (
    await db.query("select public.mary_history($1,$2,$3,$4,$5) as data", [
      action,
      id,
      question,
      answer,
      before,
    ])
  ).rows[0].data;
}
await save(a, "tasks");
await history("append", a, "Tarefas de hoje", "Resumo");
assert.equal(
  await history("append", a, "Lembre que prefiro manhã", "Salvo"),
  true,
);
await history("append", b, "Outro tópico", "Resposta");
await db.exec("delete from proguard_private.mary_core_context");
assert.deepEqual(await history("context", a), {
  intent: "tasks",
  period: "today",
});
assert.deepEqual(await history("notes", a), ["prefiro manhã"]);
assert.deepEqual(await history("notes", b), []);
assert.deepEqual(await history("notes", a, "MANHÃ"), ["prefiro manhã"]);
assert.deepEqual(await history("notes", a, "outro"), []);
assert.equal((await history("list")).length, 2);
for (let i = 0; i < 31; i++)
  await history("append", b, "Pergunta " + i, "Resposta");
const page = await history("read", b);
assert.equal(page.length, 30);
assert.equal(page[29].question, "Pergunta 30");
assert.equal((await history("read", b, null, null, page[0].seq)).length, 2);
await db.exec(`set test.actor='${b}'`);
assert.deepEqual(await history("list"), []);
await assert.rejects(history("read", a));
await assert.rejects(history("delete", a));
await history("append", a, "Outro usuário", "Privado");
await db.exec(
  `set test.actor='${a}';update public.memberships set department_id='${b}' where user_id='${a}'`,
);
await assert.rejects(history("read", a));
await db.exec(
  `update public.memberships set department_id='${a}' where user_id='${a}'`,
);
await history("delete", a);
assert.equal(await history("context", a), null);
await assert.rejects(history("append", a, "Resposta atrasada", "Teste"));
assert.equal((await history("list")).length, 1);
await db.exec(`set test.actor='${b}'`);
assert.equal((await history("read", a))[0].answer, "Privado");
await db.exec("update public.memberships set active=false");
await assert.rejects(history("list"));
await db.close();
console.log("Local migration contracts passed");
