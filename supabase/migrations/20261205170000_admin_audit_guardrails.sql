-- =============================================================================
-- 0013: Audited administrator mutations
-- =============================================================================
-- Admin actions that alter rider suspension or vehicle verification must go
-- through SECURITY DEFINER functions so the hash-chained audit log is complete.
-- Direct API writes by administrators are intentionally removed.

create or replace function public.admin_verify_vehicle(
  p_vehicle_id uuid,
  p_verified boolean
)
returns public.vehicles
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old public.vehicles;
  v_new public.vehicles;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_verified is null then
    raise exception 'INVALID_VERIFICATION_STATE' using errcode = 'check_violation';
  end if;

  select * into v_old
    from public.vehicles
   where id = p_vehicle_id
   for update;
  if not found then
    raise exception 'VEHICLE_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  update public.vehicles
     set is_verified = p_verified
   where id = p_vehicle_id
   returning * into v_new;

  perform public.write_audit_log(
    case when p_verified then 'vehicle.verified' else 'vehicle.verification_revoked' end,
    'vehicles',
    p_vehicle_id::text,
    to_jsonb(v_old),
    to_jsonb(v_new)
  );

  return v_new;
end;
$$;

create or replace function public.admin_suspend_rider(
  p_user_id uuid,
  p_suspended boolean,
  p_reason text default null
)
returns public.profiles
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old public.profiles;
  v_new public.profiles;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_suspended is null then
    raise exception 'INVALID_SUSPENSION_STATE' using errcode = 'check_violation';
  end if;
  if p_suspended and nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'SUSPENSION_REASON_REQUIRED' using errcode = 'check_violation';
  end if;

  select * into v_old
    from public.profiles
   where id = p_user_id
   for update;
  if not found then
    raise exception 'RIDER_NOT_FOUND' using errcode = 'no_data_found';
  end if;
  if v_old.deleted_at is not null and not p_suspended then
    raise exception 'DELETED_ACCOUNT_CANNOT_BE_REACTIVATED' using errcode = 'check_violation';
  end if;

  update public.profiles
     set is_suspended = p_suspended,
         suspended_at = case when p_suspended then now() else null end,
         suspension_reason = case when p_suspended then trim(p_reason) else null end
   where id = p_user_id
   returning * into v_new;

  perform public.write_audit_log(
    case when p_suspended then 'rider.suspended' else 'rider.reactivated' end,
    'profiles',
    p_user_id::text,
    to_jsonb(v_old),
    to_jsonb(v_new)
  );

  return v_new;
end;
$$;

-- Revoke direct administrator writes. SECURITY DEFINER RPCs above and the
-- existing admin RPCs remain able to perform their audited updates.
drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

drop policy if exists vehicles_driver_write on public.vehicles;
create policy vehicles_driver_write on public.vehicles
  for all to authenticated
  using (driver_id = public.current_driver_id())
  with check (driver_id = public.current_driver_id());

drop policy if exists driver_profiles_admin_write on public.driver_profiles;

revoke all on function public.admin_verify_vehicle(uuid, boolean) from public;
revoke all on function public.admin_suspend_rider(uuid, boolean, text) from public;
grant execute on function public.admin_verify_vehicle(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_suspend_rider(uuid, boolean, text) to authenticated, service_role;
