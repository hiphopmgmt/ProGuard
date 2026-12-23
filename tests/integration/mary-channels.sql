begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{}';
do $$
declare actor uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); dept uuid; tid uuid; mid uuid; cid uuid;
 ch text; oid uuid; token uuid;
begin
 select id into strict dept from departments where name='Marina';
 insert into auth.users(id) values(actor),(other);
 insert into memberships(user_id,role) values(actor,'admin'),(other,'admin');
 foreach ch in array array['instagram','whatsapp'] loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
  insert into mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
   values(dept,ch,'100001','200001','300001') returning id into tid;
  insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,sender_ref,department_id,message_kind,message_text,provider_event_at)
   values(ch,gen_random_uuid()::text,repeat('0',64),'100001','200001','300001',dept,'text','Quero falar com uma pessoa',now()) returning id into mid;
  insert into mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
   values(mid,tid,dept,'human_handoff','priority') returning id into cid;
  assert public.act_handoff_case(cid,'take',null);
  assert not public.act_handoff_case(cid,'take',null);
  begin
   perform public.change_mary_thread(tid,'resume');
   raise exception 'Owned case abandoned';
  exception when check_violation then null; end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  assert not public.act_handoff_case(cid,'resolve','Sem autorização');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
  assert public.act_handoff_case(cid,'resolve','Atendimento encerrado');
  assert (select state from mary_threads where id=tid)='human_owned';
  assert public.change_mary_thread(tid,'resume')='review_only';
  assert (select count(*) from mary_thread_events where thread_id=tid)=2;
  token:=gen_random_uuid();
  insert into meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,
     kind,body,request_key,created_by,approved_by,approved_at,status,attempts,lease,lease_until)
   values(tid,mid,dept,ch,'100001','200001','300001','text','Teste',gen_random_uuid(),actor,other,now(),'sending',1,token,now()+interval '2 minutes') returning id into oid;
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  assert not public.finish_meta_outbound(oid,gen_random_uuid(),'accepted','wrong',null);
  assert public.finish_meta_outbound(oid,token,'rate_limited',null,'rate_limited');
  assert exists(select from meta_outbound where id=oid and status='queued' and next_at>now() and lease is null);
  token:=gen_random_uuid();
  update meta_outbound set status='sending',lease=token,lease_until=now()+interval '2 minutes',attempts=2 where id=oid;
  assert public.finish_meta_outbound(oid,token,'uncertain',null,'transport_unknown');
  assert not public.finish_meta_outbound(oid,token,'accepted','late',null);
  assert exists(select from meta_outbound where id=oid and status='uncertain' and lease is null);
 end loop;
end $$;
rollback;
