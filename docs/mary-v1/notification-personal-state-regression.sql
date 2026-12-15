
do $test$
declare a uuid:=gen_random_uuid();b uuid:=gen_random_uuid();d uuid;other uuid;k text; rev bigint;before_state text;
begin
 select id into d from public.departments order by id limit 1;
 select id into other from public.departments where id<>d order by id limit 1;
 if d is null or other is null then raise exception 'Two departments required';end if;
 insert into auth.users(id,email) values(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
 insert into public.memberships(user_id,role,department_id) values(a,'operator',d),(b,'operator',other);
 insert into proguard_private.ops_alerts(department_id,kind,occurrence_count,state) values(d,'maintenance_overdue',1,'open') on conflict(department_id,kind) do nothing;
 select revision,state into rev,before_state from proguard_private.ops_alerts where department_id=d and kind='maintenance_overdue';
 k:=d::text||':maintenance_overdue:'||rev::text;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 if not public.mary_notice_state_write(array[k,k],true,null) then raise exception 'Write failed';end if;
 if not public.mary_notice_state_write(array[k],null,true) then raise exception 'Archive failed';end if;
 if public.mary_notice_state_read(array[k]) is distinct from jsonb_build_object(k,jsonb_build_object('read',true,'archived',true)) then raise exception 'Read/archive state mismatch';end if;
 if not public.mary_notice_state_write(array[k],false,null) or (public.mary_notice_state_read(array[k])->k->>'archived')::boolean is distinct from true then raise exception 'Partial update lost archive';end if;
 begin perform public.mary_notice_state_write(array[k,'invalid'],true,false);raise exception 'Invalid batch accepted';exception when insufficient_privilege then null;end;
 if (public.mary_notice_state_read(array[k])->k->>'read')::boolean is distinct from false then raise exception 'Invalid batch mutated state';end if;
 if (select state from proguard_private.ops_alerts where department_id=d and kind='maintenance_overdue') is distinct from before_state then raise exception 'Personal state altered source';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated','aal','aal1')::text,true);
 if public.mary_notice_state_read(array[k])<>'{}'::jsonb then raise exception 'Cross-user state exposed';end if;
 begin perform public.mary_notice_state_write(array[k],true,true);raise exception 'Cross-department write accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 update public.memberships set active=false where user_id=a;
 begin perform public.mary_notice_state_read(array[k]);raise exception 'Revoked actor read accepted';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','proguard_private.mary_notification_inbox_state','SELECT') or has_function_privilege('anon','public.mary_notice_state_write(text[],boolean,boolean)','EXECUTE') then raise exception 'Unexpected grants';end if;
end;$test$;
