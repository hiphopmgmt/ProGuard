do $$
declare r record;
begin
 for r in
  select con.conname, rel.relname
  from pg_constraint con
  join pg_class rel on rel.oid=con.conrelid
  join pg_namespace nsp on nsp.oid=rel.relnamespace
  where nsp.nspname='proguard_private' and rel.relname in ('nautical_berth_blocks','nautical_slips') and con.contype='c'
 loop
  execute format('alter table proguard_private.%I drop constraint %I', r.relname, r.conname);
 end loop;
end $$;

alter table proguard_private.nautical_berth_blocks
 add column if not exists label text,
 add column if not exists sort_order smallint not null default 100;
alter table proguard_private.nautical_berth_blocks
 add constraint nautical_berth_blocks_code_check check (code ~ '^[A-Z][A-Z0-9-]{0,24}$'),
 add constraint nautical_berth_blocks_label_check check (label is null or char_length(btrim(label)) between 2 and 40);
alter table proguard_private.nautical_slips
 add constraint nautical_slips_code_check check (code ~ '^[A-Z0-9][A-Z0-9-]{0,16}$'),
 add constraint nautical_slips_block_check check (
  (block_code ~ '^[A-Z]$' and code ~ ('^'||block_code||'[0-9]{1,3}$'))
  or block_code !~ '^[A-Z]$'
 );

insert into proguard_private.nautical_berth_blocks(code,label,sort_order) values
('MPB','MPB',1),
('A','Bloco A',2),
('B','Bloco B',3),
('C','Bloco C',4),
('D','Bloco D',5),
('E','Bloco E',6),
('F','Bloco F',7),
('LANCHA-ESTACAO','Lancha Estação',8),
('LANCHAS-MPB','Lanchas MPB',9),
('RESERVA-BONFIM','Reserva Bonfim',10),
('JET-FORA','Jet Fica Fora',11),
('BOX','Box Armazenamento',12)
on conflict (code) do update set label=excluded.label, sort_order=excluded.sort_order;

create or replace function proguard_private.nautical_berth_add_block(p_code text) returns text
language plpgsql security definer set search_path='' as $$
declare raw text:=btrim(coalesce(p_code,'')); folded text; code text; label text;
begin
 if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501';end if;
 folded:=translate(upper(raw),'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ','AAAAAEEEEIIIIOOOOOUUUUCN');
 code:=btrim(regexp_replace(folded,'[^A-Z0-9]+','-','g'),'-');
 if code is null or code !~ '^[A-Z][A-Z0-9-]{0,24}$' then raise exception 'Invalid block' using errcode='22023';end if;
 label:=case when code ~ '^[A-Z]$' then 'Bloco '||code else left(raw,40) end;
 if char_length(label)<2 then raise exception 'Invalid block' using errcode='22023';end if;
 insert into proguard_private.nautical_berth_blocks(code,label,sort_order) values(code,label,100)
 on conflict (code) do update set label=excluded.label;
 return code;
end $$;

create or replace function proguard_private.nautical_slip_assign(p_vessel uuid,p_block text,p_code text) returns boolean
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; block text:=upper(btrim(coalesce(p_block,''))); code text:=upper(btrim(coalesce(p_code,'')));
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 if not found or not proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then raise exception 'Access denied' using errcode='42501';end if;
 if block='' and code='' then
  update proguard_private.nautical_slips set vessel_id=null where vessel_id=p_vessel;
  return true;
 end if;
 if block ~ '^[A-Z]$' then
  if code !~ ('^'||block||'[0-9]{1,3}$') then raise exception 'Invalid berth' using errcode='22023';end if;
 elsif block !~ '^[A-Z][A-Z0-9-]{0,24}$' or code !~ '^[A-Z0-9][A-Z0-9-]{0,16}$' then
  raise exception 'Invalid berth' using errcode='22023';
 end if;
 if not exists(select 1 from proguard_private.nautical_berth_blocks where nautical_berth_blocks.code=block) then raise exception 'Unknown block' using errcode='22023';end if;
 if exists(select 1 from proguard_private.nautical_slips where nautical_slips.code=code and vessel_id is not null and vessel_id<>p_vessel) then raise exception 'Occupied berth' using errcode='23505';end if;
 update proguard_private.nautical_slips set vessel_id=null where vessel_id=p_vessel and nautical_slips.code<>code;
 insert into proguard_private.nautical_slips(code,block_code,vessel_id) values(code,block,p_vessel)
 on conflict (code) do update set block_code=excluded.block_code,vessel_id=excluded.vessel_id;
 return true;
