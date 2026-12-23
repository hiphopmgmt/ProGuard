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
 -- A later inbound correction can already be queued behind this worker.
 -- Never interpret a constrained request as an unrestricted job.
 if proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(msg))
      in ('fuel','maintenance','launch','ascent') or prior.pending_service is not null then
  if exists(select 1 from proguard_private.channel_inbox newer
     where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref,newer.department_id)
       =(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
     and newer.group_ref is null and newer.provider_event_at>i.provider_event_at)
    or proguard_private.mary_public_question_normalize(msg) ~
      '\m(cancelar|cancela|cancele|corrigir|corrige|trocar|alterar|adiar|remarcar|aguarde|espera|exceto|somente|apenas|ate|depois de (hoje|[0-9]+)|antes de|desde que|no maximo|meio tanque|metade|litros?|comum|aditivada|premium|arrais|motonauta|habilitacao)\M'
    or msg ~* '(r\s*\$|[0-9]+\s*%|[0-9]+\s*l\M)' then
   result:='Preciso que a equipe confira os detalhes. Não registrei nem alterei pedidos com esta mensagem.';
   insert into proguard_private.mary_contextual_turns
    (inbox_id,thread_id,topic,reply,needs_review,event_at,crm_link_id,crm_query)
   values(i.id,t.id,'owner_support',result,true,i.provider_event_at,link,case when link is null then 'unverified' end);
   return result;
  end if;
 end if;
 if proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(msg))='licensing'
    and proguard_private.mary_public_question_normalize(msg) ~ '\m(arrais|motonauta)\M' then
  result:='A equipe precisa verificar as condições do curso e a documentação. Nenhuma inscrição foi feita.';
  insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at)
   values(i.id,t.id,'licensing',result,true,i.provider_event_at);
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
