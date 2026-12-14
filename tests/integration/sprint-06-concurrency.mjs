import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { withDatabase } from "./db-run.mjs";

await withDatabase(async ({ sql, sqlAsync }) => {
  const mgr = randomUUID();
  const observed = new Date(Date.now() - 20 * 60 * 1000).toISOString();
  const dept = sql("select id from public.departments where name='Marina'");
  sql(`insert into auth.users(id) values('${mgr}');
 insert into public.memberships(user_id,role,department_id) values('${mgr}','manager','${dept}');`);
  const claims = `set request.jwt.claims='{"sub":"${mgr}","role":"authenticated","aal":"aal2"}';`;
  const marine = await Promise.allSettled([randomUUID(), randomUUID()].map((key) => sqlAsync(`${claims}
 select public.mary_record_marine('${dept}','wind','fonte sintetica','${observed}',3,'Leitura concorrente',12,'${key}');`)));
  assert.equal(marine.filter((r) => r.status === "fulfilled").length, 1);
  assert.match(marine.find((r) => r.status === "rejected").reason.stderr, /duplicate key|unique/i);
  assert.equal(sql("select count(*) from proguard_private.mary_marine_readings"), "1");

  const week0 = sql(`select ((clock_timestamp() at time zone 'America/Fortaleza')::date
   - ((extract(dow from (clock_timestamp() at time zone 'America/Fortaleza')::date)::int + 6) % 7))::text`);
  for (const [offset, count] of [[28, 10], [21, 12], [14, 8], [7, 14]]) {
    sql(`${claims}
 select public.mary_record_demand('${dept}',('${week0}'::date - ${offset}),${count},'contagem sintetica','${randomUUID()}');`);
  }
  const builds = await Promise.allSettled([0, 1].map(() => sqlAsync(`${claims}
 select public.mary_build_forecast('${dept}');`)));
  for (const row of builds.filter((r) => r.status === "rejected")) {
    assert.match(row.reason.stderr, /duplicate key|unique/i);
  }
  assert.ok(builds.some((r) => r.status === "fulfilled"));
  assert.equal(sql("select count(*) from proguard_private.mary_forecast_snapshots"), "1");
  assert.equal(sql(`${claims} select public.mary_release_decision()->>'promotion'`), "false");
  console.log("Sprint 06 local concurrency passed · one marine row and one forecast snapshot");
});
