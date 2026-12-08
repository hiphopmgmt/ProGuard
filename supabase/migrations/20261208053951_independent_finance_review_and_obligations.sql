
-- Approved obligations are separate from drafts and are never proof of payment.
alter table public.finance_drafts drop constraint finance_drafts_status_check;
alter table public.finance_drafts add constraint finance_drafts_status_check check(status in ('draft','review_required','rejected','approved'));
alter table public.finance_drafts add column reviewed_by uuid,add column reviewed_at timestamptz,add column review_reason text check(char_length(review_reason)<=1000);
create table public.finance_obligations(
 id uuid primary key default gen_random_uuid(), draft_id uuid not null unique references public.finance_drafts(id),
 department_id uuid not null references public.departments(id),
 direction text not null check(direction in ('payable','receivable')), amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 currency text not null check(currency='BRL'), description text not null check(char_length(trim(description)) between 1 and 500),due_date date,
 approved_by uuid not null,created_at timestamptz not null default now()
);
create index finance_obligations_dept_due_idx on public.finance_obligations(department_id,due_date);
alter table public.finance_obligations enable row level security;
revoke all on public.finance_obligations from public,anon,authenticated;
grant select on public.finance_obligations to authenticated;
create policy obligations_read on public.finance_obligations for select to authenticated using(public.can_access_finance(department_id));
create trigger finance_obligations_audit after insert on public.finance_obligations for each row execute function proguard_private.erp_record_audit();
create trigger finance_drafts_review_audit after update on public.finance_drafts for each row execute function proguard_private.erp_record_audit();
create function proguard_private.review_finance_draft(p_id uuid,p_decision text,p_reason text) returns jsonb language plpgsql security definer set search_path='' as $$
declare d public.finance_drafts%rowtype; o public.finance_obligations%rowtype; a uuid:=auth.uid();
begin
 if a is null or p_decision not in ('approved','rejected') or p_reason is null or char_length(trim(p_reason)) not between 1 and 1000 then raise exception 'Invalid review' using errcode='22023';end if;
 select * into d from public.finance_drafts where id=p_id for update;
 if not found or not public.can_access_finance(d.department_id) or d.created_by=a then raise exception 'Independent finance review required' using errcode='42501';end if;
 if d.status in ('approved','rejected') then
  if d.status<>p_decision or d.reviewed_by<>a then raise exception 'Review conflict' using errcode='23505';end if;
  select * into o from public.finance_obligations where draft_id=d.id;
  return jsonb_build_object('draft_id',d.id,'status',d.status,'obligation_id',o.id);
 end if;
 update public.finance_drafts set status=p_decision,reviewed_by=a,reviewed_at=now(),review_reason=trim(p_reason) where id=d.id;
 if p_decision='approved' then
  insert into public.finance_obligations(draft_id,department_id,direction,amount_minor,currency,description,due_date,approved_by) values(d.id,d.department_id,d.direction,d.amount_minor,d.currency,d.description,d.due_date,a) returning * into o;
  insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(o.id::text||':created',o.id,'finance.obligation_created',jsonb_build_object('obligation_id',o.id,'draft_id',d.id));
 end if;
 return jsonb_build_object('draft_id',d.id,'status',p_decision,'obligation_id',o.id);
end; $$;
revoke all on function proguard_private.review_finance_draft(uuid,text,text) from public,anon,authenticated;
grant execute on function proguard_private.review_finance_draft(uuid,text,text) to authenticated;
create function public.review_finance_draft(p_id uuid,p_decision text,p_reason text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.review_finance_draft(p_id,p_decision,p_reason); $$;
revoke all on function public.review_finance_draft(uuid,text,text) from public,anon,authenticated;
grant execute on function public.review_finance_draft(uuid,text,text) to authenticated;
