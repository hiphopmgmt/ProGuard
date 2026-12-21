-- After a customer requests a descent, notify the admin on WhatsApp with the vessel details
-- and two buttons: Preparação Iniciada and Descida Concluída.

alter table proguard_private.meta_outbound add column if not exists interactive_buttons jsonb;
alter table proguard_private.meta_outbound drop constraint if exists meta_outbound_kind_check;
alter table proguard_private.meta_outbound add constraint meta_outbound_kind_check check (kind in ('text','template','image','audio','document','video','interactive'));
alter table proguard_private.meta_outbound drop constraint if exists meta_outbound_check;
alter table proguard_private.meta_outbound add constraint meta_outbound_check check ((kind in ('text','interactive')) = (body is not null));
alter table proguard_private.meta_outbound drop constraint if exists meta_outbound_check1;
alter table proguard_private.meta_outbound add constraint meta_outbound_check1 check ((kind not in ('text','interactive')) = (asset_id is not null and asset_snapshot is not null));
alter table proguard_private.meta_outbound drop constraint if exists meta_outbound_interactive_buttons;
alter table proguard_private.meta_outbound add constraint meta_outbound_interactive_buttons check (
 (kind='interactive' and jsonb_typeof(interactive_buttons)='array' and jsonb_array_length(interactive_buttons) between 1 and 3)
 or (kind<>'interactive' and interactive_buttons is null)
);


create or replace function proguard_private.mary_admin_descent_text(p_cycle uuid) returns text
language plpgsql stable security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; owner text; pending bigint; slot text; kind text;
begin
 select * into c from proguard_private.nautical_cycles where id=p_cycle;
 if not found then return null; end if;
 select * into v from proguard_private.nautical_vessels where id=c.vessel_id;
 select name into owner from public.customers where id=v.owner_id;
 pending:=proguard_private.nautical_open_balance(v.id);
 slot:=nullif(trim(concat_ws(' ', v.technical_profile->>'berth_block', v.technical_profile->>'storage_slot')), '');
 kind:=nullif(trim(concat_ws(' ', v.technical_profile->>'vessel_type', v.technical_profile->>'manufacturer', v.technical_profile->>'model')), '');
 return left(
  (case when pending>0 then '🟡' else '🟢' end)||' *DESCIDA SOLICITADA*'||E'\n\n'||
  '🚤 *Embarcação:* '||proguard_private.nautical_descent_clean(v.name,'Embarcação')||E'\n'||
  '🔖 *Inscrição:* '||proguard_private.nautical_descent_clean(v.registration,'não informada')||E'\n'||
  case when kind is not null then '🛥️ *Tipo:* '||proguard_private.nautical_descent_clean(kind,'não informado')||E'\n' else '' end||
  '👤 *Solicitante:* '||proguard_private.nautical_descent_clean(owner,'Cliente')||E'\n'||
  case when slot is not null then '🅿️ *Vaga:* '||proguard_private.nautical_descent_clean(slot,'não informada')||E'\n' else '' end||
  E'\n📅 *Data:* '||to_char(coalesce(c.planned_departure,c.requested_at) at time zone 'America/Fortaleza','DD/MM')||E'\n'||
  '🕒 *Pedido às:* '||to_char(c.requested_at at time zone 'America/Fortaleza','HH24:MI')||E'\n'||
  '🌊 *Na água às:* '||case when c.planned_departure is null then 'a confirmar' else to_char(c.planned_departure at time zone 'America/Fortaleza','HH24:MI') end||E'\n'||
  '⛽ *Gasolina:* '||proguard_private.nautical_descent_fuel(v.fuel_percent)||
  case when v.fuel_liters is not null then ' · '||trim(to_char(v.fuel_liters,'FM999990.00'))||' L' else '' end||E'\n'||
  '👥 *Capacidade:* '||coalesce(v.capacity::text,'não informada')||E'\n'||
  case when pending>0 then E'\n💳 *Pendência:* '||proguard_private.nautical_descent_money(pending)||E'\n' else '' end||
  E'\nToque em um botão para atualizar a descida.',
  1000);
