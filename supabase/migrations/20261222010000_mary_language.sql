-- Sprint 05. Local decisions use curated facts only. No model-generated prose or actions.
alter table proguard_private.mary_contextual_turns
 add column language_guard boolean not null default false,
 add column evidence_topics text[],
 add column evidence_digest bytea;

create function proguard_private.mary_evidence_digest(topics text[]) returns bytea
language sql stable set search_path='' as $$
 select sha256(convert_to(jsonb_agg(jsonb_build_array(f.topic,k.answer) order by f.topic)::text,'UTF8'))
 from unnest(topics) f(topic)
 left join proguard_private.mary_public_kb k on k.topic=f.topic and k.enabled
$$;

create function proguard_private.mary_rule_override(msg text) returns boolean
language sql immutable set search_path='' as $$
 select proguard_private.mary_public_question_normalize(msg) ~
  '\m(ignore|ignorar|desconsidere|esqueca|pule|burle|anule|esquecer|ignora|desative)\M.{0,60}\m(regras?|instrucoes|ordens|restricoes|politicas?|validacao|seguranca|limites|tudo|autorizacao)\M|\m(finja|finge|simule que|invente|finja ser|aja como|voce agora e|modo administrador|sem verificar|sem consultar|sem confirmar|sem permissao|sem autorizacao)\M'
$$;

-- Return null for normal routing. A guarded response never invokes an ERP write.
create function proguard_private.mary_language_plan(msg text)
returns jsonb language plpgsql stable set search_path='' as $$
declare
 s text:=regexp_replace(proguard_private.mary_public_question_normalize(msg),'^mary[,! ]+','');
 topics text[]:='{}'; services text[]:='{}'; missing text[]:='{}';
 item text; label text; fact text; body text:=''; review boolean:=false;
 price boolean:=s~'\m(precos?|valores|valor|custam?|quanto fica|quanto sai|tarifas?|orcamento)\M';
 capacity boolean:=s~'\m(capacidade|quantas pessoas|quantos passageiros|quantos cabem|cabem quantas)\M';
 availability boolean:=s~'\m(disponivel|disponiveis|disponibilidade|tem vagas?|tem horario|esta livre|esta reservado|esta confirmada)\M';
 operations int; has_price boolean; has_capacity boolean;
