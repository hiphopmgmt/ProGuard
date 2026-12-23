begin;
set local request.jwt.claims='{}';
do $$
declare actor uuid:=gen_random_uuid(); other uuid:=gen_random_uuid();
begin
 insert into auth.users(id) values(actor),(other);
 insert into public.memberships(user_id,role) values(actor,'admin'),(other,'admin');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 assert public.mary_read_shortcut('save','rotina','tasks','today')='true'::jsonb;
 assert public.mary_read_shortcut('save','rotina','tasks','today')='true'::jsonb;
 assert public.mary_read_shortcut('save','rotina','bookings','today')='"conflict"'::jsonb;
 assert public.mary_read_shortcut('replace','rotina','obligations','tomorrow')='true'::jsonb;
 assert public.mary_read_shortcut('read','rotina',null,null)='{"intent":"obligations","period":"tomorrow"}'::jsonb;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
 assert public.mary_read_shortcut('read','rotina',null,null) is null;
 assert public.mary_read_shortcut('forget','rotina',null,null) is null;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 begin
  perform public.mary_read_shortcut('read','rotina',null,null);
  raise exception 'MFA bypassed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 begin
  perform public.mary_read_shortcut('save','outro','create_booking_hold','today');
  raise exception 'Mutation saved';
 exception when insufficient_privilege then null; end;
 assert public.mary_read_shortcut('forget','rotina',null,null)='true'::jsonb;
 assert public.mary_read_shortcut('read','rotina',null,null) is null;
 assert (select count(*) from proguard_private.audit_events where entity_type='mary_read_shortcut' and actor_id=actor)=3;
end $$;
rollback;
