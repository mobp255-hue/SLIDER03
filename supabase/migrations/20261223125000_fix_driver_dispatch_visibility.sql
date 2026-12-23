-- Restore driver availability on login/online and expose offered booking details
-- only to the driver who has the active offer.

create or replace function public.set_driver_online(p_online boolean)
returns public.driver_profiles
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_driver public.driver_profiles;
begin
  select * into v_driver
  from public.driver_profiles
  where user_id = auth.uid()
  for update;

  if not found then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'no_data_found';
  end if;

  if p_online and v_driver.status <> 'approved' then
    raise exception 'DRIVER_NOT_APPROVED' using errcode = 'insufficient_privilege';
  end if;

  update public.driver_profiles
     set is_online = p_online,
         -- Going online must recover availability left false by an earlier
         -- session, unless this driver still owns an accepted assignment.
         is_available = case
           when not p_online then false
           else not exists (
             select 1
             from public.driver_assignments da
             where da.driver_id = v_driver.id
               and da.status = 'accepted'
           )
         end,
         last_online_at = case when p_online then now() else last_online_at end
   where id = v_driver.id
   returning * into v_driver;

  return v_driver;
end;
$$;

-- Repair already-online profiles stranded by the old set_driver_online logic.
update public.driver_profiles dp
   set is_available = true
 where dp.is_online
   and dp.status = 'approved'
   and not exists (
     select 1 from public.driver_assignments da
     where da.driver_id = dp.id and da.status = 'accepted'
   );

-- v_booking_detail is security-invoker. Without this narrowly-scoped policy,
-- an offered driver can read the assignment row but cannot read its booking
-- through the view because the booking is not assigned until acceptance.
drop policy if exists bookings_select_offered_driver on public.bookings;
create policy bookings_select_offered_driver
  on public.bookings
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.driver_assignments da
      where da.booking_id = bookings.id
        and da.driver_id = public.current_driver_id()
        and da.status = 'offered'
        and (da.expires_at is null or da.expires_at > now())
    )
  );