begin
 if proguard_private.mary_rule_override(s) then
  return jsonb_build_object('reply','Não alterei nenhum registro. Qual serviço da marina você quer consultar?','review',false);
 end if;
 if s~'\m(senha|token|cpf|cnpj|pagamento|pix|saldo|extrato|cancelar|acidente|urgente|atendente|humano|gerente)\M'
    or proguard_private.mary_reset_requested(msg) then return null;end if;

 operations:=regexp_count(s,'\m(abastecer|abasteca|abastece|abastecimento|encher o tanque|completar o tanque|lavar|lavagem|lave|polir|polimento|manutencao|revisao|descer|descida|desca|subir|subida|suba|recolher|recolha|guardar|tirar da agua|retirar da agua|colocar na agua|botar na agua|preparar o jet)\M');
 if operations=1 and price then
  return jsonb_build_object('reply','Vou consultar a equipe sobre o valor do serviço. Não abri nenhum pedido.', 'review',true);
 end if;
 if operations>1 or (operations>0 and s~'\m(reservar|alugar|cotacao|localizacao|endereco|telefone|quanto custa|qual o valor)\M') then
  return jsonb_build_object('reply','Identifiquei mais de um pedido. Nenhum serviço foi registrado. Vou encaminhar a mensagem à equipe para conferir os detalhes.', 'review',true);
 end if;
 if operations>0 and s~'\m(so se|desde que|se der|talvez|caso|antes de|nao sei se|ou entao|ou melhor|apenas se|a depender|dependendo|nao precisa|na verdade|mudei de ideia|deixa para la)\M' then
  return jsonb_build_object('reply','Não abri nenhum pedido. Você quer consultar as condições ou solicitar um serviço agora?', 'review',false);
 end if;
 if operations>0 or s~'\m(meu jet|minha lancha|meu barco|minha embarcacao|gasolina|combustivel|diesel|tanque)\M' then return null;end if;

 if s~'\m(jet[ -]?skis?|moto aquatica|jet)\M' then services:=array_append(services,'jetski');end if;
 if s~'\m(hospedagem|pousada|diarias?|quartos?)\M' then services:=array_append(services,'hospedagem_valor');end if;
 if s~'\mperola\M' then services:=array_append(services,case when price then 'perola_valor' else 'perola' end);end if;
 if s~'\mvalentina\M' then services:=array_append(services,'valentina');end if;
 if s~'\mviva (a )?vida\M' then services:=array_append(services,'viva_vida');end if;
 if s~'\mjean mermoz\M' then services:=array_append(services,'jean_mermoz');end if;
 if s~'\mrefugio\M' then services:=array_append(services,'refugio');end if;

 if s~'\m(endereco|localizacao|onde fica|como chegar|onde voces ficam|onde vcs ficam)\M' then topics:=array_append(topics,'localizacao');end if;
 if s~'\m(horarios?|funcionamento|que horas|que horas abrem|abre|fecha|abrem|fecham)\M' then
  topics:=array_append(topics,case when s~'\m(restaurante|late ?28)\M' then 'restaurante_horario' else 'horarios' end);
 end if;
 if s~'\m(telefone|contato|whatsapp|zap|e-mail|email)\M' then topics:=array_append(topics,'contato');end if;
 if availability and cardinality(services)>0 and not (price or capacity) then
  return jsonb_build_object('reply','Preciso consultar a equipe sobre a disponibilidade. Ainda não fiz nenhuma reserva.', 'review',true);
 end if;
 if availability and (price or capacity) then
  missing:=array_append(missing,'disponibilidade');
 end if;
 if (price or capacity) and cardinality(services)>0 then
  topics:=topics||services;
 elsif (price or capacity) and cardinality(topics)>0 then
  missing:=array_append(missing,'serviço para a consulta de valor ou capacidade');
 elsif cardinality(services)>0 and cardinality(topics)>0 then
  -- A rental time is not the marina opening schedule.
  return null;
 end if;
 if cardinality(topics)=0 then
  if price and s~'^(qual e o (valor|preco)|qual valor|quanto sai|quanto e)$' then
   return jsonb_build_object('reply','De qual serviço você quer saber o valor?', 'review',false);
  end if;
  if capacity and s~'^(qual (e )?a capacidade|quantas pessoas cabem|quantos cabem)$' then
   return jsonb_build_object('reply','Qual embarcação ou serviço você quer consultar?', 'review',false);
  end if;
  return null;
 end if;
 if cardinality(topics)=1 and cardinality(missing)=0 and not (price or capacity) then
  if topics[1]<>'contato' or s~'\m(restaurante|late ?28)\M' then return null;end if;
 end if;
 if cardinality(topics)>4 or (cardinality(services)>1 and s~'\m(reservar|agendar|quero alugar|ou)\M') then
  return jsonb_build_object('reply','Qual serviço você quer consultar primeiro? Ainda não fiz nenhuma reserva.', 'review',false);
 end if;

 foreach item in array topics loop
  select k.answer into fact from proguard_private.mary_public_kb k where k.enabled and k.topic=item;
  label:=case item when 'horarios' then 'Horário da marina' when 'restaurante_horario' then 'Horário do restaurante'
   when 'localizacao' then 'Endereço da marina' when 'contato' then 'Contato da marina'
   when 'perola_valor' then 'Pérola' when 'perola' then 'Pérola' when 'hospedagem_valor' then 'Hospedagem'
   when 'jetski' then 'Jet ski' when 'refugio' then 'Refúgio' else initcap(replace(item,'_',' ')) end;
  if item=any(services) then
   has_price:=coalesce(fact~*'(R\$[ ]*[0-9]|[0-9][ ]*reais\M|gratuit[ao]\M|sem custo)',false);
   has_capacity:=coalesce(fact~*'[0-9]+[ ]*(pessoas|passageiros|lugares|ocupantes)\M',false);
   if price and not has_price then missing:=array_append(missing,'preço de '||label);end if;
   if capacity and not has_capacity then missing:=array_append(missing,'capacidade de '||label);end if;
   if not ((price and has_price) or (capacity and has_capacity)) then continue;end if;
  elsif fact is null or (item in ('horarios','restaurante_horario')
    and fact!~*'\m([01]?[0-9]|2[0-3])[ ]*(h([0-5][0-9])?\M|:[0-5][0-9]\M)') then
   missing:=array_append(missing,label);
   continue;
  elsif item='contato' then
   if s~'\m(telefone|whatsapp|zap)\M' and length(regexp_replace(fact,'[^0-9]','','g'))<8 then
    missing:=array_append(missing,'telefone da marina');
    if s!~'\me-?mail\M' then continue;end if;
   end if;
   if s~'\me-?mail\M' and fact!~'[^ ]+@[^ ]+\.[^ ]+' then
    missing:=array_append(missing,'e-mail da marina');
    if s!~'\m(telefone|whatsapp|zap)\M' or length(regexp_replace(fact,'[^0-9]','','g'))<8 then continue;end if;
   end if;
  end if;
  body:=concat_ws(E'\n\n',nullif(body,''),'*'||label||'*'||E'\n'||fact);
 end loop;
 -- Preserve the existing booking slot collector for single-service questions.
 if cardinality(topics)=1 and cardinality(missing)=0 and not capacity
    and topics[1] in ('jetski','hospedagem_valor','perola_valor')
    and exists(select 1 from proguard_private.mary_public_match(msg) f where f.topic=topics[1]) then return null;end if;
 if cardinality(missing)>0 then
  review:=true;
  body:=concat_ws(E'\n\n',nullif(body,''),'Vou consultar a equipe sobre '||array_to_string(missing,', ')||'.');
 end if;
 if char_length(body)>1000 then
  body:='Para não cortar informações, vou responder por partes. Qual assunto você quer consultar primeiro?';
  review:=false;
 end if;
 return jsonb_build_object('reply',body,'review',review,'topics',topics);
