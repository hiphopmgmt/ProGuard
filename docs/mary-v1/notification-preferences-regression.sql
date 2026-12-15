
do $test$
declare a uuid:=gen_random_uuid();b uuid:=gen_random_uuid();d uuid;
begin
 select id into d from public.departments order by id limit 1;
 insert into auth.users(id,email) values(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
 insert into public.memberships(user_id,role,department_id) values(a,'operator',d),(b,'operator',d);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 if not public.mary_notification_preferences_set('22:00','07:00') then raise exception 'Set failed';end if;
 if not proguard_private.mary_notification_quiet(a,'quote_expiring','2026-12-12T02:00:00Z') or proguard_private.mary_notification_quiet(a,'quote_expiring','2026-12-12T10:00:00Z') then raise exception 'Midnight interval failed';end if;
 if proguard_private.mary_notification_quiet(a,'nautical_launch_requested','2026-12-12T02:00:00Z') or proguard_private.mary_notification_quiet(a,'maintenance_overdue','2026-12-12T02:00:00Z') then raise exception 'Critical event muted';end if;
 if public.mary_notification_preferences_read() is distinct from '{"quiet_start":"22:00","quiet_end":"07:00"}'::jsonb then raise exception 'Read mismatch';end if;
 begin perform public.mary_notification_preferences_set('22:00','22:00');raise exception 'Invalid window accepted';exception when invalid_parameter_value then null;end;
 begin perform public.mary_notification_preferences_set('22:00',null);raise exception 'Partial interval accepted';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated','aal','aal1')::text,true);
 if public.mary_notification_preferences_read() is distinct from '{"quiet_start":null,"quiet_end":null}'::jsonb then raise exception 'Other user preferences leaked';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 perform public.mary_notification_preferences_set('09:00','12:00');
 if not proguard_private.mary_notification_quiet(a,'quote_expired','2026-12-12T13:00:00Z') or proguard_private.mary_notification_quiet(a,'quote_expired','2026-12-12T15:00:00Z') then raise exception 'Daytime window failed';end if;
 perform public.mary_notification_preferences_set(null,null);
 if proguard_private.mary_notification_quiet(a,'quote_expiring','2026-12-12T02:00:00Z') then raise exception 'Disable failed';end if;
 if has_table_privilege('authenticated','proguard_private.mary_notification_preferences','SELECT') then raise exception 'Private data exposed';end if;
end;$test$;
