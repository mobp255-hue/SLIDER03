-- =============================================================================
-- SLIDE service coverage administration and server-enforced geofencing
-- New forward-only migration. Existing migrations are intentionally untouched.
-- =============================================================================

-- Reference data remains readable to authenticated users, but all operational
-- mutations must go through audited administrator RPCs.
drop policy if exists service_areas_admin_write on public.service_areas;
drop policy if exists service_zones_admin_write on public.service_zones;
drop policy if exists services_admin_write on public.services;

create or replace function public.admin_set_service_area_active(
  p_service_area_id uuid,
  p_is_active boolean
)
returns public.service_areas
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old public.service_areas;
  v_new public.service_areas;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_is_active is null then
    raise exception 'INVALID_SERVICE_AREA_STATE' using errcode = 'check_violation';
  end if;

  select * into v_old
    from public.service_areas
   where id = p_service_area_id
   for update;
  if not found then
    raise exception 'SERVICE_AREA_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  update public.service_areas
     set is_active = p_is_active
   where id = p_service_area_id
   returning * into v_new;

  perform public.write_audit_log(
    case when p_is_active then 'service_area.activated' else 'service_area.deactivated' end,
    'service_areas', p_service_area_id::text, to_jsonb(v_old), to_jsonb(v_new)
  );
  return v_new;
end;
$$;

create or replace function public.admin_upsert_service_zone(
  p_zone_id uuid,
  p_service_area_id uuid,
  p_code text,
  p_name text,
  p_centre_lat double precision,
  p_centre_lng double precision,
  p_radius_km numeric,
  p_is_active boolean
)
returns public.service_zones
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old public.service_zones;
  v_new public.service_zones;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_code is null or p_code !~ '^[a-z0-9_]+$' or nullif(trim(p_name), '') is null then
    raise exception 'INVALID_SERVICE_ZONE_NAME' using errcode = 'check_violation';
  end if;
  if p_centre_lat is null or p_centre_lat not between -90 and 90
     or p_centre_lng is null or p_centre_lng not between -180 and 180
     or p_radius_km is null or p_radius_km <= 0
     or p_is_active is null then
    raise exception 'INVALID_SERVICE_ZONE_BOUNDS' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.service_areas where id = p_service_area_id) then
    raise exception 'SERVICE_AREA_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  if p_zone_id is null then
    insert into public.service_zones (
      service_area_id, code, name, centre_lat, centre_lng, radius_km, is_active
    ) values (
      p_service_area_id, p_code, trim(p_name), p_centre_lat, p_centre_lng, p_radius_km, p_is_active
    )
    returning * into v_new;
    perform public.write_audit_log(
      'service_zone.created', 'service_zones', v_new.id::text, null, to_jsonb(v_new)
    );
  else
    select * into v_old
      from public.service_zones
     where id = p_zone_id
     for update;
    if not found then
      raise exception 'SERVICE_ZONE_NOT_FOUND' using errcode = 'no_data_found';
    end if;
    if v_old.service_area_id <> p_service_area_id then
      raise exception 'SERVICE_ZONE_AREA_IMMUTABLE' using errcode = 'check_violation';
    end if;

    update public.service_zones
       set code = p_code,
           name = trim(p_name),
           centre_lat = p_centre_lat,
           centre_lng = p_centre_lng,
           radius_km = p_radius_km,
           is_active = p_is_active
     where id = p_zone_id
     returning * into v_new;
    perform public.write_audit_log(
      'service_zone.updated', 'service_zones', p_zone_id::text, to_jsonb(v_old), to_jsonb(v_new)
    );
  end if;

  return v_new;
end;
$$;

create or replace function public.admin_set_service_active(
  p_service_id uuid,
  p_is_active boolean
)
returns public.services
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old public.services;
  v_new public.services;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_is_active is null then
    raise exception 'INVALID_SERVICE_STATE' using errcode = 'check_violation';
  end if;

  select * into v_old from public.services where id = p_service_id for update;
  if not found then
    raise exception 'SERVICE_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  if p_is_active then
    if not exists (
      select 1 from public.service_areas
      where id = v_old.service_area_id and is_active
    ) then
      raise exception 'SERVICE_AREA_INACTIVE' using errcode = 'no_data_found';
    end if;
    if not exists (
      select 1 from public.service_zones
      where service_area_id = v_old.service_area_id and is_active
    ) then
      raise exception 'NO_ACTIVE_SERVICE_ZONES' using errcode = 'check_violation';
    end if;
    if not exists (
      select 1 from public.pricing_rules
      where service_id = p_service_id
        and effective_from <= now()
        and (effective_to is null or effective_to > now())
    ) then
      raise exception 'NO_ACTIVE_PRICING_RULE' using errcode = 'check_violation';
    end if;
  end if;

  update public.services set is_active = p_is_active
   where id = p_service_id
   returning * into v_new;

  perform public.write_audit_log(
    case when p_is_active then 'service.activated' else 'service.deactivated' end,
    'services', p_service_id::text, to_jsonb(v_old), to_jsonb(v_new)
  );
  return v_new;
