
do $test$
declare a uuid:=gen_random_uuid();b uuid:=gen_random_uuid();d uuid;other uuid;j uuid:=gen_random_uuid();fj uuid:=gen_random_uuid();t uuid:=gen_random_uuid();o uuid:=gen_random_uuid();o2 uuid:=gen_random_uuid();report jsonb; before_total bigint;acct text;rec text;sender text;
begin
 select department_id,provider_account_id,provider_recipient_id into d,acct,rec from proguard_private.meta_channel_accounts where channel='whatsapp' and active and outbound_enabled limit 1;
 select id into other from public.departments where id<>d order by id limit 1;
 if d is null or other is null then raise exception 'Fixture needs departments and channel';end if;
 sender:='fixture-'||t::text;
 insert into auth.users(id,email) values(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
 insert into public.memberships(user_id,role,department_id) values(a,'operator',d),(b,'operator',other);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 before_total:=(public.mary_notification_reliability(7)->'totals'->>'total')::bigint;
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(t,d,'whatsapp',acct,rec,sender);
 insert into proguard_private.mary_proactive_jobs(id,department_id,kind,source_revision,state,created_at,resolved_at) values(j,d,'maintenance_overdue',987654321,'resolved',now()-interval '1 hour',now()-interval '1 minute'),(fj,d,'finance_overdue',987654322,'resolved',now()-interval '1 hour',now()-interval '1 minute');
 insert into proguard_private.meta_outbound(id,thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,auto_proactive_id,created_at,expires_at,provider_id,provider_status) values(o,t,d,'whatsapp',acct,rec,sender,'text','synthetic','accepted',gen_random_uuid(),j,now()-interval '30 minutes',now()-interval '25 minutes','test-'||o::text,'delivered'),(o2,t,d,'whatsapp',acct,rec,sender,'text','synthetic','accepted',gen_random_uuid(),fj,now()-interval '30 minutes',now()-interval '25 minutes','test-'||o2::text,'delivered');
 report:=public.mary_notification_reliability(7);
 if (report->'totals'->>'total')::bigint<>before_total+1 or not exists(select 1 from jsonb_array_elements(report->'review') x where x->>'id'=o::text and x->>'outcome'='receipt_missing') then raise exception 'Missing receipt or finance scope misclassified';end if;
 insert into proguard_private.meta_delivery_events(channel,account_ref,recipient_ref,provider_id,sender_ref,status,provider_at) values('whatsapp',acct,rec,'test-'||o::text,sender,'delivered',now()-interval '29 minutes');
 report:=public.mary_notification_reliability(7);
 if exists(select 1 from jsonb_array_elements(report->'review') x where x->>'id'=o::text) then raise exception 'Exact receipt not reconciled';end if;
 update proguard_private.meta_outbound set status='uncertain',provider_status=null where id=o;
 if not exists(select 1 from jsonb_array_elements(public.mary_notification_reliability(7)->'review') x where x->>'id'=o::text and x->>'outcome'='uncertain') then raise exception 'Uncertain send not flagged';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated','aal','aal1')::text,true);
 if exists(select 1 from jsonb_array_elements(public.mary_notification_reliability(7)->'review') x where x->>'id'=o::text) then raise exception 'Cross-department data exposed';end if;
 begin perform public.mary_notification_reliability(31);raise exception 'Invalid period accepted';exception when invalid_parameter_value then null;end;
 if has_function_privilege('anon','public.mary_notification_reliability(integer)','EXECUTE') then raise exception 'Anonymous RPC exposed';end if;
end;$test$;