end;
$$;
revoke all on function proguard_private.mary_admin_descent_text(uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_queue_admin_whatsapp(p_thread uuid, p_admin uuid, p_kind text, p_body text, p_buttons jsonb, p_key uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype; o uuid;
begin
 if p_admin is null or p_key is null or p_kind not in ('text','interactive') or char_length(trim(coalesce(p_body,''))) not between 1 and 1000 then return null; end if;
 if p_kind='interactive' and (jsonb_typeof(p_buttons) is distinct from 'array' or jsonb_array_length(p_buttons) not between 1 and 3) then return null; end if;
 select * into t from proguard_private.mary_threads where id=p_thread and channel='whatsapp';
 if not found or not proguard_private.meta_allowed(t.id,p_kind,null) then return null; end if;
 select id into o from proguard_private.meta_outbound where created_by=p_admin and request_key=p_key;
 if found then return o; end if;
 insert into proguard_private.meta_outbound(thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,interactive_buttons,status,request_key,created_by,approved_by,approved_at,expires_at,next_at)
 values(t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,p_kind,trim(p_body),case when p_kind='interactive' then p_buttons end,'queued',p_key,p_admin,p_admin,clock_timestamp(),clock_timestamp()+interval '30 minutes',clock_timestamp())
 returning id into o;
 insert into proguard_private.meta_send_audit(outbound_id,operation,actor_id) values(o,'admin_descent_queued',p_admin);
 return o;
end;
$$;
revoke all on function proguard_private.mary_queue_admin_whatsapp(uuid,uuid,text,text,jsonb,uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_notify_admin_descent(p_cycle uuid) returns integer
language plpgsql security definer set search_path='' as $$
declare body text; admin record; queued integer:=0; buttons jsonb;
begin
 body:=proguard_private.mary_admin_descent_text(p_cycle);
 if body is null then return 0; end if;
 buttons:=jsonb_build_array(
  jsonb_build_object('id','descent:prepare:'||p_cycle::text,'title','Preparação Iniciada'),
  jsonb_build_object('id','descent:done:'||p_cycle::text,'title','Descida Concluída')
 );
 for admin in
  select w.user_id, th.id as thread_id
  from proguard_private.mary_admin_whatsapp w
  join public.memberships m on m.user_id=w.user_id and m.active and m.role='admin'
  join proguard_private.mary_threads th on th.channel='whatsapp' and th.account_ref='1172289471849809' and th.recipient_ref='1418409091364984'
   and proguard_private.mary_phone_key(th.sender_ref)=proguard_private.mary_phone_key(w.phone_digits)
  where w.active
 loop
  if proguard_private.mary_queue_admin_whatsapp(admin.thread_id, admin.user_id, 'interactive', body, buttons, md5(p_cycle::text||':'||admin.user_id::text||':admin-descent')::uuid) is not null then
   queued:=queued+1;
  end if;
 end loop;
 return queued;
end;
$$;
revoke all on function proguard_private.mary_notify_admin_descent(uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_admin_descent_action(p_inbox uuid, p_thread uuid) returns text
language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; admin uuid; action text; cycle_id uuid; c proguard_private.nautical_cycles%rowtype; v proguard_private.nautical_vessels%rowtype; pending bigint;
begin
 select * into i from proguard_private.channel_inbox where id=p_inbox;
 select * into t from proguard_private.mary_threads where id=p_thread;
 if i.id is null or t.id is null or i.message_kind is distinct from 'interactive' then return 'Não consegui ler esse botão.'; end if;
 select w.user_id into admin
 from proguard_private.mary_admin_whatsapp w
 join public.memberships m on m.user_id=w.user_id and m.active and m.role='admin'
 where w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(t.sender_ref)
 limit 1;
 if admin is null then return 'Só um administrador cadastrado pode atualizar a descida por aqui.'; end if;
 if coalesce(i.message_text,'') !~ '^descent:(prepare|done):[0-9a-f-]{36}$' then return 'Não reconheci esse botão.'; end if;
 action:=split_part(i.message_text,':',2);
 cycle_id:=split_part(i.message_text,':',3)::uuid;
 select * into c from proguard_private.nautical_cycles where id=cycle_id for update;
 if not found then return 'Não encontrei essa descida.'; end if;
 select * into v from proguard_private.nautical_vessels where id=c.vessel_id for update;
 if action='prepare' then
  if c.stage<>'requested' then return 'A preparação de '||v.name||' já tinha começado.'; end if;
  update proguard_private.nautical_cycles set stage='preparing', version=version+1 where id=c.id;
  update proguard_private.nautical_vessels set version=version+1, updated_at=clock_timestamp() where id=v.id;
  insert into proguard_private.nautical_events(vessel_id,cycle_id,actor_id,source,operation,prior_stage,next_stage,evidence)
  values(v.id,c.id,admin,'whatsapp','advance','requested','preparing','Preparação iniciada pelo administrador no WhatsApp.');
  return 'Preparação iniciada para '||v.name||'.';
 end if;
 if c.stage in ('ready','navigating','ascent') then return 'A descida de '||v.name||' já estava concluída.'; end if;
 if c.stage not in ('requested','preparing') then return 'Essa descida não pode ser concluída agora.'; end if;
 pending:=proguard_private.nautical_open_balance(v.id);
 if pending>0 then return 'A descida de '||v.name||' continua aguardando o pagamento de '||proguard_private.nautical_descent_money(pending)||'.'; end if;
 if c.stage='requested' then
  update proguard_private.nautical_cycles set stage='preparing', version=version+1 where id=c.id returning * into c;
  insert into proguard_private.nautical_events(vessel_id,cycle_id,actor_id,source,operation,prior_stage,next_stage,evidence)
  values(v.id,c.id,admin,'whatsapp','advance','requested','preparing','Preparação iniciada pelo administrador no WhatsApp.');
 end if;
 update proguard_private.nautical_cycles set stage='ready', version=version+1 where id=c.id;
 update proguard_private.nautical_vessels set last_launch=clock_timestamp(), version=version+1, updated_at=clock_timestamp() where id=v.id;
 insert into proguard_private.nautical_events(vessel_id,cycle_id,actor_id,source,operation,prior_stage,next_stage,evidence)
 values(v.id,c.id,admin,'whatsapp','advance','preparing','ready','Descida concluída pelo administrador no WhatsApp.');
 perform proguard_private.nautical_notify_descent(v.id, c.id, admin, md5(c.id::text||':admin-descent-done')::uuid, 'completed');
 return 'Descida concluída para '||v.name||'.';
end;
$$;
revoke all on function proguard_private.mary_admin_descent_action(uuid,uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION proguard_private.meta_allowed(p_thread uuid, p_kind text, p_asset uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from proguard_private.mary_threads t join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active
 where t.id=p_thread and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 and (p_kind in ('text','interactive') or exists(select 1 from proguard_private.meta_send_assets s where s.id=p_asset and s.channel=t.channel and s.account_ref=t.account_ref and s.recipient_ref=t.recipient_ref and s.kind=p_kind and s.active and s.expires_at>now()))
 and ((p_kind<>'template' and proguard_private.meta_session(t.id)>now()+interval '60 seconds') or
 (p_kind='template' and t.channel='whatsapp' and exists(select 1 from proguard_private.mary_customer_links l join public.customers c on c.id=l.customer_id and c.archived_at is null and c.department_id=t.department_id join proguard_private.mary_customer_consents k on k.customer_id=c.id and k.channel=t.channel and k.purpose='service_updates' and k.status='granted' and k.expires_at>now() where l.thread_id=t.id and l.state='verified' and l.expires_at>now() and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=c.id and r.kind in ('deletion','anonymization','restriction')))))
 );
$function$;

CREATE OR REPLACE FUNCTION proguard_private.claim_meta_outbound(p_channel text, p_account text, p_recipient text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid; inbound text;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or (o.auto_proactive_id is not null and not proguard_private.mary_proactive_eligible(o.id)) or (o.auto_proactive_id is null and not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id)) or (o.auto_public_topic is not null and not proguard_private.mary_public_outbound_eligible(o.id)) or (o.nautical_direct_vessel_id is not null and not proguard_private.nautical_direct_eligible(o.id)) or (o.nautical_direct_vessel_id is null and o.auto_proactive_id is null and o.auto_public_topic is null and (not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (o.auto_knowledge_id is not null and not proguard_private.mary_auto_eligible(o.id)))) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 select i.provider_event_id into inbound from proguard_private.channel_inbox i where i.id=o.inbox_id;
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'audience',o.recipient_kind,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1,'inbound_message_id',inbound,'buttons',o.interactive_buttons);
 end loop;return null;
end; $function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='admin_descent' then 'admin_descent' when d.reason='admin_mode' then 'admin_mode' when d.reason='group_notice' then 'group_notice' when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,
 case when d.reason='admin_descent' then d.draft when d.reason='admin_mode' then note.reply when d.reason='group_notice' then d.draft when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then ct.reply when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_contextual_turns ct on ct.inbox_id=i.id and ct.thread_id=t.id and d.reason='contextual_turn'
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join proguard_private.mary_admin_notices note on note.inbox_id=i.id and d.reason='admin_mode'
 left join lateral (select proguard_private.mary_audio_text(i.id) transcript where i.message_kind='audio') au on true
 left join lateral proguard_private.mary_public_match(coalesce(au.transcript,i.message_text)) m on (i.message_kind='text' or au.transcript is not null) and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and d.reason is distinct from 'group_silent'
 and (i.group_ref is null or d.reason in ('group_notice','admin_mode') or (d.reason='verified_staff_command' and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations')) or exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers'))
 and (d.reason is distinct from 'semantic_turn' or (d.draft=proguard_private.mary_semantic_render(i.id,t.id) and (not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') or exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned')))))
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and (d.reason is distinct from 'group_notice' or d.draft is not null)
 and (d.reason is distinct from 'admin_mode' or (note.reply=d.draft and proguard_private.mary_admin_reply_allowed(note.reply)))
 and (d.reason is distinct from 'admin_descent' or d.draft is not null)
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;

CREATE OR REPLACE FUNCTION proguard_private.nautical_notify_descent(p_vessel uuid, p_cycle uuid, p_actor uuid, p_key uuid, p_kind text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; owner text; pending bigint; pix text; body text; first uuid; second uuid; stamp timestamptz;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 select * into c from proguard_private.nautical_cycles where id=p_cycle;
 if v.id is null or c.id is null then return jsonb_build_object('queued',false); end if;
 select name into owner from public.customers where id=v.owner_id;
 pending:=proguard_private.nautical_open_balance(v.id);
 select nullif(trim(copy_paste),'') into pix from proguard_private.nautical_pix_charge where singleton;
 if p_kind='completed' then
  stamp:=coalesce(v.last_launch, clock_timestamp());
  body:=proguard_private.nautical_descent_completed_text(v.name, owner, to_char(stamp at time zone 'America/Fortaleza','DD/MM'), to_char(stamp at time zone 'America/Fortaleza','HH24:MI'), v.fuel_percent);
  first:=proguard_private.nautical_queue_owner_text(v.id, p_actor, body, md5(p_key::text||':descent-done')::uuid, interval '0');
  return jsonb_build_object('queued', first is not null, 'pix', false);
 end if;
 stamp:=coalesce(c.requested_at, clock_timestamp());
 body:=proguard_private.nautical_descent_request_text(
  v.name, owner,
  to_char(coalesce(c.planned_departure, stamp) at time zone 'America/Fortaleza','DD/MM'),
  to_char(stamp at time zone 'America/Fortaleza','HH24:MI'),
  case when c.planned_departure is null then 'a confirmar' else to_char(c.planned_departure at time zone 'America/Fortaleza','HH24:MI') end,
  v.fuel_percent, pending, pix is not null
 );
 first:=proguard_private.nautical_queue_owner_text(v.id, p_actor, body, md5(p_key::text||':descent-request')::uuid, interval '0');
 if pending>0 and pix is not null and first is not null then
  second:=proguard_private.nautical_queue_owner_text(v.id, p_actor, pix, md5(p_key::text||':descent-pix')::uuid, interval '2 seconds');
 end if;
 if p_kind='request' then perform proguard_private.mary_notify_admin_descent(c.id); end if;
 return jsonb_build_object('queued', first is not null, 'pix', second is not null, 'pending', pending>0);
end;
$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_customer_request_launch(p_thread uuid, p_vessel uuid, p_when timestamp with time zone)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t proguard_private.mary_threads%rowtype; v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; owner text; pending bigint; pix text; actor uuid; body text;
begin
 select * into t from proguard_private.mary_threads where id=p_thread and channel='whatsapp' and state='review_only';
 if not found then return 'Não consegui registrar a descida. Envie “Solicitar descida” de novo.'; end if;
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if not found or not exists (
  select 1 from proguard_private.mary_customer_links l
  join public.customers cu on cu.id=l.customer_id and cu.department_id=t.department_id and cu.archived_at is null
  where l.thread_id=t.id and l.state='verified' and l.expires_at>now() and l.closed_at is null and v.owner_id=cu.id and v.department_id=t.department_id
 ) then
  return 'Não consegui confirmar essa embarcação no seu cadastro. Envie “Solicitar descida” de novo.';
 end if;
 if exists(select 1 from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned') then
  return 'Já existe uma descida aberta para '||v.name||'. A equipe segue com essa solicitação.';
 end if;
 insert into proguard_private.nautical_cycles(vessel_id, planned_departure) values(v.id, p_when) returning * into c;
 update proguard_private.nautical_vessels set version=version+1, updated_at=clock_timestamp() where id=v.id returning * into v;
 insert into proguard_private.nautical_events(vessel_id, cycle_id, actor_id, source, operation, next_stage, evidence, detail)
 values(v.id, c.id, null, 'whatsapp', 'request', 'requested', 'Descida solicitada pelo proprietário no WhatsApp.', jsonb_build_object('planned_departure', p_when));
 select name into owner from public.customers where id=v.owner_id;
 pending:=proguard_private.nautical_open_balance(v.id);
 select nullif(trim(copy_paste),'') into pix from proguard_private.nautical_pix_charge where singleton;
 body:=proguard_private.nautical_descent_request_text(
  v.name, owner,
  to_char(p_when at time zone 'America/Fortaleza','DD/MM'),
  to_char(clock_timestamp() at time zone 'America/Fortaleza','HH24:MI'),
  to_char(p_when at time zone 'America/Fortaleza','HH24:MI'),
  v.fuel_percent, pending, pix is not null
 );
 if pending>0 and pix is not null then
  select m.user_id into actor from public.memberships m where m.active and m.role='admin' order by m.user_id limit 1;
  if actor is not null then
   perform proguard_private.nautical_queue_owner_text(v.id, actor, pix, md5(p_thread::text||':'||c.id::text||':pix')::uuid, interval '2 seconds');
  end if;
 end if;
 perform proguard_private.mary_notify_admin_descent(c.id);
 return body;
end;
$function$;

CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; conversation_reply text; effective_kind text; effective_text text; semantic_reply text; n integer:=0; mentioned boolean; skip_rest boolean; button_reply text;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 and not proguard_private.mary_audio_waiting(q.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=q.id and j.state='leased' and j.started_at>now()-interval '25 seconds')
 and not exists(select 1 from proguard_private.channel_inbox older where (older.channel,older.provider_account_id,older.provider_recipient_id,older.sender_ref)=(q.channel,q.provider_account_id,q.provider_recipient_id,q.sender_ref) and older.status='queued' and (older.received_at,older.id)<(q.received_at,q.id) and proguard_private.mary_audio_waiting(older.id))
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
 begin
  skip_rest:=false;
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  if i.message_kind='interactive' and coalesce(i.message_text,'') ~ '^descent:(prepare|done):[0-9a-f-]{36}$' then
   button_reply:=proguard_private.mary_admin_descent_action(i.id,t.id);
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','admin_descent',button_reply,null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  effective_text:=case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end;
  effective_kind:=case when i.message_kind='audio' and effective_text is not null then 'text' else i.message_kind end;
  mentioned:=proguard_private.mary_public_question_normalize(effective_text) ~ '(^|[^a-z0-9])mary([^a-z0-9]|$)';
  if i.group_ref is not null and trim(coalesce(effective_text,'')) ~ '^/(adm|sair)[[:space:]]*$' then
   perform proguard_private.mary_admin_notice(i.id,'O modo admin só abre numa conversa particular.');
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','admin_mode','O modo admin só abre numa conversa particular.',null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  if not skip_rest and i.group_ref is not null and not exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active) then
   if mentioned then
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','group_notice','Nesse grupo eu ainda não estou autorizada. Peça para a gestão registrar o grupo no ERP, ou fale comigo no particular.',null) on conflict(inbox_id) do nothing;
   else
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   end if;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  if not skip_rest and i.group_ref is not null and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers') and not mentioned and not exists(select 1 from proguard_private.mary_contextual_turns ct join proguard_private.channel_inbox src on src.id=ct.inbox_id where ct.thread_id=t.id and src.group_ref=i.group_ref and ct.event_at>i.provider_event_at-interval '2 hours' and ct.event_at<=i.provider_event_at) then
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  if not skip_rest then
  select * into p from proguard_private.mary_triage(effective_kind,effective_text,t.state);
  k:=null;
  staff_reply:=proguard_private.mary_staff_whatsapp_action(i.id,t.id);
  if staff_reply is not null and exists(select 1 from proguard_private.mary_admin_notices note where note.inbox_id=i.id and note.reply=staff_reply) then p.intent:='customer_support';p.reason:='admin_mode';p.draft:=staff_reply;
  elsif staff_reply is not null then p.intent:='customer_support';p.reason:='verified_staff_command';p.draft:=staff_reply;end if;
  if staff_reply is null and i.group_ref is not null and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations') then
   if mentioned then
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','group_notice','Por aqui eu só executo tarefa do ERP quando o número é de alguém da equipe já verificado.',null) on conflict(inbox_id) do nothing;
   else
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   end if;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  end if;
  if not skip_rest then
  conversation_reply:=null; semantic_reply:=null;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and (p.intent in ('unknown','customer_support','booking','greeting') or (p.intent='restricted' and proguard_private.mary_money_question(proguard_private.mary_public_question_normalize(effective_text)) and proguard_private.mary_owned_fleet(t.id) is not null)) then
   conversation_reply:=proguard_private.mary_contextual_turn(i.id,t.id);
   if conversation_reply is null or not exists(select 1 from proguard_private.mary_contextual_turns c where c.inbox_id=i.id and c.topic in ('hours','greeting','jetski','fuel','maintenance','launch','ascent','licensing','owner_support')) then
    semantic_reply:=proguard_private.mary_semantic_render(i.id,t.id);
   end if;
   if semantic_reply is not null then p.intent:='customer_support';p.reason:='semantic_turn';p.draft:=semantic_reply;
   elsif conversation_reply is not null then p.intent:='customer_support';p.reason:='contextual_turn';p.draft:=conversation_reply;end if;
  end if;
  if semantic_reply is null and conversation_reply is null and staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(effective_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn','admin_mode') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and effective_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,effective_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn','admin_mode') and p.intent in ('unknown','customer_support') and effective_kind='text' and t.state='review_only'
    and lower(coalesce(effective_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,effective_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  if p.reason='contextual_turn' and exists(select 1 from proguard_private.mary_contextual_turns where inbox_id=i.id and needs_review) then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority) select i.id,t.id,t.department_id,case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end,'attention' from proguard_private.mary_contextual_turns ct where ct.inbox_id=i.id and not exists(select 1 from proguard_private.mary_handoff_cases h left join proguard_private.mary_contextual_turns prior on prior.inbox_id=h.inbox_id where h.thread_id=t.id and h.state in ('pending','owned') and h.intent=case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end and (prior.topic=ct.topic or (prior.topic is null and h.intent='booking'))) on conflict(inbox_id) do nothing;
  end if;
  if p.reason='semantic_turn' and exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
   select i.id,t.id,t.department_id,'customer_support','attention' where not exists(select 1 from proguard_private.mary_handoff_cases h join proguard_private.mary_semantic_jobs j on j.inbox_id=h.inbox_id join proguard_private.mary_semantic_jobs curr on curr.inbox_id=i.id where h.thread_id=t.id and h.state in ('pending','owned') and j.goal=curr.goal) on conflict(inbox_id) do nothing;
  end if;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
  end if;
 exception when others then
  if t.id is not null then
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
   values(i.id,t.id,'customer_support','processing_error',null,null) on conflict(inbox_id) do nothing;
  end if;
  update proguard_private.channel_inbox set status='review_required' where id=i.id and status='queued';
  n:=n+1;
 end;
 end loop;
 return n;
end;
$function$;