end;
$$;

create or replace function public.admin_create_passenger_service(
  p_service_area_id uuid,
  p_code text,
  p_name text,
  p_category text,
  p_base_fare numeric,
  p_per_km_rate numeric default 0,
  p_minimum_fare numeric default 0,
  p_maximum_distance_km numeric default null
)
returns public.services
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_area public.service_areas;
  v_service public.services;
  v_category public.service_category;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;
  if p_code is null or p_code !~ '^[a-z0-9_]+$' or nullif(trim(p_name), '') is null then
    raise exception 'INVALID_SERVICE_NAME' using errcode = 'check_violation';
  end if;
  if p_category not in ('shared', 'solo', 'distance') then
    raise exception 'PASSENGER_SERVICES_ONLY' using errcode = 'check_violation';
  end if;

  v_category := p_category::public.service_category;
  select * into v_area from public.service_areas where id = p_service_area_id for update;
  if not found then
    raise exception 'SERVICE_AREA_NOT_FOUND' using errcode = 'no_data_found';
  end if;
  if not v_area.is_active then
    raise exception 'SERVICE_AREA_INACTIVE' using errcode = 'no_data_found';
  end if;
  if not exists (
    select 1 from public.service_zones
    where service_area_id = p_service_area_id and is_active
  ) then
    raise exception 'NO_ACTIVE_SERVICE_ZONES' using errcode = 'check_violation';
  end if;

  insert into public.services (
    service_area_id, code, name, description, category, max_passengers,
    is_shared, is_active, sort_order
  ) values (
    p_service_area_id, p_code, trim(p_name), 'Passenger ride service',
    v_category, 4, v_category = 'shared', false,
    coalesce((select max(sort_order) + 1 from public.services where service_area_id = p_service_area_id), 1)
  )
  returning * into v_service;

  perform public.admin_upsert_pricing_rule(
    v_service.id, p_base_fare, p_per_km_rate, 0, p_minimum_fare,
    p_maximum_distance_km, now(), 'Created from SLIDE Admin'
  );

  update public.services set is_active = true
   where id = v_service.id
   returning * into v_service;

  perform public.write_audit_log(
    'service.created', 'services', v_service.id::text, null, to_jsonb(v_service)
  );
  return v_service;
end;
$$;

