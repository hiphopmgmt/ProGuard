-- Sprint 06. Synthetic marine readings and demand counts. No provider and no promotion.
begin;
do $$
declare
 marina uuid; eventos uuid; mgr uuid:=gen_random_uuid(); reviewer uuid:=gen_random_uuid();
 other uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); admin uuid:=gen_random_uuid();
 customer uuid:=gen_random_uuid(); guest uuid:=gen_random_uuid(); thread uuid:=gen_random_uuid(); foreign_thread uuid:=gen_random_uuid();
 weather_id uuid; wind_id uuid; tide_id uuid; forecast jsonb; advice text; week0 date;
 today date:=(clock_timestamp() at time zone 'America/Fortaleza')::date;
 observed timestamptz:=clock_timestamp()-interval '20 minutes';
begin
 week0:=today-((extract(dow from today)::int+6)%7);
 select id into marina from public.departments where name='Marina';
 select id into eventos from public.departments where name='Eventos';
 insert into auth.users(id) values(mgr),(reviewer),(other),(op),(admin);
 insert into public.memberships(user_id,role,department_id) values
  (mgr,'manager',marina),(reviewer,'manager',marina),(other,'manager',eventos),(op,'operator',marina),(admin,'admin',null);
 insert into public.customers(id,name,department_id) values
  (customer,'Cliente sintético',marina),(guest,'Cliente eventos',eventos);
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
  values('whatsapp','s6-marina','s6-marina',marina,true,false),
        ('instagram','s6-eventos','s6-eventos',eventos,true,false);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
  values(thread,marina,'whatsapp','s6-marina','s6-marina','sender-s6'),
        (foreign_thread,eventos,'instagram','s6-eventos','s6-eventos','sender-s6b');
 insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
  values(thread,customer,'verified','synthetic',mgr,reviewer,clock_timestamp()-interval '1 hour',clock_timestamp()+interval '1 day'),
        (foreign_thread,guest,'verified','synthetic-b',other,admin,clock_timestamp()-interval '1 hour',clock_timestamp()+interval '1 day');

 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.mary_record_marine(marina,'weather','fonte sintetica',observed,3,'Céu sintético',null,gen_random_uuid());
  raise exception 'Operator published marine data';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 weather_id:=public.mary_record_marine(marina,'weather','fonte sintetica',observed,3,'Céu sintético',null,gen_random_uuid());
 begin
  perform public.mary_review_marine(weather_id,true);
  raise exception 'Self review of marine data accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.mary_review_marine(weather_id,true)='approved';
 advice:=public.mary_marine_customer(thread);
 assert advice like '%Não tenho%';
 assert position('Céu sintético' in advice)=0;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 wind_id:=public.mary_record_marine(marina,'wind','fonte sintetica',observed,3,'Leitura sintética',12,gen_random_uuid());
 tide_id:=public.mary_record_marine(marina,'tide','fonte sintetica',observed,3,'Maré sintética',1,gen_random_uuid());
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.mary_review_marine(wind_id,true)='approved';
 assert public.mary_review_marine(tide_id,true)='approved';
 advice:=public.mary_marine_customer(thread);
 assert advice like '%dentro do prazo%';
 assert position('Leitura sintética' in advice)=0;
 begin
  perform public.mary_marine_customer(foreign_thread);
  raise exception 'Eventos thread leaked through Marina reviewer';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 advice:=public.mary_marine_customer(thread);
 assert advice like '%dentro do prazo%';
 update proguard_private.mary_marine_readings set valid_until=clock_timestamp()-interval '1 minute'
  where department_id=marina and kind='wind';
 advice:=public.mary_marine_customer(thread);
 assert advice like '%Não tenho%';
 assert position('Leitura sintética' in advice)=0;

 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 forecast:=public.mary_build_forecast(marina);
 assert forecast->>'enabled'='false' and forecast->>'reason'='insufficient_history' and forecast->>'promotion'='false';
 perform public.mary_record_demand(marina,week0-28,10,'contagem sintetica',gen_random_uuid());
 perform public.mary_record_demand(marina,week0-21,12,'contagem sintetica',gen_random_uuid());
 perform public.mary_record_demand(marina,week0-14,8,'contagem sintetica',gen_random_uuid());
 forecast:=public.mary_build_forecast(marina);
 assert forecast->>'enabled'='false' and forecast->>'reason'='insufficient_history';
 perform public.mary_record_demand(marina,week0-7,14,'contagem sintetica',gen_random_uuid());
 forecast:=public.mary_build_forecast(marina);
 assert forecast->>'enabled'='false' and forecast->>'reason'='awaiting_review' and forecast->>'promotion'='false';
 assert (forecast->>'baseline')::numeric=10;
 begin
  perform public.mary_review_forecast((forecast->>'id')::uuid,true);
  raise exception 'Self approval of forecast accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.mary_review_forecast((forecast->>'id')::uuid,true);
  raise exception 'Other department approved Marina forecast';
 exception when insufficient_privilege then null; end;
 begin
  perform public.mary_demand_recommendation(marina);
  raise exception 'Other department read Marina forecast';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.mary_review_forecast((forecast->>'id')::uuid,true)='approved';
 forecast:=public.mary_demand_recommendation(marina);
 assert forecast->>'enabled'='true' and forecast->>'advice' like '%Não é decisão de tripulação%' and forecast->>'promotion'='false';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.mary_record_demand(marina,week0,9,'contagem posterior',gen_random_uuid());
 forecast:=public.mary_demand_recommendation(marina);
 assert forecast->>'enabled'='false' and forecast->>'reason'='stale_forecast' and forecast->>'advice' is null;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 forecast:=public.mary_release_decision();
 assert forecast->>'decision'='no_go' and forecast->>'promotion'='false' and forecast->>'reason'='external_acceptance_open';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'role','authenticated','aal','aal1')::text,true);
 execute 'set local role authenticated';
 forecast:=public.mary_release_decision();
 assert forecast->>'decision'='no_go' and forecast->>'promotion'='false';
 execute 'reset role';
end; $$;
rollback;
