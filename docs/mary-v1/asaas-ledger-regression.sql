
do $test$
declare a uuid:=gen_random_uuid();b uuid:=gen_random_uuid();c uuid;d uuid;j jsonb;e jsonb;l uuid;today date:=(clock_timestamp() at time zone 'America/Fortaleza')::date;
begin
 insert into proguard_private.asaas_sandbox_charges(customer_id,amount_minor,due_date,requested_by,approved_by,approved_at,status) values('cus_fixture',75000,today+1,a,b,clock_timestamp(),'approved') returning id into c;
 j:=proguard_private.asaas_sandbox_claim_charge();if (j->>'id')::uuid is distinct from c then raise exception 'Claim failed';end if;
 l:=(j->>'lease')::uuid;
 if proguard_private.asaas_sandbox_claim_charge() is not null then raise exception 'Duplicate claim';end if;
 if proguard_private.asaas_sandbox_finish_charge(c,gen_random_uuid(),'pay_fixture') then raise exception 'Wrong lease accepted';end if;
 if not proguard_private.asaas_sandbox_finish_charge(c,l,'pay_fixture') then raise exception 'Finish failed';end if;
 perform proguard_private.asaas_sandbox_enqueue_event('evt_preliminary','pay_fixture','PAYMENT_CONFIRMED');
 e:=proguard_private.asaas_sandbox_claim_event();l:=(e->>'lease')::uuid;
 if not proguard_private.asaas_sandbox_finish_event('evt_preliminary',l,'observed',null,null) then raise exception 'Preliminary finish failed';end if;
 if not exists(select 1 from proguard_private.asaas_sandbox_charges where id=c and status='pending') then raise exception 'Preliminary event changed charge';end if;
 perform proguard_private.asaas_sandbox_enqueue_event('evt_fixture','pay_fixture','PAYMENT_RECEIVED');
 perform proguard_private.asaas_sandbox_enqueue_event('evt_fixture','pay_fixture','PAYMENT_RECEIVED');
 begin perform proguard_private.asaas_sandbox_enqueue_event('evt_fixture','pay_other','PAYMENT_RECEIVED');raise exception 'Replay accepted';exception when unique_violation then null;end;
 e:=proguard_private.asaas_sandbox_claim_event();l:=(e->>'lease')::uuid;
 if e->'event'->>'event_id' is distinct from 'evt_fixture' then raise exception 'Event claim failed';end if;
 begin perform proguard_private.asaas_sandbox_finish_event('evt_fixture',l,'receipt_evidence',74999,today);raise exception 'Wrong amount accepted';exception when check_violation then null;end;
 if not proguard_private.asaas_sandbox_finish_event('evt_fixture',l,'receipt_evidence',75000,today) then raise exception 'Evidence finish failed';end if;
 perform proguard_private.asaas_sandbox_enqueue_event('evt_refund','pay_fixture','PAYMENT_REFUNDED');
 e:=proguard_private.asaas_sandbox_claim_event();l:=(e->>'lease')::uuid;
 perform proguard_private.asaas_sandbox_finish_event('evt_refund',l,'review_required',null,null);
 perform proguard_private.asaas_sandbox_enqueue_event('evt_late','pay_fixture','PAYMENT_RECEIVED');
 e:=proguard_private.asaas_sandbox_claim_event();l:=(e->>'lease')::uuid;
 perform proguard_private.asaas_sandbox_finish_event('evt_late',l,'receipt_evidence',75000,today);
 if not exists(select 1 from proguard_private.asaas_sandbox_charges where id=c and status='review_required') then raise exception 'Review not sticky';end if;
 insert into proguard_private.asaas_sandbox_charges(customer_id,amount_minor,due_date,requested_by,approved_by,approved_at,status) values('cus_fixture',100,today+1,a,b,clock_timestamp(),'approved') returning id into d;
 j:=proguard_private.asaas_sandbox_claim_charge();if (j->>'id')::uuid is distinct from d then raise exception 'Second claim failed';end if;
 update proguard_private.asaas_sandbox_charges set lease_until=clock_timestamp()-interval '1 second' where id=d;
 if proguard_private.asaas_sandbox_claim_charge() is not null then raise exception 'Expired creation retried';end if;
 if not exists(select 1 from proguard_private.asaas_sandbox_charges where id=d and status='uncertain') then raise exception 'Uncertain state missing';end if;
 if has_table_privilege('authenticated','proguard_private.asaas_sandbox_charges','SELECT') or has_function_privilege('service_role','proguard_private.asaas_sandbox_claim_charge()','EXECUTE') then raise exception 'Sandbox not isolated';end if;
end;$test$;