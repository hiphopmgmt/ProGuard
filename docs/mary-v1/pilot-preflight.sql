-- Read-only PG17 comparison against the pre-Sprint pilot. Fingerprints flag drift only.
-- Run before upgrading. Never mark migrations applied solely from this result.
with expected(object,digest) as (values
 ('meta_outbound_check','c745d0e36fd029e3310a19f3b0560637'),
 ('meta_outbound_check1','9d8b2c8ec2508d3176ce540cf62b6f40'),
 ('meta_outbound_interactive_buttons','67ec5030767b83f36db3496092b7c8ee'),
 ('meta_outbound_kind_check','9ee94a26dd364757a5c74be564b1cdea'),
 ('proguard_private.claim_meta_outbound(text,text,text)','a4941ccf755da38cc9f058523f037781'),
 ('proguard_private.mary_admin_descent_action(uuid,uuid)','2f2e5c163c6eddd3242fbacff68698b2'),
 ('proguard_private.mary_admin_descent_text(uuid)','8d2ea3e15a1c8c28a382fb78c55378e2'),
 ('proguard_private.mary_contextual_turn(uuid,uuid)','2cc68202bc4f7335e0601dbb1f14038e'),
 ('proguard_private.mary_customer_open_care(uuid,text,text,text)','f2a4f8e3099cf4a0aa3b99ce7a3d4b52'),
 ('proguard_private.mary_customer_request_launch(uuid,uuid,timestamp with time zone)','c3e1bf329c95217d0250fce6a7cac773'),
 ('proguard_private.mary_hours_followup(text)','5d7eac0e2c5913ce5071bac2db27a5eb'),
 ('proguard_private.mary_hours_followup_day(text,date)','17eb022d3f6b976e395128701bc69c72'),
 ('proguard_private.mary_launch_minutes(text,boolean)','ec0d1c0a0c26da7719efe5c0cfcbbd64'),
 ('proguard_private.mary_notify_admin_descent(uuid)','f46b43bbb980c1e4c2b5c882d8a1eb94'),
 ('proguard_private.mary_open_day_question(text)','88420df9b94a6e4a934e7f02326b9630'),
 ('proguard_private.mary_open_day_reply(timestamp without time zone,date)','24fa07e35cf2895d1b6d794bdda622c5'),
 ('proguard_private.mary_open_today_question(text)','463fd070195857772cc1dfe2e8741b36'),
 ('proguard_private.mary_open_today_reply(timestamp without time zone)','6eb98793dfd9cb3f16c5fbb4f5bb6569'),
 ('proguard_private.mary_public_candidate(uuid)','1b95f693e08568a7e8e1773f0ea73a53'),
 ('proguard_private.mary_queue_admin_whatsapp(uuid,uuid,text,text,jsonb,uuid)','f09f62fa1b0a15c4bbac5b409fb62487'),
 ('proguard_private.meta_allowed(uuid,text,uuid)','421b066cb3886ec3965114bb508f32ce'),
 ('proguard_private.nautical_action(text,jsonb,uuid,text)','656b2b5dbc9b7364c24ecb40261729c7'),
 ('proguard_private.nautical_notify_descent(uuid,uuid,uuid,uuid,text)','5998a58ef1e304a0cf508144d8811aed'),
 ('proguard_private.process_mary_inbound(integer)','2a70b86241cda7717314e4b2dc8e9187')
), actual as (
 select p.oid::regprocedure::text as object,md5(pg_get_functiondef(p.oid)) as digest from pg_proc p where p.pronamespace='proguard_private'::regnamespace and p.proname in ('nautical_action','mary_customer_open_care','claim_meta_outbound','mary_admin_descent_action','mary_admin_descent_text','mary_contextual_turn','mary_customer_request_launch','mary_hours_followup','mary_hours_followup_day','mary_launch_minutes','mary_notify_admin_descent','mary_open_day_question','mary_open_day_reply','mary_open_today_question','mary_open_today_reply','mary_public_candidate','mary_queue_admin_whatsapp','meta_allowed','nautical_notify_descent','process_mary_inbound') union all select conname,md5(pg_get_constraintdef(oid)) from pg_constraint where conrelid='proguard_private.meta_outbound'::regclass and conname in ('meta_outbound_kind_check','meta_outbound_check','meta_outbound_interactive_buttons','meta_outbound_check1') order by 1
)
select count(*) as objects_checked, count(*) filter(where a.digest=e.digest) as matched,
 coalesce(jsonb_agg(coalesce(e.object,a.object)) filter(where a.digest is distinct from e.digest),'[]'::jsonb) as differences
from expected e full join actual a using(object);