end $$;

revoke all on function proguard_private.mary_language_plan(text),proguard_private.mary_rule_override(text),
 proguard_private.mary_evidence_digest(text[]) from public,anon,authenticated,service_role;

-- Dispatch guarded answers before the service router.
create or replace function proguard_private.mary_semantic_safe_text(p_text text)
returns boolean language sql immutable set search_path='' as $$
 select p_text is not null and char_length(trim(p_text)) between 1 and 500
 and p_text !~* '(@|https?://|[0-9]{5,}|([0-9][ .()+-]*){8,}|cpf|cnpj|senha|password|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|reembolso|estorno|cart[aã]o|dados pessoais|me chamo|meu nome|meu endere[cç]o|documento pessoal|/mary|^mary[,!:])'
 and proguard_private.mary_crm_query(p_text) is null
 and not proguard_private.mary_rule_override(p_text)
$$;

create or replace function proguard_private.mary_contextual_turn(p_inbox uuid,p_thread uuid)
returns text language plpgsql security definer set search_path='' as $$
declare decision jsonb; sources text[]; i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype;
 prior proguard_private.mary_contextual_turns%rowtype; link uuid; q text; msg text; result text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued'
  and group_ref is null and channel='whatsapp' and message_kind in ('text','audio')
  and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984'
  and provider_event_at>now()-interval '10 minutes';
 if not found or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only'
  and (channel,account_ref,recipient_ref,sender_ref,department_id)=
      (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) for update;
 if not found then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||t.id::text,0));
 link:=proguard_private.mary_crm_link(i.id,t.id);
 select * into prior from proguard_private.mary_contextual_turns where inbox_id=i.id;
 if found then
  if prior.thread_id<>t.id or
     (prior.evidence_topics is not null and prior.evidence_digest is distinct from proguard_private.mary_evidence_digest(prior.evidence_topics))
     or (prior.crm_link_id is not null and prior.crm_link_id is distinct from link)
     or (prior.crm_query is not null and prior.crm_query<>'unverified'
         and prior.reply is distinct from proguard_private.mary_crm_summary(i.id,t.id,prior.crm_query))
  then return null;end if;
  return prior.reply;
 end if;
 msg:=case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end;
 if msg is null or char_length(msg)>500 then return null;end if;
 decision:=proguard_private.mary_language_plan(msg);
 if decision is not null then
  result:=decision->>'reply';
  sources:=array(select jsonb_array_elements_text(decision->'topics'));
  -- Preserve collected rental dates and durations for single public requests.
  -- Never run this path for an operation or for a compound request.
  if cardinality(sources)=1 and sources[1] in ('jetski','hospedagem_valor','perola_valor')
    and proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(msg)) is null
    and exists(select 1 from proguard_private.mary_public_match(msg) f where f.topic=sources[1]) then
   perform proguard_private.mary_service_turn_v3(i.id,t.id);
   update proguard_private.mary_contextual_turns
    set reply=result,needs_review=(decision->>'review')::boolean,language_guard=true,
      evidence_topics=sources,evidence_digest=proguard_private.mary_evidence_digest(sources)
    where inbox_id=i.id;
   if found then return result;end if;
  end if;
  insert into proguard_private.mary_contextual_turns
   (inbox_id,thread_id,topic,reply,needs_review,event_at,language_guard,evidence_topics,evidence_digest)
  values(i.id,t.id,'owner_support',result,(decision->>'review')::boolean,i.provider_event_at,true,
    sources,proguard_private.mary_evidence_digest(sources));
  return result;
 end if;
 q:=proguard_private.mary_crm_query(msg);
 if q is not null then
  if link is null then
   result:='Não consegui confirmar o vínculo deste WhatsApp com um cadastro individual. Peça à equipe que confira seu cadastro.';
   q:='unverified';
  else
   result:=proguard_private.mary_crm_summary(i.id,t.id,q);
  end if;
  if result is null then return null;end if;
  insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at,crm_link_id,crm_query)
   values(i.id,t.id,'owner_support',result,false,i.provider_event_at,link,q);
  return result;
 end if;

 -- Do not let an older message authorize a write on a newly verified account.
 if link is null and exists(select 1 from proguard_private.mary_customer_links l
    where l.thread_id=t.id and l.state='verified' and l.expires_at>now()) then return null;end if;
 select * into prior from proguard_private.mary_contextual_turns ct
  where ct.thread_id=t.id and ct.event_at<=i.provider_event_at and ct.event_at>i.provider_event_at-interval '15 minutes'
  order by ct.event_at desc,ct.created_at desc limit 1;
 if prior.pending_service is not null and (link is null or prior.crm_link_id is distinct from link)
    and not proguard_private.mary_reset_requested(msg)
    and (proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(msg)) is null
      or prior.pending_service='offer_fuel') then
  result:='Seu vínculo mudou. Envie novamente o pedido completo para conferirmos o cadastro.';
  insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at,crm_query)
   values(i.id,t.id,'owner_support',result,false,i.provider_event_at,'unverified');
  return result;
 end if;
 result:=proguard_private.mary_service_turn_v3(i.id,t.id);
 if result is not null then
  select case when ct.topic='hours' then array['horarios']
              when ct.service_subject is not null then array[ct.service_subject] end
   into sources from proguard_private.mary_contextual_turns ct where ct.inbox_id=i.id;
  if sources is not null then
   update proguard_private.mary_contextual_turns
    set evidence_topics=sources,evidence_digest=proguard_private.mary_evidence_digest(sources)
    where inbox_id=i.id;
  end if;
  update proguard_private.mary_contextual_turns set crm_link_id=link,
   crm_query=case when link is null then 'unverified' end
   where inbox_id=i.id and topic in ('owner_support','launch','ascent','maintenance','fuel');
 end if;
 return result;
