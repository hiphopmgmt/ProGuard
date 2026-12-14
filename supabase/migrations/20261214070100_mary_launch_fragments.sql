-- Maintain one short-lived staff suggestion. Never authorize a purchase or move a vessel.
begin;
create or replace function proguard_private.mary_operational_intent(p_text text) returns text language sql immutable set search_path='' as $$
select case
 when coalesce(p_text,'')~'\m(abastecer|abastecimento|abastecem|abastece|reabastecer|reabastecimento|posto de combustivel|posto nautico)\M' or coalesce(p_text,'')~'\m(gasolina|combustivel|diesel)\M' and coalesce(p_text,'')~'\m(minha|meu|nossa|nosso|vendem|venda|comprar|fornecem|colocar)\M' then 'fuel'
 when coalesce(p_text,'')~'\m(habilitacao|habilitar|carteira nautica|tirar arrais|tirar motonauta|curso de arrais|curso de motonauta)\M' and coalesce(p_text,'')!~'\m(precisa|preciso|exige|obrigatorio|necessario|sem)\M.{0,50}\m(habilitacao|carteira)\M' then 'licensing'
 when coalesce(p_text,'')~'\m(descer|desce|descida|colocar na agua|botar na agua|lancar na agua)\M' then 'launch'
 when coalesce(p_text,'')~'\m(subir|subida|retirar da agua|tirar da agua|recolher)\M' then 'ascent'
 when coalesce(p_text,'')~'\m(manutencao|revisao|consertar|reparo|lavagem|limpeza|giro motor|zeladoria|motor quebrou)\M' then 'maintenance'
 when coalesce(p_text,'')~'\m(minha lancha|meu barco|minha embarcacao|meu jetski|meu jet ski|minha moto aquatica|meu catamara)\M' and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar|garagem|guarderia|guardar)\M' then 'owner_support'
 else null end
$$;

create table proguard_private.mary_launch_notes (
 thread_id uuid primary key references proguard_private.mary_threads(id),
 link_id uuid not null references proguard_private.mary_customer_links(id),
 inbox_id uuid not null references proguard_private.channel_inbox(id),
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 fleet_hash text not null,
 service_date date, departure_time time, return_time time,
 fuel text check(fuel in ('ask','full','none')),
 revision int not null default 1,
 event_at timestamptz not null,
 expires_at timestamptz not null
);
alter table proguard_private.mary_launch_notes enable row level security;
revoke all on proguard_private.mary_launch_notes from public,anon,authenticated,service_role;
create index mary_launch_notes_expiry on proguard_private.mary_launch_notes(expires_at);

create function proguard_private.merge_mary_launch_notes() returns trigger
language plpgsql security invoker set search_path='' as $$
declare
 t proguard_private.mary_threads%rowtype;
 i proguard_private.channel_inbox%rowtype;
 n proguard_private.mary_launch_notes%rowtype;
 c proguard_private.mary_contextual_turns%rowtype;
 l uuid; q text; parts text[]; hh time; fresh boolean; base_day date;
