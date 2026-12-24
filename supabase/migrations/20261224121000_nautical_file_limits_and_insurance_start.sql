-- Vessel registration stores the original policy and title, including files larger than the old byte cap.
do $$
declare item record;
begin
 for item in
  select conname from pg_constraint
  where conrelid='proguard_private.nautical_files'::regclass and contype='c' and pg_get_constraintdef(oid) like '%octet_length(bytes)%'
 loop
  execute format('alter table proguard_private.nautical_files drop constraint %I', item.conname);
 end loop;
end $$;
alter table proguard_private.nautical_files add constraint nautical_files_bytes_check check (octet_length(bytes) between 16 and 52428800);

create or replace function proguard_private.nautical_file_put(p_vessel uuid,p_kind text,p_name text,p_mime text,p_base64 text) returns uuid
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; b bytea; id uuid;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if auth.uid() is null or not found or not proguard_private.nautical_can_vessel(v.department_id, v.department_ids) then raise exception 'Access denied' using errcode='42501';end if;
 if p_kind not in ('document','photo') or p_mime not in ('image/jpeg','image/png','application/pdf') or p_base64 is null or char_length(p_base64)>69905068 or char_length(trim(p_name)) not between 1 and 120 or p_name ~ '[[:cntrl:]]' then raise exception 'Invalid file' using errcode='22023';end if;
 if (select count(*) from proguard_private.nautical_files where vessel_id=v.id)>=12 then raise exception 'File limit' using errcode='23514';end if;
 b:=decode(p_base64,'base64');
 if octet_length(b) not between 16 and 52428800 then raise exception 'Invalid file' using errcode='22023';end if;
 if (p_mime='image/jpeg' and substring(b from 1 for 3)<>decode('ffd8ff','hex')) or (p_mime='image/png' and substring(b from 1 for 8)<>decode('89504e470d0a1a0a','hex')) or (p_mime='application/pdf' and substring(b from 1 for 5)<>'%PDF-'::bytea) then raise exception 'Invalid file' using errcode='22023';end if;
 insert into proguard_private.nautical_files(vessel_id,kind,filename,mime,bytes,created_by) values(v.id,p_kind,trim(p_name),p_mime,b,auth.uid()) returning nautical_files.id into id;
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,detail) values(v.id,auth.uid(),'erp','file_stored',jsonb_build_object('kind',p_kind,'file_id',id));
 return id;
end $$;

insert into proguard_private.nautical_technical_fields(field_key,kind,options)
values ('insurance_start','date','[]'::jsonb)
on conflict (field_key) do nothing;
