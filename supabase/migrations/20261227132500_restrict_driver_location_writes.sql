-- Driver locations are sensitive. Preserve the existing authenticated RPC
-- contract and serialize location publication with presence changes. No data
-- is removed and existing booking/acceptance RPCs are unchanged.
create or replace function public.update_driver_location(
  p_lat double precision,
  p_lng double precision,
  p_heading double precision default null,
  p_speed_kph double precision default null,
  p_accuracy_m double precision default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_driver public.driver_profiles;
begin
  select dp.* into v_driver
  from public.driver_profiles dp
  where dp.user_id = auth.uid()
  for update;

  if not found then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if v_driver.status <> 'approved' or not v_driver.is_online then
    raise exception 'DRIVER_NOT_ONLINE_OR_LOCATION_STALE' using errcode = 'insufficient_privilege';
  end if;
  if p_lat is null or p_lng is null
     or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'INVALID_COORDINATES' using errcode = 'check_violation';
  end if;

  insert into public.driver_locations (driver_id, lat, lng, heading, speed_kph, accuracy_m, recorded_at)
  values (v_driver.id, p_lat, p_lng, p_heading, p_speed_kph, p_accuracy_m, now());
end;
$$;

-- A direct REST insert would otherwise bypass both the presence guard and
-- the trusted server timestamp. The SECURITY DEFINER RPC and service role
-- maintenance paths continue working; selects remain covered by existing RLS.
drop policy if exists driver_locations_insert_self on public.driver_locations;
revoke insert on public.driver_locations from public, anon, authenticated;
