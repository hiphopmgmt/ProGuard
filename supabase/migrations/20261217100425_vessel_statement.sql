-- Both scopes are mandatory. Never include unrelated accounts of the same owner.
create function proguard_private.vessel_statement(p_vessel uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('today',(now() at time zone 'America/Fortaleza')::date,
    'entries',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',f.id,'description',f.description,'direction',f.direction,
        'amount',f.amount_minor,'due',f.due_date,
        'payments',coalesce((select jsonb_agg(jsonb_build_object(
          'amount',m.amount_minor,'date',m.settlement_date) order by m.settlement_date desc,m.id)
          from public.finance_cash_movements m where m.obligation_id=f.id
            and m.department_id=f.department_id),'[]'::jsonb)
      ) order by f.due_date nulls last,f.id)
      from proguard_private.nautical_finance_links l
      join public.finance_obligations f on f.id=l.obligation_id
      where l.vessel_id=v.id and public.can_access_finance(f.department_id)
    ),'[]'::jsonb))
  from proguard_private.nautical_vessels v
  where v.id=p_vessel and proguard_private.nautical_can_vessel(v.department_id,v.department_ids)
    and public.can_access_finance(v.department_id);
$$;
create function public.vessel_statement(p_vessel uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
  select proguard_private.vessel_statement(p_vessel);
$$;
revoke all on function public.vessel_statement(uuid), proguard_private.vessel_statement(uuid) from public,anon;
grant execute on function public.vessel_statement(uuid), proguard_private.vessel_statement(uuid) to authenticated;
