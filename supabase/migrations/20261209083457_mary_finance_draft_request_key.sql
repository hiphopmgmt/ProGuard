alter table public.finance_drafts add column mary_request_key text;
create unique index finance_drafts_mary_request_key on public.finance_drafts(created_by,mary_request_key) where mary_request_key is not null;
grant insert(mary_request_key),select(mary_request_key) on public.finance_drafts to authenticated;