-- A zone is a live booking boundary, not just a map decoration. Both pickup
-- and drop-off must be inside at least one active zone for the selected area.
create or replace function public.is_service_area_point_covered(
  p_service_area_id uuid,
  p_lat double precision,
  p_lng double precision
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(exists (
    select 1
      from public.service_zones z
     where z.service_area_id = p_service_area_id
       and z.is_active
       and 6371.0 * 2.0 * asin(least(1.0::double precision, sqrt(
         power(sin(radians(z.centre_lat - p_lat) / 2.0), 2)
         + cos(radians(p_lat)) * cos(radians(z.centre_lat))
         * power(sin(radians(z.centre_lng - p_lng) / 2.0), 2)
       ))) <= z.radius_km
  ), false);
$$;

create or replace function public.enforce_active_service_coverage()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_area_active boolean;
  v_service_active boolean;
begin
  select is_active into v_area_active
    from public.service_areas
   where id = new.service_area_id;
  if not found or not coalesce(v_area_active, false) then
    raise exception 'SERVICE_AREA_INACTIVE' using errcode = 'no_data_found';
  end if;

  select is_active into v_service_active
    from public.services
   where id = new.service_id
     and service_area_id = new.service_area_id;
  if not found or not coalesce(v_service_active, false) then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  if not exists (
    select 1 from public.service_zones
    where service_area_id = new.service_area_id and is_active
  ) then
    raise exception 'NO_ACTIVE_SERVICE_ZONES'
      using errcode = 'check_violation';
  end if;

  if not public.is_service_area_point_covered(
    new.service_area_id, new.pickup_lat, new.pickup_lng
  ) then
    raise exception 'PICKUP_OUTSIDE_SERVICE_COVERAGE'
      using errcode = 'check_violation';
  end if;

  if not public.is_service_area_point_covered(
    new.service_area_id, new.dropoff_lat, new.dropoff_lng
  ) then
    raise exception 'DROPOFF_OUTSIDE_SERVICE_COVERAGE'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_fare_quotes_service_coverage on public.fare_quotes;
create trigger trg_fare_quotes_service_coverage
  before insert on public.fare_quotes
  for each row execute function public.enforce_active_service_coverage();

drop trigger if exists trg_bookings_service_coverage on public.bookings;
create trigger trg_bookings_service_coverage
  before insert on public.bookings
  for each row execute function public.enforce_active_service_coverage();

create or replace function public.admin_initialize_beitbridge_launch()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $
declare
  v_area public.service_areas;
  v_old_area public.service_areas;
  v_zones_created integer := 0;
  v_services_created integer := 0;
  v_rules_created integer := 0;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  insert into public.currencies (code, name, symbol, decimal_places)
  values
    ('ZAR', 'South African Rand', 'R', 2),
    ('USD', 'United States Dollar', '
revoke all on function public.admin_upsert_service_zone(uuid, uuid, text, text, double precision, double precision, numeric, boolean) from public;
revoke all on function public.admin_set_service_active(uuid, boolean) from public;
revoke all on function public.admin_create_passenger_service(uuid, text, text, text, numeric, numeric, numeric, numeric) from public;
revoke all on function public.is_service_area_point_covered(uuid, double precision, double precision) from public;
revoke all on function public.enforce_active_service_coverage() from public;

grant execute on function public.admin_set_service_area_active(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_initialize_beitbridge_launch() to authenticated, service_role;
grant execute on function public.admin_upsert_service_zone(uuid, uuid, text, text, double precision, double precision, numeric, boolean) to authenticated, service_role;
grant execute on function public.admin_set_service_active(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_create_passenger_service(uuid, text, text, text, numeric, numeric, numeric, numeric) to authenticated, service_role;
, 2),
    ('ZWG', 'Zimbabwe Gold', 'ZiG', 2)
  on conflict (code) do nothing;

  select * into v_old_area
    from public.service_areas
   where code = 'beitbridge'
   for update;

  if not found then
    insert into public.service_areas (
      code, name, city, country_code, currency_code, timezone,
      centre_lat, centre_lng, is_active, launch_date
    ) values (
      'beitbridge', 'Beitbridge', 'Beitbridge', 'ZW', 'ZAR', 'Africa/Harare',
      -22.2167, 30.0000, true, date '2026-12-01'
    )
    returning * into v_area;
    perform public.write_audit_log(
      'service_area.created', 'service_areas', v_area.id::text, null, to_jsonb(v_area)
    );
  else
    update public.service_areas
       set is_active = true
     where id = v_old_area.id
     returning * into v_area;
    if not v_old_area.is_active then
      perform public.write_audit_log(
        'service_area.activated', 'service_areas', v_area.id::text,
        to_jsonb(v_old_area), to_jsonb(v_area)
      );
    end if;
  end if;

  insert into public.service_zones (
    service_area_id, code, name, centre_lat, centre_lng, radius_km, is_active
  )
  select v_area.id, z.code, z.name, z.lat, z.lng, z.radius, true
  from (values
    ('central', 'Beitbridge Central', -22.2167::double precision, 30.0000::double precision, 5.0::numeric),
    ('border', 'Border Post', -22.2085::double precision, 30.0169::double precision, 3.0::numeric),
    ('lutumba', 'Lutumba', -22.1960::double precision, 29.9380::double precision, 8.0::numeric)
  ) as z(code, name, lat, lng, radius)
  on conflict (service_area_id, code) do nothing;
  get diagnostics v_zones_created = row_count;

  insert into public.services (
    service_area_id, code, name, description, category,
    max_passengers, is_shared, is_active, sort_order, icon
  )
  select v_area.id, s.code, s.name, s.description,
         s.category::public.service_category, s.max_passengers,
         s.is_shared, true, s.sort_order, s.icon
  from (values
    ('chipi_shared', 'CHIPI shared local', 'Shared local ride. Fixed price per seat.', 'shared', 4::smallint, true, 1::smallint, 'groups'),
    ('solo_town_border', 'SOLO Town–Border', 'Private ride between town and the border post.', 'solo', 4::smallint, false, 2::smallint, 'flag'),
    ('solo_local', 'SOLO local', 'Private ride within town.', 'solo', 4::smallint, false, 3::smallint, 'directions_car'),
    ('solo_lutumba', 'SOLO Lutumba', 'Private ride to or from Lutumba.', 'solo', 4::smallint, false, 4::smallint, 'place'),
    ('far', 'FAR', 'Distance-based passenger fare: R15 base + R10/km.', 'distance', 4::smallint, false, 5::smallint, 'route')
  ) as s(code, name, description, category, max_passengers, is_shared, sort_order, icon)
  on conflict (service_area_id, code) do nothing;
  get diagnostics v_services_created = row_count;

  insert into public.pricing_rules (
    service_id, currency_code, base_fare, per_km_rate, per_minute_rate,
    minimum_fare, maximum_distance_km, effective_from, notes
  )
  select s.id, v_area.currency_code, p.base_fare, p.per_km_rate, 0,
         p.minimum_fare, p.maximum_distance_km, now() - interval '1 day', p.notes
  from public.services s
  join (values
    ('chipi_shared', 15::numeric, 0::numeric, 15::numeric, null::numeric, 'Initial fixed fare'),
    ('solo_town_border', 25::numeric, 0::numeric, 25::numeric, null::numeric, 'Initial fixed fare'),
    ('solo_local', 40::numeric, 0::numeric, 40::numeric, null::numeric, 'Initial fixed fare'),
    ('solo_lutumba', 120::numeric, 0::numeric, 120::numeric, null::numeric, 'Initial fixed fare'),
    ('far', 15::numeric, 10::numeric, 15::numeric, 100::numeric, 'R15 base + R10/km')
  ) as p(code, base_fare, per_km_rate, minimum_fare, maximum_distance_km, notes)
    on p.code = s.code
  where s.service_area_id = v_area.id
    and not exists (
      select 1 from public.pricing_rules pr
      where pr.service_id = s.id and pr.effective_to is null
    );
  get diagnostics v_rules_created = row_count;

  insert into public.commission_settings (
    service_area_id, percentage, driver_full_share_until, effective_from, notes
  )
  select v_area.id, 0.00, date '2027-06-01', timestamptz '2026-12-01 00:00:00+02',
         'Initial policy: 0% commission, drivers keep 100% for six months.'
  where not exists (
    select 1 from public.commission_settings where service_area_id = v_area.id
  );

  insert into public.platform_settings (key, value, description) values
    ('dispatch_mode', '"auto_nearest"'::jsonb, 'auto_nearest or broadcast'),
    ('dispatch_radius_km', '10'::jsonb, 'Maximum pickup distance for dispatch'),
    ('dispatch_accept_timeout_seconds', '30'::jsonb, 'Offer acceptance window'),
    ('dispatch_max_offers', '5'::jsonb, 'Offers sent per broadcast'),
    ('fare_quote_ttl_seconds', '300'::jsonb, 'Fare quote lifetime'),
    ('commission_max_percent', '5'::jsonb, 'Hard cap on platform commission'),
    ('platform_launch_date', '"2026-12-01"'::jsonb, 'Official launch date')
  on conflict (key) do nothing;

  perform public.write_audit_log(
    'beitbridge.launch_initialized', 'service_areas', v_area.id::text, null,
    jsonb_build_object(
      'area', v_area.code,
      'zones_created', v_zones_created,
      'services_created', v_services_created,
      'pricing_rules_created', v_rules_created
    )
  );

  return jsonb_build_object(
    'service_area', v_area.name,
    'zones_created', v_zones_created,
    'services_created', v_services_created,
    'pricing_rules_created', v_rules_created,
    'active_services', (
      select count(*) from public.services
      where service_area_id = v_area.id and is_active
    )
  );
end;
$;

revoke all on function public.admin_initialize_beitbridge_launch() from public;
revoke all on function public.admin_set_service_area_active(uuid, boolean) from public;
revoke all on function public.admin_upsert_service_zone(uuid, uuid, text, text, double precision, double precision, numeric, boolean) from public;
revoke all on function public.admin_set_service_active(uuid, boolean) from public;
revoke all on function public.admin_create_passenger_service(uuid, text, text, text, numeric, numeric, numeric, numeric) from public;
revoke all on function public.is_service_area_point_covered(uuid, double precision, double precision) from public;
revoke all on function public.enforce_active_service_coverage() from public;

grant execute on function public.admin_set_service_area_active(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_upsert_service_zone(uuid, uuid, text, text, double precision, double precision, numeric, boolean) to authenticated, service_role;
grant execute on function public.admin_set_service_active(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_create_passenger_service(uuid, text, text, text, numeric, numeric, numeric, numeric) to authenticated, service_role;
