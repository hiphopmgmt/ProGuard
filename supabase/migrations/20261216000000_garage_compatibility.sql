-- Garage placement. Legacy occupants stay where they are; nothing here moves them.
-- Class (proguard_private.garage_class), after folding case and accents:
--   jet        the whole folded label is exactly jet ski, jetski, moto aquatica, motoaquatica, pwc,
--              personal watercraft or personal water craft. "Sem jet ski" is unknown.
--              A measurement may use a dot or a single comma as the decimal separator.
--   catamaran  catamara / catamaran
--   boat       lancha, barco, bote, iate, yacht, escuna, veleiro, sailboat, speedboat, boat
--   other      caiaque, kayak, canoe, canoa, pedalinho, banana (banana boat is boat)
--   null       blank, "jet" alone, brand, NORMAM, or any other unrecognized text
-- null is unknown. It is not other, not boat, and not a jet. Blocks A and B require class jet.
-- A configured limit denies a missing, zero, negative or non-numeric measurement.
-- covered is stored for the map and does not reject a vessel. trailer any (or omitted)
-- allows unknown; required accepts only own/proguard; forbidden accepts only none.

create function proguard_private.garage_fold(p_text text) returns text
language sql immutable set search_path='' as $$
 select btrim(regexp_replace(translate(lower(coalesce(p_text,'')),
  'áàâãäåéèêëíìîïóòôõöúùûüýÿçñ','aaaaaaeeeeiiiiooooouuuuyycn'),'[^a-z0-9]+',' ','g'))
$$;

create function proguard_private.garage_class(p_type text) returns text
language sql immutable set search_path='' as $$
 select case
  when s='' then null
  when s in ('jet ski','jetski','moto aquatica','motoaquatica','pwc','personal watercraft','personal water craft') then 'jet'
  when s ~ '(^| )(catamara|catamaran)( |$)' then 'catamaran'
  when s ~ '(^| )(lancha|barco|bote|iate|yacht|escuna|veleiro|sailboat|speedboat|boat)( |$)' then 'boat'
  when s ~ '(^| )(caiaque|kayak|canoe|canoa|pedalinho|banana)( |$)' then 'other'
  else null end
 from (select proguard_private.garage_fold(p_type) as s) folded
$$;

create function proguard_private.garage_measure(p_profile jsonb, p_key text) returns numeric
language plpgsql immutable set search_path='' as $$
declare raw text; n numeric;
begin
 if p_profile is null or jsonb_typeof(p_profile)<>'object' or not (p_profile ? p_key) then return null; end if;
 if jsonb_typeof(p_profile->p_key)='number' then n:=(p_profile->>p_key)::numeric;
 elsif jsonb_typeof(p_profile->p_key)='string' then
  raw:=replace(btrim(p_profile->>p_key),',','.');
  if raw ~ '^[0-9]+(\.[0-9]+)?$' then n:=raw::numeric; else return null; end if;
 else return null; end if;
 if n is null or n<=0 or n>=100000000 then return null; end if;
 return n;
end $$;

