-- Changing an allocated slot requires fresh commercial review. Never release the
-- original booking or move its funds just because a chat requested another time.
begin;
create function proguard_private.mary_reschedule_review(
 p_booking uuid, p_version bigint, p_start timestamptz, p_key uuid
) returns uuid language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype;
begin
 select * into b from proguard_private.bookings where id=p_booking for share;
 if auth.uid() is null or not found or public.can_access_crm(b.department_id) is not true then
  raise exception 'Access denied' using errcode='42501';
 end if;
 if b.version is distinct from p_version or b.status not in ('HELD','PENDING_PAYMENT','CONFIRMED')
    or (b.status<>'CONFIRMED' and b.hold_expires_at<=now())
    or b.service_start<=now() or p_start is null or not isfinite(p_start)
    or p_start<=now() or p_start=b.service_start or p_key is null then
  raise exception 'Invalid reschedule request' using errcode='22023';
 end if;
 return proguard_private.create_mary_staff_task(b.department_id,'Revisar reagendamento de reserva',
   format('Reserva %s, versão %s. Novo início proposto em Fortaleza: %s. Verifique disponibilidade, política, pagamentos e aceite antes de alterar a reserva original.',
   b.id,b.version,to_char(p_start at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI')),null,p_key);
end; $$;
revoke all on function proguard_private.mary_reschedule_review(uuid,bigint,timestamptz,uuid) from public,anon,service_role;
grant execute on function proguard_private.mary_reschedule_review(uuid,bigint,timestamptz,uuid) to authenticated;
create function public.mary_reschedule_review(p_booking uuid,p_version bigint,p_start timestamptz,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$
 select proguard_private.mary_reschedule_review(p_booking,p_version,p_start,p_key);
$$;
revoke all on function public.mary_reschedule_review(uuid,bigint,timestamptz,uuid) from public,anon,service_role;
grant execute on function public.mary_reschedule_review(uuid,bigint,timestamptz,uuid) to authenticated;
commit;
