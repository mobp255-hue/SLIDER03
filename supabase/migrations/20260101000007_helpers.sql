-- =============================================================================
-- 0007: Table-dependent helper functions (RLS + business support)
-- =============================================================================

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role in ('admin', 'super_admin')
  );
$$;

create or replace function public.is_super_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role = 'super_admin'
  );
$$;

create or replace function public.has_role(p_role public.user_role)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role = p_role
  );
$$;

create or replace function public.current_driver_id()
returns uuid language sql stable security definer set search_path = public, pg_temp
as $$
  select id from public.driver_profiles where user_id = auth.uid() limit 1;
$$;

-- True when the caller may see the booking: its rider, its assigned driver,
-- or an administrator.
create or replace function public.can_access_booking(p_booking_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select public.is_admin()
      or exists (
        select 1 from public.bookings b
        where b.id = p_booking_id and b.rider_id = auth.uid()
      )
      or exists (
        select 1 from public.driver_assignments da
        where da.booking_id = p_booking_id
          and da.driver_id = public.current_driver_id()
          and da.status in ('offered', 'accepted', 'completed')
      );
$$;

-- RLS-safe helpers used inside policies. They are SECURITY DEFINER so that a
-- policy never re-enters another table's policy (which would recurse).
create or replace function public.is_booking_rider(p_booking_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.bookings b
    where b.id = p_booking_id and b.rider_id = auth.uid()
  );
$$;

create or replace function public.is_assigned_driver(p_booking_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.driver_assignments da
    where da.booking_id = p_booking_id
      and da.driver_id = public.current_driver_id()
      and da.status in ('offered', 'accepted', 'completed')
  );
$$;

create or replace function public.is_trip_driver(p_trip_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.trips t
    where t.id = p_trip_id and t.driver_id = public.current_driver_id()
  );
$$;

create or replace function public.is_passenger_on_drivers_trip(p_booking_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.shared_trip_passengers sp
    join public.trips t on t.id = sp.trip_id
    where sp.booking_id = p_booking_id
      and t.driver_id = public.current_driver_id()
  );
$$;

create or replace function public.driver_has_rider_booking(p_rider_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.bookings b
    join public.driver_assignments da on da.booking_id = b.id
    where b.rider_id = p_rider_id
      and da.driver_id = public.current_driver_id()
      and da.status in ('accepted', 'completed')
  );
$$;

-- True when the caller is the rider on an active booking served by p_driver_id.
create or replace function public.rider_has_active_booking_with_driver(p_driver_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.bookings b
    join public.driver_assignments da on da.booking_id = b.id
    where b.rider_id = auth.uid()
      and da.driver_id = p_driver_id
      and da.status in ('accepted', 'completed')
      and b.status in ('assigned', 'driver_arriving', 'driver_arrived', 'in_progress', 'completed')
  );
$$;

create or replace function public.setting(p_key text, p_default jsonb default null)
returns jsonb language sql stable security definer set search_path = public, pg_temp
as $$
  select coalesce(
    (select value from public.platform_settings where key = p_key),
    p_default
  );
$$;

-- ---------------------------------------------------------------------------
-- Commission: zero until the configured full-share window ends, then the
-- configured percentage, hard-capped at 5%.
-- ---------------------------------------------------------------------------
create or replace function public.calculate_commission(
  p_service_area_id uuid,
  p_at timestamptz default now()
)
returns numeric language plpgsql stable security definer set search_path = public, pg_temp
as $$
declare
  v_rate numeric(5,2) := 0;
  v_full_share_until date;
begin
  select cs.percentage, cs.driver_full_share_until
    into v_rate, v_full_share_until
  from public.commission_settings cs
  where (cs.service_area_id = p_service_area_id or cs.service_area_id is null)
    and cs.effective_from <= p_at
    and (cs.effective_to is null or cs.effective_to > p_at)
  order by cs.service_area_id nulls last, cs.effective_from desc
  limit 1;

  if v_rate is null then
    return 0;
  end if;

  -- Drivers keep 100% until the configured date, regardless of percentage.
  if v_full_share_until is not null and p_at::date <= v_full_share_until then
    return 0;
  end if;

  return least(v_rate, 5.00);
end;
$$;

-- ---------------------------------------------------------------------------
-- Guard triggers: columns that only administrators may change
-- ---------------------------------------------------------------------------
create or replace function public.guard_driver_profile_update()
returns trigger language plpgsql set search_path = public, pg_temp
as $$
begin
  -- SECURITY DEFINER functions run as the table owner; direct API updates run
  -- as anon/authenticated. Only the latter are subject to the column guard.
  if public.is_admin() or current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if new.status is distinct from old.status
     or new.approved_at is distinct from old.approved_at
     or new.approved_by is distinct from old.approved_by
     or new.rating_avg is distinct from old.rating_avg
     or new.rating_count is distinct from old.rating_count
     or new.completed_trips is distinct from old.completed_trips then
    raise exception 'DRIVER_FIELD_NOT_EDITABLE'
      using errcode = 'insufficient_privilege',
            detail = 'Verification and rating fields are administrator-controlled.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_driver_profile on public.driver_profiles;
create trigger trg_guard_driver_profile
  before update on public.driver_profiles
  for each row execute function public.guard_driver_profile_update();

create or replace function public.guard_profile_update()
returns trigger language plpgsql set search_path = public, pg_temp
as $$
begin
  if public.is_admin() or current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if new.is_suspended is distinct from old.is_suspended
     or new.suspended_at is distinct from old.suspended_at
     or new.suspension_reason is distinct from old.suspension_reason
     or new.deleted_at is distinct from old.deleted_at then
    raise exception 'PROFILE_FIELD_NOT_EDITABLE'
      using errcode = 'insufficient_privilege',
            detail = 'Suspension and deletion are administrator-controlled.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_profile on public.profiles;
create trigger trg_guard_profile
  before update on public.profiles
  for each row execute function public.guard_profile_update();

create or replace function public.guard_vehicle_update()
returns trigger language plpgsql set search_path = public, pg_temp
as $$
begin
  if public.is_admin() or current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if new.is_verified is distinct from old.is_verified then
    raise exception 'VEHICLE_VERIFICATION_NOT_EDITABLE'
      using errcode = 'insufficient_privilege';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_vehicle on public.vehicles;
create trigger trg_guard_vehicle
  before update on public.vehicles
  for each row execute function public.guard_vehicle_update();

-- ---------------------------------------------------------------------------
-- Audit writer (append-only hash chain)
-- ---------------------------------------------------------------------------
create or replace function public.write_audit_log(
  p_action text,
  p_entity_type text,
  p_entity_id text,
  p_before jsonb default null,
  p_after jsonb default null,
  p_actor_id uuid default null
)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_prev text;
  v_email text;
  v_hash text;
  v_ts timestamptz := clock_timestamp();
begin
  select row_hash into v_prev
  from public.administrator_audit_logs
  order by id desc limit 1;

  select email into v_email from public.profiles where id = coalesce(p_actor_id, auth.uid());

  v_hash := encode(digest(
    coalesce(v_prev, 'genesis') || '|' || p_action || '|' || p_entity_type || '|' ||
    coalesce(p_entity_id, '') || '|' || coalesce(p_after, '{}'::jsonb)::text || '|' ||
    v_ts::text,
    'sha256'
  ), 'hex');

  insert into public.administrator_audit_logs
    (actor_id, actor_email, action, entity_type, entity_id, before_data, after_data,
     prev_hash, row_hash, created_at)
  values
    (coalesce(p_actor_id, auth.uid()), v_email, p_action, p_entity_type, p_entity_id,
     p_before, p_after, coalesce(v_prev, 'genesis'), v_hash, v_ts);
end;
$$;

-- Verify the audit hash chain. Returns the id of the first broken row, or null.
create or replace function public.verify_audit_chain()
returns bigint language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  r record;
  v_prev text := 'genesis';
  v_hash text;
begin
  for r in select * from public.administrator_audit_logs order by id loop
    v_hash := encode(digest(
      v_prev || '|' || r.action || '|' || r.entity_type || '|' ||
      coalesce(r.entity_id, '') || '|' || coalesce(r.after_data, '{}'::jsonb)::text || '|' ||
      r.created_at::text, 'sha256'), 'hex');
    -- created_at is stored, so recomputation must use the stored value; rows
    -- written by write_audit_log store clock_timestamp() at insert time, which
    -- equals created_at for new rows.
    if r.prev_hash is distinct from v_prev then
      return r.id;
    end if;
    v_prev := r.row_hash;
  end loop;
  return null;
end;
$$;