create function proguard_private.garage_rules_canon(p_rules jsonb) returns jsonb
language plpgsql immutable set search_path='' as $$
declare k text; item jsonb; n numeric; seen text[]:=array[]::text[]; kinds jsonb:='[]'::jsonb; canon jsonb:='{}'::jsonb;
begin
 if p_rules is null or jsonb_typeof(p_rules)<>'object' then raise exception 'Invalid rules' using errcode='22023'; end if;
 for k in select jsonb_object_keys(p_rules) loop
  if k not in ('types','length_m','beam_m','height_m','displacement_kg','covered','trailer') then raise exception 'Invalid rules' using errcode='22023'; end if;
 end loop;
 if p_rules ? 'types' then
  if jsonb_typeof(p_rules->'types')<>'array' then raise exception 'Invalid rules' using errcode='22023'; end if;
  for item in select value from jsonb_array_elements(p_rules->'types') loop
   if jsonb_typeof(item)<>'string' or (item#>>'{}') not in ('jet','boat','catamaran','other') then raise exception 'Invalid rules' using errcode='22023'; end if;
   if not ((item#>>'{}')=any(seen)) then seen:=seen||(item#>>'{}'); end if;
  end loop;
  select coalesce(jsonb_agg(to_jsonb(x) order by x),'[]'::jsonb) into kinds from unnest(seen) as x;
  canon:=canon||jsonb_build_object('types', kinds);
 end if;
 foreach k in array array['length_m','beam_m','height_m','displacement_kg'] loop
  if p_rules ? k then
   if jsonb_typeof(p_rules->k)<>'number' then raise exception 'Invalid rules' using errcode='22023'; end if;
   n:=(p_rules->>k)::numeric;
   if n<=0 or n>=100000000 then raise exception 'Invalid rules' using errcode='22023'; end if;
   canon:=canon||jsonb_build_object(k, to_jsonb(n));
  end if;
 end loop;
 if p_rules ? 'covered' then
  if jsonb_typeof(p_rules->'covered')<>'boolean' then raise exception 'Invalid rules' using errcode='22023'; end if;
  canon:=canon||jsonb_build_object('covered', p_rules->'covered');
 end if;
 if p_rules ? 'trailer' then
  if jsonb_typeof(p_rules->'trailer')<>'string' or (p_rules->>'trailer') not in ('any','required','forbidden') then raise exception 'Invalid rules' using errcode='22023'; end if;
  canon:=canon||jsonb_build_object('trailer', p_rules->>'trailer');
 end if;
 return canon;
end $$;

create function proguard_private.garage_rules_valid(p_rules jsonb) returns boolean
language plpgsql immutable set search_path='' as $$
begin
 perform proguard_private.garage_rules_canon(p_rules);
 return true;
exception when others then return false;
end $$;

create function proguard_private.garage_conflict(p_type text, p_profile jsonb, p_trailer text, p_block text, p_rules jsonb) returns text
language plpgsql immutable set search_path='' as $$
declare rules jsonb:=coalesce(p_rules,'{}'::jsonb); class text:=proguard_private.garage_class(p_type); kinds jsonb; key text; cap numeric; actual numeric; trailer_rule text;
begin
 if p_block in ('A','B') and class is distinct from 'jet' then
  return 'Incompatible berth: blocks A and B accept only a positively identified jet ski';
 end if;
 kinds:=rules->'types';
 if jsonb_typeof(kinds)='array' and jsonb_array_length(kinds)>0 then
  if class is null then return 'Incompatible berth: vessel type is unknown'; end if;
  if not (kinds ? class) then return 'Incompatible berth: vessel type is not allowed'; end if;
 end if;
 foreach key in array array['length_m','beam_m','height_m','displacement_kg'] loop
  if rules ? key then
   cap:=(rules->>key)::numeric;
   actual:=proguard_private.garage_measure(coalesce(p_profile,'{}'::jsonb), key);
   if actual is null then return 'Incompatible berth: '||key||' missing'; end if;
   if actual>cap then return 'Incompatible berth: '||key||' exceeds limit'; end if;
  end if;
 end loop;
 trailer_rule:=coalesce(rules->>'trailer','any');
 if trailer_rule='required' then
  if coalesce(p_trailer,'unknown')='unknown' then return 'Incompatible berth: trailer unknown'; end if;
  if p_trailer not in ('own','proguard') then return 'Incompatible berth: trailer required'; end if;
 elsif trailer_rule='forbidden' then
  if coalesce(p_trailer,'unknown')='unknown' then return 'Incompatible berth: trailer unknown'; end if;
  if p_trailer<>'none' then return 'Incompatible berth: trailer forbidden'; end if;
 end if;
 return null;
end $$;

alter table proguard_private.nautical_slips
 add column rules jsonb not null default '{}'::jsonb;
alter table proguard_private.nautical_slips
 add constraint nautical_slips_rules_check check (proguard_private.garage_rules_valid(rules));

insert into proguard_private.nautical_technical_fields(field_key,kind,options)
values ('height_m','decimal','[]'::jsonb)
on conflict (field_key) do nothing;

create table proguard_private.garage_receipts(
 actor_id uuid not null,
 request_key uuid not null,
 fingerprint text not null,
 created_at timestamptz not null default clock_timestamp(),
 primary key(actor_id, request_key)
);
alter table proguard_private.garage_receipts enable row level security;
revoke all on proguard_private.garage_receipts from public, anon, authenticated;

create function proguard_private.garage_can_configure() returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
  select 1 from public.memberships m
  where m.user_id=auth.uid() and m.active and auth.jwt()->>'aal'='aal2'
   and (m.role='admin' or (m.role='manager' and proguard_private.nautical_access(m.department_id)))
 )
$$;

-- Places or clears one vessel. Does not create a slip and does not take another vessel's slip.
-- p_bump increments version only when the slip or stored code/block actually changes.
create function proguard_private.garage_place(p_vessel uuid, p_code text, p_block text, p_bump boolean) returns boolean
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; dest proguard_private.nautical_slips%rowtype; v_code text:=upper(btrim(coalesce(p_code,''))); block text:=nullif(upper(btrim(coalesce(p_block,''))),''); reason text; changed boolean:=false; slot text; hold text;
begin
 perform pg_advisory_xact_lock(hashtextextended('garage-vessel:'||p_vessel::text, 0));
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if not found then raise exception 'Vessel unavailable' using errcode='42501'; end if;
 for slot in
  select distinct item from (
   select nullif(v_code,'') as item
   union select s.code from proguard_private.nautical_slips s where s.vessel_id=p_vessel
  ) codes where item is not null order by item
 loop
  perform pg_advisory_xact_lock(hashtextextended('garage-slip:'||slot, 0));
 end loop;
 perform 1 from proguard_private.nautical_slips s
  where s.vessel_id=p_vessel or (v_code<>'' and s.code=v_code)
  order by s.code for update;
 if v_code='' then
  update proguard_private.nautical_slips set vessel_id=null where vessel_id=p_vessel and vessel_id is not null;
  changed:=found;
  if v.technical_profile ? 'storage_slot' or v.technical_profile ? 'berth_block' or (p_bump and changed) then
   update proguard_private.nautical_vessels set
    technical_profile=technical_profile-'storage_slot'-'berth_block',
    version=version+case when p_bump then 1 else 0 end,
    updated_at=case when changed or technical_profile ? 'storage_slot' or technical_profile ? 'berth_block' then clock_timestamp() else updated_at end
    where id=p_vessel;
   changed:=changed or v.technical_profile ? 'storage_slot' or v.technical_profile ? 'berth_block';
  end if;
  if changed then
   insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_vessel,'nautical_vessel','garage_unassign');
   insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,evidence,detail) values(p_vessel,auth.uid(),'erp','garage_unassign','unassigned','{}'::jsonb);
  end if;
  return changed;
 end if;
 select * into dest from proguard_private.nautical_slips where nautical_slips.code=v_code for update;
 if not found then raise exception 'Unknown berth' using errcode='02000'; end if;
 if block is not null and block<>dest.block_code then raise exception 'Berth block mismatch' using errcode='22023'; end if;
 if dest.vessel_id is not null and dest.vessel_id<>p_vessel then raise exception 'Occupied berth' using errcode='23505'; end if;
 reason:=proguard_private.garage_conflict(v.technical_profile->>'vessel_type', v.technical_profile, v.trailer, dest.block_code, dest.rules);
 if reason is not null then raise exception '%', reason using errcode='22023'; end if;
 select s.code into hold from proguard_private.nautical_slips s where s.vessel_id=p_vessel and s.code<>v_code;
 update proguard_private.nautical_slips set vessel_id=null where vessel_id=p_vessel and nautical_slips.code<>v_code;
 update proguard_private.nautical_slips set vessel_id=p_vessel where nautical_slips.code=v_code and vessel_id is distinct from p_vessel;
 changed:=hold is not null or dest.vessel_id is distinct from p_vessel;
 if (v.technical_profile->>'storage_slot') is distinct from v_code
  or (v.technical_profile->>'berth_block') is distinct from dest.block_code
  or (p_bump and changed) then
  update proguard_private.nautical_vessels set
   technical_profile=(technical_profile-'storage_slot'-'berth_block')||jsonb_build_object('storage_slot', v_code, 'berth_block', dest.block_code),
   version=version+case when p_bump and (changed or (technical_profile->>'storage_slot') is distinct from v_code or (technical_profile->>'berth_block') is distinct from dest.block_code) then 1 else 0 end,
   updated_at=clock_timestamp()
   where id=p_vessel;
  changed:=true;
 end if;
 if hold is not null or dest.vessel_id is distinct from p_vessel then
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_vessel,'nautical_vessel','garage_move');
  insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,evidence,detail)
  values(p_vessel,auth.uid(),'erp','garage_move',v_code,jsonb_build_object('code',v_code,'block',dest.block_code));
 end if;
 return changed;