end $$;

create function proguard_private.nautical_slip_add(p_block text,p_code text) returns text
language plpgsql security definer set search_path='' as $$
declare block text:=upper(btrim(coalesce(p_block,''))); code text:=upper(btrim(coalesce(p_code,'')));
begin
 if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501';end if;
 if block ~ '^[A-Z]$' then
  if code !~ ('^'||block||'[0-9]{1,3}$') then raise exception 'Invalid berth' using errcode='22023';end if;
 elsif block !~ '^[A-Z][A-Z0-9-]{0,24}$' or code !~ '^[A-Z0-9][A-Z0-9-]{0,16}$' then
  raise exception 'Invalid berth' using errcode='22023';
 end if;
 if not exists(select 1 from proguard_private.nautical_berth_blocks where nautical_berth_blocks.code=block) then raise exception 'Unknown block' using errcode='22023';end if;
 insert into proguard_private.nautical_slips(code,block_code) values(code,block);
 return code;
end $$;
revoke execute on function proguard_private.nautical_slip_add(text,text) from public,anon,authenticated;

create or replace function proguard_private.nautical_garage_read() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object(
  'blocks',(select coalesce(jsonb_agg(jsonb_build_object('code',b.code,'label',coalesce(b.label,b.code)) order by b.sort_order,b.label),'[]'::jsonb) from proguard_private.nautical_berth_blocks b),
  'slips',(select coalesce(jsonb_agg(jsonb_build_object(
    'code',s.code,'block',s.block_code,'occupied',s.vessel_id is not null,
    'vessel_id',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.id end,
    'name',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.name end,
    'registration',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.registration end,
    'owner_name',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then o.name end,
    'vessel_type',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then nullif(v.technical_profile->>'vessel_type','') end,
    'stage',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then c.stage end,
    'fuel_percent',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.fuel_percent end,
    'last_engine_turn',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.last_engine_turn end,
    'last_use',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then coalesce(v.last_launch,v.last_ascent,(select max(c2.completed_at) from proguard_private.nautical_cycles c2 where c2.vessel_id=v.id)) end,
    'finance_pending',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then (select count(*)::int from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) else 0 end,
    'engine_due',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then (v.engine_interval_days is not null and (v.last_engine_turn is null or v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())) else false end,
    'expired',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then (select count(*)::int from jsonb_each_text(coalesce(v.technical_profile,'{}'::jsonb)) kv where kv.key in ('title_expiry','csn_expiry','crew_certificate_expiry','radio_expiry','insurance_expiry','dpem_expiry','extinguishers_expiry','signals_expiry','next_survey','lifejackets_expiry') and kv.value ~ '^\d{4}-\d{2}-\d{2}$' and kv.value::date < (now() at time zone 'America/Fortaleza')::date) else 0 end,
    'fuel_alert',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then ((v.fuel_warning_percent is not null and v.fuel_percent is not null and v.fuel_percent<=v.fuel_warning_percent) or v.technical_profile->>'fuel_request'='Solicitado') else false end,
    'trips',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then coalesce((select count(*)::int from proguard_private.nautical_cycles cy where cy.vessel_id=v.id and (cy.actual_departure is not null or cy.stage in ('navigating','ascent','returned'))),0) else 0 end,
    'has_photo',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) else false end,
    'version',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.version end
   ) order by s.code),'[]'::jsonb)
   from proguard_private.nautical_slips s
   left join proguard_private.nautical_vessels v on v.id=s.vessel_id
   left join public.customers o on o.id=v.owner_id
   left join lateral (select stage from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1) c on true)
 );
end $$;

create function public.nautical_slip_add(p_block text,p_code text) returns text
language sql security invoker set search_path='' as $$ select proguard_private.nautical_slip_add(p_block,p_code) $$;
revoke execute on function public.nautical_slip_add(text,text) from public,anon,authenticated;
grant execute on function proguard_private.nautical_slip_add(text,text),public.nautical_slip_add(text,text) to authenticated;
