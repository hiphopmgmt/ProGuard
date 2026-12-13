alter table public.mary_knowledge drop constraint mary_knowledge_check, add constraint mary_knowledge_check check (status='draft' or (reviewed_by is not null and reviewed_at is not null));
create or replace function proguard_private.review_mary_knowledge(p_id uuid,p_decision text)
returns text language plpgsql security definer set search_path to '' as $$
declare k public.mary_knowledge%rowtype; a uuid:=auth.uid();
begin
 if a is null or p_decision is null or p_decision not in ('published','retired') then raise exception 'Invalid review' using errcode='22023'; end if;
 select * into k from public.mary_knowledge where id=p_id for update;
 if not found or not public.can_review_mary(k.department_id,'answer_review') then raise exception 'Review permission required' using errcode='42501'; end if;
 if k.created_by=a and not exists(select 1 from public.memberships m where m.user_id=a and m.active and m.role='admin') then raise exception 'Independent review required' using errcode='42501'; end if;
 if k.status=p_decision then return k.status; end if;
 if k.status='retired' or (k.status='draft' and p_decision='retired') then raise exception 'Invalid knowledge transition' using errcode='23514'; end if;
 update public.mary_knowledge set status=p_decision,reviewed_by=a,reviewed_at=now() where id=k.id;
 return p_decision;
end; $$;