end $$;

create function proguard_private.garage_vessel_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare cur proguard_private.nautical_slips%rowtype; old_profile jsonb; old_trailer text; new_slot text; new_block text; old_slot text; old_block text; reason text; slot_changed boolean; attrs_changed boolean;
begin
 if pg_trigger_depth()>1 then return null; end if;
 old_profile:=case when tg_op='INSERT' then '{}'::jsonb else coalesce(old.technical_profile,'{}'::jsonb) end;
 old_trailer:=case when tg_op='INSERT' then coalesce(new.trailer,'unknown') else coalesce(old.trailer,'unknown') end;
 new_slot:=nullif(upper(btrim(coalesce(new.technical_profile->>'storage_slot',''))),'');
 new_block:=nullif(upper(btrim(coalesce(new.technical_profile->>'berth_block',''))),'');
 old_slot:=nullif(upper(btrim(coalesce(old_profile->>'storage_slot',''))),'');
 old_block:=nullif(upper(btrim(coalesce(old_profile->>'berth_block',''))),'');
 select * into cur from proguard_private.nautical_slips where vessel_id=new.id;
 slot_changed:=new_slot is distinct from old_slot or new_block is distinct from old_block;
 attrs_changed:=proguard_private.garage_class(old_profile->>'vessel_type') is distinct from proguard_private.garage_class(new.technical_profile->>'vessel_type')
  or (old_profile->>'vessel_type') is distinct from (new.technical_profile->>'vessel_type')
  or proguard_private.garage_measure(old_profile,'length_m') is distinct from proguard_private.garage_measure(new.technical_profile,'length_m')
  or proguard_private.garage_measure(old_profile,'beam_m') is distinct from proguard_private.garage_measure(new.technical_profile,'beam_m')
  or proguard_private.garage_measure(old_profile,'height_m') is distinct from proguard_private.garage_measure(new.technical_profile,'height_m')
  or proguard_private.garage_measure(old_profile,'displacement_kg') is distinct from proguard_private.garage_measure(new.technical_profile,'displacement_kg')
  or old_trailer is distinct from new.trailer;
 if not slot_changed and not attrs_changed then return null; end if;
 -- A stored code that was cleared is an explicit unassign. An empty code that was already
 -- empty leaves a legacy slip occupant in place. Profile is written after insert, so this
 -- runs again for that second update. Nested writes from garage_place stay at depth > 1.
 if new_slot is null and old_slot is not null then
  perform proguard_private.garage_place(new.id, '', null, false);
  return null;
 end if;
 if new_slot is not null and (slot_changed or cur.code is distinct from new_slot) then
  -- Preserve the registration form's ability to create a space. Do this in
  -- the same transaction so failed registrations never leave orphan spaces.
  if new_block is not null and not exists (
   select 1 from proguard_private.nautical_slips where code=new_slot
  ) then
   perform pg_advisory_xact_lock(hashtextextended('garage-slip:'||new_slot, 0));
   if not exists (select 1 from proguard_private.nautical_slips where code=new_slot) then
    perform proguard_private.nautical_slip_add(new_block,new_slot);
   end if;
  end if;
  perform proguard_private.garage_place(new.id, new_slot, new_block, false);
  return null;
 end if;
 if cur.code is not null and attrs_changed then
  reason:=proguard_private.garage_conflict(new.technical_profile->>'vessel_type', new.technical_profile, new.trailer, cur.block_code, cur.rules);
  if reason is not null then raise exception '%', reason using errcode='22023'; end if;
 end if;
 return null;