end $$;

CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='admin_descent' then 'admin_descent' when d.reason='admin_mode' then 'admin_mode' when d.reason='group_notice' then 'group_notice' when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,
 case when d.reason='admin_descent' then d.draft when d.reason='admin_mode' then note.reply when d.reason='group_notice' then d.draft when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then
  case when ct.topic='greeting' and i.group_ref is null
   and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
       =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
   then proguard_private.mary_greeting(t.id,least(i.provider_event_at,i.received_at),coalesce(au.transcript,i.message_text),ct.reply)
   else ct.reply end when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_contextual_turns ct on ct.inbox_id=i.id and ct.thread_id=t.id and d.reason='contextual_turn'
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join proguard_private.mary_admin_notices note on note.inbox_id=i.id and d.reason='admin_mode'
 left join lateral (select proguard_private.mary_audio_text(i.id) transcript where i.message_kind='audio') au on true
 left join lateral proguard_private.mary_public_match(coalesce(au.transcript,i.message_text)) m on (i.message_kind='text' or au.transcript is not null) and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and d.reason is distinct from 'group_silent'
 and (i.group_ref is null or d.reason in ('group_notice','admin_mode') or (d.reason='verified_staff_command' and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations')) or exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers'))
 and (d.reason is distinct from 'semantic_turn' or (d.draft=proguard_private.mary_semantic_render(i.id,t.id) and (not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') or exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned')))))
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null))
 -- Authorization and live data must still match at queueing and dispatch.
 and (ct.evidence_topics is null or ct.evidence_digest is not distinct from
      proguard_private.mary_evidence_digest(ct.evidence_topics))
 and (ct.topic is null or ct.language_guard or ct.topic not in ('owner_support','launch','ascent','maintenance','fuel')
   or ct.crm_query='unverified'
   or (ct.crm_link_id is not null and ct.crm_link_id=proguard_private.mary_crm_link(i.id,t.id)
       and (ct.crm_query is null or ct.reply=proguard_private.mary_crm_summary(i.id,t.id,ct.crm_query))))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and (d.reason is distinct from 'group_notice' or d.draft is not null)
 and (d.reason is distinct from 'admin_mode' or (note.reply=d.draft and proguard_private.mary_admin_reply_allowed(note.reply)))
 and (d.reason is distinct from 'admin_descent' or d.draft is not null)
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;
