
create table proguard_private.mary_public_kb (
 topic text primary key check(topic ~ '^[a-z0-9_]{2,50}$'),
 pattern text not null check(char_length(pattern) between 3 and 500),
 answer text not null check(char_length(trim(answer)) between 1 and 1000),
 source_reference text not null check(char_length(trim(source_reference)) between 3 and 500),
 priority integer not null check(priority between 1 and 100),
 enabled boolean not null default true,
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_public_kb enable row level security;
revoke all on proguard_private.mary_public_kb from public,anon,authenticated;
create table proguard_private.mary_public_kb_control(
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 enabled_at timestamptz not null default clock_timestamp(),
 authorization_reference text not null
);
alter table proguard_private.mary_public_kb_control enable row level security;
revoke all on proguard_private.mary_public_kb_control from public,anon,authenticated;
insert into proguard_private.mary_public_kb_control values(true,true,clock_timestamp(),'2026-12-10: project owner requested autonomous public knowledge responses and updates via project chat');
-- Public-answer registry: deliberately curated institutional material, not arbitrary customer messages or internal notes.
insert into proguard_private.mary_public_kb(topic,pattern,answer,source_reference,priority)
select v.topic,v.pattern,case when v.topic='viva_vida' then replace(k.answer,'A referência publicada é R$ 2.400; confirme valor e disponibilidade antes de reservar.','Consulte o valor e a disponibilidade para a sua data.') else k.answer end,k.source_reference,v.priority
from (values
 ('perola','\mperola\M','Como é a lancha Pérola do Bonfim?',90),
 ('valentina','\mvalentina\M','Como é a lancha Valentina?',90),
 ('viva_vida','\mviva (a )?vida\M','Como é a lancha Viva a Vida?',90),
 ('jean_mermoz','\m(jean|mermoz)\M','Como é o catamarã Jean Mermoz?',90),
 ('passeios','\m(passeios?|lanchas?|barcos?|embarcacoes?|catamaras?|catamaran|navegar)\M','Quais são as opções de passeio de barco?',30),
 ('servicos','\m(o que tem|o que fazer|o que posso fazer|o que oferecem|servicos|atividades|lazer|conhecer|sobre a marina|como funciona a marina|mais sobre)\M','O que tem na Marina ProGuard?',10),
 ('contato','\m(contato|telefone|whatsapp|zap|email|e-mail|falar com)\M','Qual é o contato da Marina ProGuard?',35),
 ('eventos','\m(eventos?|confraternizacoes?|aniversarios?|casamentos?|festas?|corporativ[oa]s?)\M','A Marina ProGuard recebe eventos e confraternizações?',60),
 ('garagem','\m(guarderia|garagem|armazenamento|guardar|vaga nautica)\M','A Marina oferece guarderia náutica?',60),
 ('localizacao','\m(onde fica|onde e|localizacao|endereco|como chegar|mapa|fica onde|qual lagoa|qual cidade)\M','Onde fica a Marina ProGuard?',75),
 ('horarios','\m(horarios?|funcionamento|abre|abrem|fecha|fecham|aberto|aberta|funciona (hoje|amanha|domingo|segunda|terca|quarta|quinta|sexta|sabado))\M','Qual é o horário da Marina ProGuard?',70),
 ('hospedagem','\m(pousada|hospedagem|hospedar|quartos?|apartamentos?|diarias?|pernoite|dormir|cafe da manha)\M','Como é a hospedagem da Marina ProGuard?',65),
 ('restaurante','\m(restaurante|late ?28|almoco|almocar|jantar|comer|cardapio|menu|mesa)\M','Como entro em contato com o restaurante Laté 28?',65),
 ('venda','\m(venda|vendem|vender|comprar|compra|shop)\M.{0,80}\m(lancha|lanchas|jet ?ski|embarcacoes?|barco|barcos)\M|\mproguard shop\M','A Marina ProGuard vende lanchas e jet skis?',85)
) v(topic,pattern,title,priority)
join public.mary_knowledge k on k.title=v.title and k.status='published' and k.audience='external_review' and (k.source_reference like 'https://marinaproguard.com.br/%' or k.source_reference like 'https://www.instagram.com/marinaproguard/%' or k.source_reference like 'https://share.google/%');
insert into proguard_private.mary_public_kb(topic,pattern,answer,source_reference,priority) values
('jetski','\m(jet[ -]?ski[s]?|moto aquatica|jet)\M','Temos locação de jet ski na Lagoa do Bonfim. Para consultar o preço e os horários disponíveis, me informe a data e a duração desejada. A locação mínima cadastrada nas regras da operação é de uma hora; a disponibilidade precisa ser confirmada.','https://linktr.ee/marina.proguard | regra operacional do projeto: aluguel mínimo de uma hora',65),
('refugio','\mrefugio\M','O catamarã Refúgio aparece nas divulgações da Marina ProGuard. Posso encaminhar uma consulta sobre capacidade, valor e disponibilidade para sua data. Quantas pessoas participarão?','https://www.instagram.com/marinaproguard/reel/DdbnOFRREzZ/ | referência institucional anteriormente registrada na KB',90),
('perola_valor','\m(preco|valor|quanto|custa|custo|orcamento)\M.*\mperola\M|\mperola\M.*\m(preco|valor|quanto|custa|custo|orcamento)\M','O site divulga R$ 4.000 como referência para seis horas na lancha Pérola do Bonfim. O valor atual e a disponibilidade precisam ser confirmados para a data. Qual dia você gostaria de reservar?','https://marinaproguard.com.br/ | página institucional indexada em 2026-12-08',100),
('hospedagem_valor','\m(preco|valor|quanto|custa|custo|orcamento)\M.*\m(pousada|hospedagem|diaria|quarto)\M|\m(pousada|hospedagem|diaria|quarto)\M.*\m(preco|valor|quanto|custa|custo|orcamento)\M','O site divulga como referência R$ 440 por diária ou R$ 420 por diária na contratação de duas diárias, com café da manhã. As tarifas e condições atuais precisam ser confirmadas. Quais datas e quantas pessoas?','https://marinaproguard.com.br/ | página institucional indexada em 2026-12-08',100),
('passeio_inclusoes','\m(o que (esta|vem) incluso|o que inclui|preciso levar|pode levar|levar (comida|bebida)|churrasco|alimentacao)\M','As fichas dos passeios indicam que o cliente leva alimentos, bebidas e descartáveis. A estrutura e as inclusões variam conforme a embarcação e o pacote. Qual lancha ou catamarã você está considerando?','https://marinaproguard.com.br/#passeios | fichas institucionais na KB',45);
create or replace function proguard_private.mary_public_match(p_text text)
returns table(topic text,answer text) language sql stable set search_path='' as $$
 with q as (select proguard_private.mary_public_question_normalize(p_text) s)
 select k.topic,k.answer from proguard_private.mary_public_kb k cross join q
 where k.enabled and exists(select 1 from proguard_private.mary_public_kb_control c where c.enabled)
 and char_length(q.s) between 3 and 500
 and q.s !~ '(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|contas a pagar|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|password|bank|revenue|profit|atendente|humano|gerente|reclama|urgente|emergencia|acidente)'
 and q.s !~ '(\m(quero|gostaria de|vamos|preciso|pode|podem)\M.{0,35}\m(reservar|agendar|confirmar)\M|\m(reserve|agende|confirme)\M)'
 and q.s ~ k.pattern
 order by k.priority desc,k.topic limit 1
$$;
alter table proguard_private.meta_outbound add column auto_public_topic text;
alter table proguard_private.meta_outbound alter column created_by drop not null;
alter table proguard_private.meta_outbound add constraint meta_outbound_actor_or_public check((auto_public_topic is null and created_by is not null) or (auto_public_topic is not null and created_by is null and approved_by is null and auto_knowledge_id is null and kind='text' and inbox_id is not null));
create or replace function proguard_private.mary_public_candidate(p_inbox uuid)
returns table(topic text,answer text) language sql stable set search_path='' as $$
 select coalesce(m.topic,'fallback_'||d.reason),coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(i.message_kind,i.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))))
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join lateral proguard_private.mary_public_match(i.message_text) m on i.message_kind='text' and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and d.intent not in ('restricted','human_handoff','human_owned')
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$$;
create or replace function proguard_private.mary_public_outbound_eligible(p_id uuid)
returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from proguard_private.meta_outbound o cross join lateral proguard_private.mary_public_candidate(o.inbox_id) c join proguard_private.mary_inbound_drafts d on d.inbox_id=o.inbox_id and d.thread_id=o.thread_id where o.id=p_id and o.auto_public_topic=c.topic and o.body=c.answer and o.created_by is null and o.approved_by is null and o.auto_knowledge_id is null and o.kind='text')
$$;
CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; n integer:=0;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  select * into p from proguard_private.mary_triage(i.message_kind,i.message_text,t.state);
  k:=null;
  if i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and i.message_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(i.message_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason is distinct from 'public_kb' and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and i.message_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,i.message_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason is distinct from 'public_kb' and p.intent in ('unknown','customer_support') and i.message_kind='text' and t.state='review_only'
    and lower(coalesce(i.message_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,i.message_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $function$
;
CREATE OR REPLACE FUNCTION proguard_private.queue_mary_legacy_faq(p_limit integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare r record;i uuid;n integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-auto-faq',0));
 for r in select d.inbox_id,d.thread_id,k.id knowledge_id,case when d.reason='approved_external_faq' then k.answer else proguard_private.mary_bounded_conversation_reply(q.message_kind,q.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))) end answer,k.created_by,p.approved_by,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.channel_inbox q on q.id=d.inbox_id and q.provider_event_at>now()-interval '10 minutes'
 join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active and a.outbound_enabled
 join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and (p.knowledge_id=d.knowledge_id or (d.knowledge_id is null and d.reason in ('recognized_greeting_pt','recognized_greeting_en','availability_and_terms_require_verification','media_requires_review','service_requires_qualified_review','insufficient_context_or_language') and a.channel='whatsapp' and a.provider_recipient_id='1418409091364984')) and p.enabled and p.expires_at>now()
 join public.mary_knowledge k on k.id=p.knowledge_id and k.status='published' and k.audience='external_review' and char_length(trim(k.answer)) between 1 and 1000 and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')
 where not (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984') and ((d.reason='approved_external_faq' and k.answer=d.draft) or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.title='O que tem na Marina ProGuard?' and p.answer_hash='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a' and d.knowledge_id is null and proguard_private.mary_bounded_conversation_reply(q.message_kind,q.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))) is not null and not exists(select 1 from proguard_private.meta_outbound prev join proguard_private.mary_inbound_drafts prior on prior.inbox_id=prev.inbox_id and prior.reason=d.reason where prev.thread_id=t.id and prev.auto_knowledge_id=k.id and prev.approved_at>now()-interval '5 minutes' and prev.status in ('queued','sending','accepted','uncertain')))) and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=d.inbox_id)
 order by q.provider_event_at,d.inbox_id limit p_limit
 loop
 if not proguard_private.meta_allowed(r.thread_id,'text',null) then continue;end if;
 insert into proguard_private.meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by,approved_by,approved_at,auto_knowledge_id,expires_at)
 values(r.thread_id,r.inbox_id,r.department_id,r.channel,r.account_ref,r.recipient_ref,r.sender_ref,'text',r.answer,'queued',gen_random_uuid(),r.created_by,r.approved_by,clock_timestamp(),r.knowledge_id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into i;
 if i is null then continue;end if;
 if not proguard_private.mary_auto_eligible(i) then update proguard_private.meta_outbound set status='cancelled',error_code='auto_ineligible' where id=i;
 else n:=n+1;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(i,'auto_reply_evaluated');
 end loop;return n;
end; $function$
;
create or replace function proguard_private.queue_mary_auto_faq(p_limit integer)
returns integer language plpgsql security definer set search_path='' as $$
declare r record; v_id uuid; n integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-auto-faq',0));
 for r in select d.inbox_id,t.id thread_id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,c.topic,c.answer
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id
 join proguard_private.channel_inbox q on q.id=d.inbox_id and q.provider_event_at>now()-interval '10 minutes'
 cross join lateral proguard_private.mary_public_candidate(d.inbox_id) c
 where c.answer is not null and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=d.inbox_id)
 order by q.provider_event_at,d.inbox_id limit p_limit
 loop
 v_id:=null;
 insert into proguard_private.meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by,approved_by,approved_at,auto_public_topic,expires_at)
 values(r.thread_id,r.inbox_id,r.department_id,r.channel,r.account_ref,r.recipient_ref,r.sender_ref,'text',r.answer,'queued',gen_random_uuid(),null,null,clock_timestamp(),r.topic,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into v_id;
 if v_id is null then continue;end if;
 if not proguard_private.mary_public_outbound_eligible(v_id) then update proguard_private.meta_outbound set status='cancelled',error_code='auto_ineligible' where id=v_id;
 else n:=n+1;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(v_id,'auto_public_kb_evaluated');
 end loop;
 if n<p_limit then n:=n+proguard_private.queue_mary_legacy_faq(p_limit-n);end if;
 return n;
end; $$;
CREATE OR REPLACE FUNCTION proguard_private.claim_meta_outbound(p_channel text, p_account text, p_recipient text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id) or (o.auto_public_topic is not null and not proguard_private.mary_public_outbound_eligible(o.id)) or (o.auto_public_topic is null and (not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (o.auto_knowledge_id is not null and not proguard_private.mary_auto_eligible(o.id)))) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1);
 end loop;return null;
end; $function$
;
revoke execute on function proguard_private.mary_public_match(text),proguard_private.mary_public_candidate(uuid),proguard_private.mary_public_outbound_eligible(uuid),proguard_private.queue_mary_legacy_faq(integer) from public,anon,authenticated;