end $$;

create trigger nautical_vessel_garage_guard
after insert or update of technical_profile, trailer on proguard_private.nautical_vessels
for each row execute function proguard_private.garage_vessel_guard();

create or replace function proguard_private.nautical_slip_assign(p_vessel uuid, p_block text, p_code text) returns boolean
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; block text:=upper(btrim(coalesce(p_block,''))); code text:=upper(btrim(coalesce(p_code,'')));
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 if not found or not proguard_private.nautical_can_vessel(v.department_id, v.department_ids) then raise exception 'Access denied' using errcode='42501'; end if;
 if block='' and code='' then
  perform proguard_private.garage_place(p_vessel, '', null, true);
  return true;
 end if;
 if block ~ '^[A-Z]$' then
  if code !~ ('^'||block||'[0-9]{1,3}$') then raise exception 'Invalid berth' using errcode='22023'; end if;
 elsif block !~ '^[A-Z][A-Z0-9-]{0,24}$' or code !~ '^[A-Z0-9][A-Z0-9-]{0,16}$' then
  raise exception 'Invalid berth' using errcode='22023';
 end if;
 perform proguard_private.garage_place(p_vessel, code, block, true);
 return true;
end $$;

create function proguard_private.garage_configure(p_code text, p_rules jsonb, p_key uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); v_code text:=upper(btrim(coalesce(p_code,''))); canon jsonb; slip proguard_private.nautical_slips%rowtype; prior proguard_private.garage_receipts%rowtype; fingerprint text;
begin
 if not proguard_private.garage_can_configure() then raise exception 'Access denied' using errcode='42501'; end if;
 if p_key is null or v_code='' then raise exception 'Invalid request' using errcode='22023'; end if;
 canon:=proguard_private.garage_rules_canon(p_rules);
 fingerprint:=encode(sha256(convert_to(jsonb_build_array('garage_configure', v_code, canon)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('garage:'||actor::text||':'||p_key::text, 0));
 select * into prior from proguard_private.garage_receipts where actor_id=actor and request_key=p_key;
 if found then
  if prior.fingerprint<>fingerprint then raise exception 'Reference conflict' using errcode='23505'; end if;
  return true;
 end if;
 perform pg_advisory_xact_lock(hashtextextended('garage-slip:'||v_code, 0));
 select * into slip from proguard_private.nautical_slips where nautical_slips.code=v_code for update;
 if not found then raise exception 'Unknown berth' using errcode='02000'; end if;
 if slip.rules is distinct from canon then
  update proguard_private.nautical_slips set rules=canon where nautical_slips.code=v_code;
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
  values(actor, md5('nautical-slip:'||v_code)::uuid, 'nautical_slip', 'garage_configure');
 end if;
 insert into proguard_private.garage_receipts(actor_id, request_key, fingerprint) values(actor, p_key, fingerprint);
 return true;
end $$;

create function proguard_private.garage_move(p_vessel uuid, p_code text, p_version bigint, p_key uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); v proguard_private.nautical_vessels%rowtype; code text:=upper(btrim(coalesce(p_code,''))); prior proguard_private.garage_receipts%rowtype; fingerprint text;
begin
 if actor is null or p_key is null or p_vessel is null then raise exception 'Invalid request' using errcode='22023'; end if;
 if p_version is null or p_version<1 then raise exception 'Invalid version' using errcode='22023'; end if;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array('garage_move', p_vessel, code, p_version)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('garage:'||actor::text||':'||p_key::text, 0));
 select * into prior from proguard_private.garage_receipts where actor_id=actor and request_key=p_key;
 if found then
  if prior.fingerprint<>fingerprint then raise exception 'Reference conflict' using errcode='23505'; end if;
  return true;
 end if;
 perform pg_advisory_xact_lock(hashtextextended('garage-vessel:'||p_vessel::text, 0));
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if not found or not proguard_private.nautical_can_vessel(v.department_id, v.department_ids) then raise exception 'Access denied' using errcode='42501'; end if;
 if v.version is distinct from p_version then raise exception 'Version conflict' using errcode='23514'; end if;
 perform proguard_private.garage_place(p_vessel, code, null, true);
 insert into proguard_private.garage_receipts(actor_id, request_key, fingerprint) values(actor, p_key, fingerprint);
 return true;
end $$;

create function public.garage_configure(p_code text, p_rules jsonb, p_key uuid) returns boolean
language sql security invoker set search_path='' as $$ select proguard_private.garage_configure(p_code, p_rules, p_key) $$;
create function public.garage_move(p_vessel uuid, p_code text, p_version bigint, p_key uuid) returns boolean
language sql security invoker set search_path='' as $$ select proguard_private.garage_move(p_vessel, p_code, p_version, p_key) $$;

revoke all on function
 proguard_private.garage_fold(text), proguard_private.garage_class(text), proguard_private.garage_measure(jsonb,text),
 proguard_private.garage_rules_canon(jsonb), proguard_private.garage_rules_valid(jsonb), proguard_private.garage_conflict(text,jsonb,text,text,jsonb),
 proguard_private.garage_can_configure(), proguard_private.garage_place(uuid,text,text,boolean), proguard_private.garage_vessel_guard(),
 proguard_private.garage_configure(text,jsonb,uuid), proguard_private.garage_move(uuid,text,bigint,uuid),
 public.garage_configure(text,jsonb,uuid), public.garage_move(uuid,text,bigint,uuid)
from public, anon, authenticated;
grant execute on function
 proguard_private.garage_configure(text,jsonb,uuid), proguard_private.garage_move(uuid,text,bigint,uuid),
 public.garage_configure(text,jsonb,uuid), public.garage_move(uuid,text,bigint,uuid)
to authenticated;