begin
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||new.thread_id::text,0));
 if exists(select 1 from proguard_private.mary_inbound_drafts d where d.inbox_id=new.inbox_id) then
  return new;
 end if;
 select * into t from proguard_private.mary_threads where id=new.thread_id;
 select * into i from proguard_private.channel_inbox where id=new.inbox_id
  and (channel,provider_account_id,provider_recipient_id,sender_ref,department_id)=
      (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id);
 if not found or t.channel<>'whatsapp' or i.provider_event_at is null then return new; end if;
 select * into n from proguard_private.mary_launch_notes where thread_id=t.id for update;
 if n.event_at>i.provider_event_at then return new; end if;
 select * into c from proguard_private.mary_contextual_turns where thread_id=t.id and inbox_id=i.id and topic='launch';
 fresh:=c.launch_vessel is not null and (n.thread_id is null or c.launch_vessel<>n.vessel_id or n.expires_at<=i.provider_event_at or
   coalesce(proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(i.message_text))='launch',false));
 if n.thread_id is null and not fresh then return new; end if;
 select id into l from proguard_private.mary_customer_links where thread_id=t.id and state='verified'
 and customer_id=proguard_private.mary_verified_customer(t.id) and verified_at<=i.provider_event_at;
 if l is null or new.intent in ('restricted','human_handoff','human_owned') or
    i.provider_event_at not between now()-interval '10 minutes' and clock_timestamp()+interval '10 seconds'
    or (not fresh and (n.link_id<>l or n.expires_at<=clock_timestamp() or n.expires_at<=i.provider_event_at)) then
  delete from proguard_private.mary_launch_notes where thread_id=t.id;
  return new;
 end if;
 if fresh then
  n.thread_id:=t.id; n.inbox_id:=i.id; n.vessel_id:=c.launch_vessel; n.link_id:=l;
  n.fleet_hash:=c.launch_fingerprint; n.service_date:=c.service_date;
  n.departure_time:=null; n.return_time:=null; n.fuel:=null; n.revision:=0;
  if to_jsonb(c)?'launch_link_id' and ((to_jsonb(c)->>'launch_link_id')::uuid is distinct from l
   or coalesce((to_jsonb(c)->>'launch_expires_at')::timestamptz,'-infinity')<=clock_timestamp()) then
   delete from proguard_private.mary_launch_notes where thread_id=t.id;
   return new;
  end if;
  -- Before the operational launch migration this is only an intake note.
  n.expires_at:=coalesce((to_jsonb(c)->>'launch_expires_at')::timestamptz,i.provider_event_at+interval '15 minutes');
 end if;
 if n.fleet_hash is null or n.fleet_hash is distinct from md5(proguard_private.mary_owned_fleet(t.id)::text)
    or not proguard_private.mary_vessel_access(t.id,n.vessel_id,'launch') then
  delete from proguard_private.mary_launch_notes where thread_id=t.id;
  return new;
 end if;
 q:=proguard_private.mary_public_question_normalize(case i.message_kind when 'audio' then proguard_private.mary_audio_text(i.id) when 'text' then i.message_text end);
 base_day:=(i.provider_event_at at time zone 'America/Fortaleza')::date;
 parts:=regexp_match(q,'^(?:(volto|retorno|volta|saida|na verdade|corrigindo)[, ]+)?(?:(?:amanha|hoje) )?(?:as |umas |para as )?([0-9]{1,2})(?:h|:)?([0-9]{2})?$');
 if q in ('amanha','hoje','depois de amanha') then
  n.service_date:=base_day+case q when 'hoje' then 0 when 'amanha' then 1 else 2 end;
 elsif parts is not null and q!~'[0-9]{3}' and parts[2]::int<24 and coalesce(parts[3]::int,0)<60 and not fresh then
  hh:=make_time(parts[2]::int,coalesce(parts[3]::int,0),0);
  if q like '%amanha%' then n.service_date:=base_day+1; elsif q like '%hoje%' then n.service_date:=base_day; end if;
  if parts[1] in ('volto','retorno','volta') then n.return_time:=hh; else n.departure_time:=hh; end if;
 elsif q~'^(ah,? )?(coloca |coloque |quero )?(gasolina|combustivel|abastecimento)( tambem| tbm)?$' then n.fuel:='ask';
 elsif q in ('completar o tanque','tanque cheio','completa o tanque') then n.fuel:='full';
 elsif q in ('sem abastecimento','sem gasolina','nao abastecer') then n.fuel:='none';
 elsif not fresh then
  delete from proguard_private.mary_launch_notes where thread_id=t.id;
  return new;
 end if;
 n.event_at:=i.provider_event_at; n.revision:=n.revision+1;
 insert into proguard_private.mary_launch_notes select n.*
 on conflict(thread_id) do update set (inbox_id,vessel_id,link_id,fleet_hash,service_date,departure_time,return_time,fuel,revision,event_at,expires_at)=
 (excluded.inbox_id,excluded.vessel_id,excluded.link_id,excluded.fleet_hash,excluded.service_date,excluded.departure_time,excluded.return_time,excluded.fuel,excluded.revision,excluded.event_at,excluded.expires_at);
 if not fresh then
  -- Recognized fragments are part of this review, not an unknown request.
  -- The structured note stays visible to staff without an automatic reply.
  new.intent:='customer_support';
  new.reason:='launch_fragment_review';
  new.draft:=null;
 end if;
 return new;
end; $$;
revoke all on function proguard_private.merge_mary_launch_notes() from public,anon,authenticated,service_role;
create trigger mary_assemble_launch_notes before insert on proguard_private.mary_inbound_drafts
 for each row execute function proguard_private.merge_mary_launch_notes();

create function proguard_private.mary_launch_notes(p_thread uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare n proguard_private.mary_launch_notes%rowtype; question text;
begin
 if auth.uid() is null or not exists(select from proguard_private.mary_threads t where t.id=p_thread
    and public.can_access_crm(t.department_id) and t.state='review_only') then
  raise exception 'Access denied' using errcode='42501';
 end if;
 select d.* into n from proguard_private.mary_launch_notes d
 join proguard_private.mary_customer_links l on l.id=d.link_id and l.thread_id=d.thread_id and l.state='verified'
 and l.customer_id=proguard_private.mary_verified_customer(p_thread)
 where d.thread_id=p_thread and d.expires_at>clock_timestamp()
 and d.fleet_hash=md5(proguard_private.mary_owned_fleet(p_thread)::text)
 and proguard_private.mary_vessel_access(p_thread,d.vessel_id,'launch');
 if not found then return null; end if;
 question:=case when n.service_date is null then 'Para qual dia deseja a descida?'
 when n.departure_time is null or (n.service_date+n.departure_time) <= (now() at time zone 'America/Fortaleza') then 'Qual é a nova data e hora de saída?'
 when n.fuel='ask' then 'Quer completar o tanque ou prefere uma quantidade específica?'
 when n.return_time is null or n.return_time<=n.departure_time then 'Qual é a previsão de retorno?'
 else 'Posso encaminhar esses detalhes à equipe para revisão?' end;
 return jsonb_build_object('inbox_id',n.inbox_id,'vessel_id',n.vessel_id,'revision',n.revision,'service_date',n.service_date,
 'departure_time',n.departure_time,'return_time',n.return_time,'fuel',n.fuel,
 'reply',case proguard_private.mary_center_tone()
  when 'direct' then 'Mary · assistente virtual. Descida'
  when 'formal' then 'Sou a Mary, assistente virtual. Registrei os detalhes para análise da descida'
  else 'Sou a Mary, assistente virtual. Anotei a descida' end||coalesce(' para '||to_char(n.service_date,'DD/MM/YYYY'),'')||
 coalesce(' às '||to_char(n.departure_time,'HH24:MI'),'')||coalesce(', com retorno às '||to_char(n.return_time,'HH24:MI'),'')||
 '. '||question);
end; $$;
revoke all on function proguard_private.mary_launch_notes(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_launch_notes(uuid) to authenticated;
create function public.mary_launch_notes(p_thread uuid) returns jsonb language sql security invoker set search_path=''
 as $$select proguard_private.mary_launch_notes(p_thread)$$;
revoke all on function public.mary_launch_notes(uuid) from public,anon,authenticated,service_role;
grant execute on function public.mary_launch_notes(uuid) to authenticated;
commit;
