-- REVIEW ONLY: after the integrated context candidate, not an applied migration.
-- Bind the semantic plan to the precise public fact snapshot sent to the provider.
alter table proguard_private.mary_semantic_jobs add column claimed_fact_hashes jsonb check(claimed_fact_hashes is null or (jsonb_typeof(claimed_fact_hashes)='object' and octet_length(claimed_fact_hashes::text)<=10000));
CREATE OR REPLACE FUNCTION proguard_private.mary_semantic_allowed(p_inbox uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from proguard_private.channel_inbox i join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.department_id) and a.active and a.outbound_enabled
 cross join lateral proguard_private.mary_triage('text',case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end,'review_only') tr
 where i.id=p_inbox and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and i.message_kind in ('text','audio') and i.provider_event_at>now()-interval '10 minutes' and i.provider_event_at<=now()+interval '5 seconds'
 and tr.intent in ('unknown','customer_support','booking','greeting') and proguard_private.mary_semantic_safe_text(case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end)
 and exists(select 1 from proguard_private.mary_public_kb_control c where c.enabled and i.received_at>=c.enabled_at)
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref))
 and not exists(select 1 from proguard_private.mary_threads t where (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) and (t.state<>'review_only' or exists(select 1 from proguard_private.mary_proactive_contacts c where c.thread_id=t.id and c.active) or exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')))))
$function$;
CREATE OR REPLACE FUNCTION public.mary_semantic_claim(p_limit integer)
 RETURNS TABLE(inbox_id uuid, lease uuid, input jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record;k uuid;facts jsonb;history jsonb;available int; fact_hashes jsonb; reset_at timestamptz;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 3 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-semantic-claim',0));
 update proguard_private.mary_semantic_jobs j set state='failed',error_code='timeout',finished_at=clock_timestamp(),claimed_fact_hashes=null where j.state='leased' and j.started_at<now()-interval '25 seconds';
 select greatest(0,100-count(*)::int) into available from proguard_private.mary_semantic_jobs j where j.started_at>now()-interval '24 hours';
 select coalesce(jsonb_agg(jsonb_build_object('topic',x.topic,'answer',x.answer) order by x.topic),'[]'::jsonb) into facts from (select topic,answer from proguard_private.mary_public_kb where enabled order by priority desc limit 50)x;
 select coalesce(jsonb_object_agg(f->>'topic',encode(sha256(convert_to(f->>'answer','UTF8')),'hex')),'{}'::jsonb) into fact_hashes from jsonb_array_elements(facts) f;
 for r in select i.* from proguard_private.channel_inbox i where i.status='queued' and i.received_at>now()-interval '2 minutes' and proguard_private.mary_semantic_allowed(i.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id)
 and not exists(select 1 from proguard_private.channel_inbox n where n.status='queued' and (n.channel,n.provider_account_id,n.provider_recipient_id,n.sender_ref)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref) and (n.provider_event_at,n.received_at,n.id)>(i.provider_event_at,i.received_at,i.id))
 order by i.received_at,i.id limit least(p_limit,available) for update of i skip locked loop
  k:=gen_random_uuid();
  select max(h.provider_event_at) into reset_at from proguard_private.channel_inbox h where (h.channel,h.provider_account_id,h.provider_recipient_id,h.sender_ref,h.department_id)=(r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref,r.department_id) and (h.provider_event_at,h.received_at,h.id)<(r.provider_event_at,r.received_at,r.id) and proguard_private.mary_public_question_normalize(h.message_text)~'^(novo assunto|outro assunto|esquece|esqueca isso|deixa pra la|deixe para la|nao quero mais|vamos falar de outra coisa)$';
  select coalesce(jsonb_agg(jsonb_build_object('message',x.msg,'goal',x.goal,'question',x.question) order by x.event_at,x.received_at),'[]'::jsonb) into history from (
   select h.provider_event_at event_at,h.received_at,case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end msg,j.goal,j.question
   from proguard_private.channel_inbox h left join proguard_private.mary_semantic_jobs j on j.inbox_id=h.id and j.state='ready'
   where (h.channel,h.provider_account_id,h.provider_recipient_id,h.sender_ref,h.department_id)=(r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref,r.department_id) and (reset_at is null or h.provider_event_at>reset_at) and (h.provider_event_at,h.received_at,h.id)<(r.provider_event_at,r.received_at,r.id) and h.provider_event_at>r.provider_event_at-interval '24 hours'
   and proguard_private.mary_semantic_safe_text(case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end)
   order by h.provider_event_at desc,h.received_at desc limit 8)x;
  insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state,claimed_fact_hashes) values(r.id,k,'leased',fact_hashes);
  return query select r.id,k,jsonb_build_object('message',case when r.message_kind='audio' then proguard_private.mary_audio_text(r.id) else r.message_text end,'history',history,'facts',facts,'local_date',(r.provider_event_at at time zone 'America/Fortaleza')::date);
 end loop;
end;$function$;
CREATE OR REPLACE FUNCTION public.mary_semantic_finish(p_inbox uuid, p_lease uuid, p_plan jsonb, p_error text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_topic text;v_hash text;v_goal text;v_action text;v_question text; v_claim_hashes jsonb;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select j.claimed_fact_hashes into v_claim_hashes from proguard_private.mary_semantic_jobs j where j.inbox_id=p_inbox and j.lease=p_lease and j.state='leased' and j.started_at>now()-interval '25 seconds' for update;
 if not found then return false;end if;
 if not proguard_private.mary_semantic_allowed(p_inbox) then p_plan:=null;p_error:='blocked';end if;
 if p_plan is not null then
  if jsonb_typeof(p_plan)<>'object' or octet_length(p_plan::text)>1000 or (select count(*) from jsonb_object_keys(p_plan))<>4 or not p_plan ?& array['goal','action','fact','question'] or exists(select 1 from jsonb_each(p_plan) f where jsonb_typeof(f.value)<>'string') then raise exception 'Invalid plan' using errcode='22023';end if;
  v_goal:=p_plan->>'goal';v_action:=p_plan->>'action';v_topic:=nullif(p_plan->>'fact','none');v_question:=p_plan->>'question';
  if v_goal is null or v_action is null or v_question is null or v_goal not in ('information','booking','owner_service','fuel','maintenance','licensing','sales','other') or v_action not in ('answer','clarify','handoff') or v_question not in ('none','service','date','duration','party','vessel','details','time','dates_party') or (v_action='answer' and v_topic is null) or (v_action='clarify' and v_question='none') or (v_goal in ('booking','fuel','maintenance','owner_service','licensing') and v_action='answer') then raise exception 'Invalid plan' using errcode='22023';end if;
  if v_topic is not null then select encode(sha256(convert_to(k.answer,'UTF8')),'hex') into v_hash from proguard_private.mary_public_kb k where k.topic=v_topic and k.enabled;if not found or v_hash is distinct from (v_claim_hashes->>v_topic) then raise exception 'Fact unavailable or changed since claim' using errcode='22023';end if;end if;
  if v_goal in ('fuel','maintenance','owner_service','licensing') and v_topic is not null then raise exception 'Unverified owner service fact' using errcode='22023';end if;
 end if;
 update proguard_private.mary_semantic_jobs j set state=case when p_plan is not null then 'ready' else 'failed' end,goal=v_goal,action=v_action,fact_topic=v_topic,fact_hash=v_hash,question=v_question,error_code=case when p_plan is null then coalesce(p_error,'invalid') else null end,finished_at=clock_timestamp(),claimed_fact_hashes=null where j.inbox_id=p_inbox and j.lease=p_lease and j.state='leased' and j.started_at>now()-interval '25 seconds';return found;
end;$function$;