-- =============================================================================
-- 0009: Fare quoting, booking creation, dispatch, atomic assignment
-- =============================================================================

create or replace function public.is_service_role()
returns boolean language plpgsql stable
as $$
declare
  v text := coalesce(current_setting('request.jwt.claim.role', true), '');
begin
  if v = '' then
    begin
      v := coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb ->> 'role';
    exception when others then
      v := '';
    end;
  end if;
  return coalesce(v, '') = 'service_role';
end;
$$;

-- ---------------------------------------------------------------------------
-- Quote a fare. All inputs that affect money are derived server-side; the
-- client only supplies coordinates and the chosen service.
-- ---------------------------------------------------------------------------
create or replace function public.quote_fare(
  p_service_id uuid,
  p_pickup_lat double precision,
  p_pickup_lng double precision,
  p_dropoff_lat double precision,
  p_dropoff_lng double precision,
  p_pickup_address text default null,
  p_dropoff_address text default null
)
returns public.fare_quotes
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_service public.services;
  v_area public.service_areas;
  v_rule public.pricing_rules;
  v_distance numeric(8,2);
  v_duration numeric(8,2);
  v_base numeric(14,2);
  v_dist_fare numeric(14,2);
  v_time_fare numeric(14,2);
  v_total numeric(14,2);
  v_ttl integer;
  v_quote public.fare_quotes;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found or not v_service.is_active then
    raise exception 'SERVICE_UNAVAILABLE' using errcode = 'no_data_found';
  end if;

  select * into v_area from public.service_areas where id = v_service.service_area_id;
  if not found or not v_area.is_active then
    raise exception 'SERVICE_AREA_INACTIVE' using errcode = 'no_data_found';
  end if;

  select * into v_rule
  from public.pricing_rules
  where service_id = p_service_id
    and currency_code = v_area.currency_code
    and effective_from <= now()
    and (effective_to is null or effective_to > now())
  order by effective_from desc
  limit 1;

  if not found then
    raise exception 'NO_ACTIVE_PRICING_RULE' using errcode = 'no_data_found';
  end if;

  v_distance := public.road_distance_km(p_pickup_lat, p_pickup_lng, p_dropoff_lat, p_dropoff_lng);

  if v_rule.maximum_distance_km is not null and v_distance > v_rule.maximum_distance_km then
    raise exception 'DISTANCE_EXCEEDS_LIMIT'
      using errcode = 'check_violation',
            detail = format('distance %s km exceeds maximum %s km', v_distance, v_rule.maximum_distance_km);
  end if;

  -- 25 km/h average urban speed until a Directions provider supplies ETAs.
  v_duration := round((v_distance / 25.0 * 60)::numeric, 2);

  v_base := public.round_money(v_rule.base_fare);
  v_dist_fare := public.round_money(v_distance * v_rule.per_km_rate);
  v_time_fare := public.round_money(v_duration * v_rule.per_minute_rate);
  v_total := greatest(
    public.round_money(v_base + v_dist_fare + v_time_fare),
    v_rule.minimum_fare
  );

  v_ttl := coalesce((public.setting('fare_quote_ttl_seconds', '300'::jsonb) #>> '{}')::integer, 300);

  insert into public.fare_quotes (
    rider_id, service_id, service_area_id, pricing_rule_id,
    pickup_lat, pickup_lng, pickup_address,
    dropoff_lat, dropoff_lng, dropoff_address,
    distance_km, duration_min, base_fare, distance_fare, time_fare, total_fare,
    currency_code, pricing_snapshot, expires_at
  ) values (
    v_uid, v_service.id, v_area.id, v_rule.id,
    p_pickup_lat, p_pickup_lng, p_pickup_address,
    p_dropoff_lat, p_dropoff_lng, p_dropoff_address,
    v_distance, v_duration, v_base, v_dist_fare, v_time_fare, v_total,
    v_rule.currency_code,
    jsonb_build_object(
      'rule_id', v_rule.id,
      'base_fare', v_rule.base_fare,
      'per_km_rate', v_rule.per_km_rate,
      'per_minute_rate', v_rule.per_minute_rate,
      'minimum_fare', v_rule.minimum_fare,
      'maximum_distance_km', v_rule.maximum_distance_km,
      'currency', v_rule.currency_code,
      'road_factor', 1.25,
      'calculated_at', now()
    ),
    now() + make_interval(secs => v_ttl)
  )
  returning * into v_quote;

  return v_quote;
end;
$$;

-- ---------------------------------------------------------------------------
-- Internal: pick eligible drivers and create offers
-- ---------------------------------------------------------------------------
create or replace function public._eligible_drivers(
  p_booking public.bookings,
  p_radius_km numeric,
  p_limit integer
)
returns table (driver_id uuid, distance_km numeric)
language sql stable security definer set search_path = public, pg_temp
as $$
  select dp.id,
         public.road_distance_km(l.lat, l.lng, p_booking.pickup_lat, p_booking.pickup_lng) as distance_km
  from public.driver_profiles dp
  join public.driver_latest_locations l on l.driver_id = dp.id
  where dp.status = 'approved'
    and dp.is_online
    and dp.is_available
    and dp.service_area_id = p_booking.service_area_id
    and l.recorded_at > now() - interval '5 minutes'
    and public.road_distance_km(l.lat, l.lng, p_booking.pickup_lat, p_booking.pickup_lng) <= p_radius_km
    and exists (
      select 1 from public.vehicles v
      where v.driver_id = dp.id and v.is_active and v.is_verified
    )
    and not exists (
      select 1 from public.driver_assignments da
      where da.driver_id = dp.id and da.status in ('offered', 'accepted')
    )
    and not exists (
      select 1 from public.driver_assignments dx
      where dx.booking_id = p_booking.id
        and dx.driver_id = dp.id
        and dx.status in ('rejected', 'timed_out', 'cancelled')
    )
  order by distance_km asc
  limit p_limit;
$$;

-- ---------------------------------------------------------------------------
-- Dispatch a booking. Safe to call repeatedly: it expires stale offers and
-- only acts on bookings that are still searching.
-- ---------------------------------------------------------------------------
create or replace function public.dispatch_booking(p_booking_id uuid)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_booking public.bookings;
  v_mode public.dispatch_mode;
  v_radius numeric;
  v_timeout integer;
  v_offer_count integer;
  v_driver record;
  v_offered integer := 0;
begin
  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  if not (public.is_admin() or public.is_service_role() or v_booking.rider_id = auth.uid()) then
    raise exception 'NOT_AUTHORISED' using errcode = 'insufficient_privilege';
  end if;

  if v_booking.status not in ('requested', 'searching') then
    return v_booking;
  end if;

  update public.driver_assignments
     set status = 'timed_out', responded_at = now()
   where booking_id = p_booking_id
     and status = 'offered'
     and expires_at is not null
     and expires_at < now();

  v_mode := v_booking.dispatch_mode;
  if v_mode = 'manual' then
    return v_booking;
  end if;

  v_radius := coalesce((public.setting('dispatch_radius_km', '10'::jsonb) #>> '{}')::numeric, 10);
  v_timeout := coalesce((public.setting('dispatch_accept_timeout_seconds', '30'::jsonb) #>> '{}')::integer, 30);
  v_offer_count := case when v_mode = 'broadcast' then 5 else 1 end;

  for v_driver in
    select * from public._eligible_drivers(v_booking, v_radius, v_offer_count)
  loop
    insert into public.driver_assignments
      (booking_id, driver_id, status, distance_to_pickup_km, offered_at, expires_at)
    values
      (p_booking_id, v_driver.driver_id, 'offered', v_driver.distance_km, now(),
       now() + make_interval(secs => v_timeout));
    v_offered := v_offered + 1;
  end loop;

  if v_offered = 0 then
    update public.bookings
       set status = 'no_drivers'
     where id = p_booking_id
     returning * into v_booking;

    insert into public.booking_events (booking_id, event_type, actor_role, payload)
    values (p_booking_id, 'no_drivers_available', 'system',
            jsonb_build_object('mode', v_mode, 'radius_km', v_radius));
  else
    update public.bookings set status = 'searching' where id = p_booking_id
      returning * into v_booking;

    insert into public.booking_events (booking_id, event_type, actor_role, payload)
    values (p_booking_id, 'driver_offers_sent', 'system',
            jsonb_build_object('mode', v_mode, 'offers', v_offered, 'timeout_seconds', v_timeout));
  end if;

  return v_booking;
end;
$$;

-- ---------------------------------------------------------------------------
-- Create a booking from an unconsumed quote. The fare is copied from the quote
-- and can never be supplied by the client.
-- ---------------------------------------------------------------------------
create or replace function public.create_booking(
  p_quote_id uuid,
  p_payment_method text default 'cash',
  p_passenger_count integer default 1
)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_quote public.fare_quotes;
  v_service public.services;
  v_area public.service_areas;
  v_mode public.dispatch_mode;
  v_booking public.bookings;
  v_ref text;
  v_attempt integer := 0;
  v_method public.payment_method;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_quote from public.fare_quotes where id = p_quote_id for update;
  if not found then
    raise exception 'QUOTE_NOT_FOUND' using errcode = 'no_data_found';
  end if;
  if v_quote.rider_id <> v_uid then
    raise exception 'QUOTE_NOT_OWNED' using errcode = 'insufficient_privilege';
  end if;
  if v_quote.consumed_at is not null then
    raise exception 'QUOTE_ALREADY_USED' using errcode = 'unique_violation';
  end if;
  if v_quote.expires_at < now() then
    raise exception 'QUOTE_EXPIRED' using errcode = 'check_violation';
  end if;

  select * into v_service from public.services where id = v_quote.service_id;
  select * into v_area from public.service_areas where id = v_quote.service_area_id;

  if p_passenger_count < 1 or p_passenger_count > v_service.max_passengers then
    raise exception 'INVALID_PASSENGER_COUNT'
      using errcode = 'check_violation',
            detail = format('service allows 1..%s passengers', v_service.max_passengers);
  end if;

  v_method := p_payment_method::public.payment_method;

  v_mode := coalesce(
    (public.setting('dispatch_mode', '"auto_nearest"'::jsonb) #>> '{}')::public.dispatch_mode,
    'auto_nearest'
  );

  loop
    v_attempt := v_attempt + 1;
    v_ref := 'SLD-' || upper(substr(encode(gen_random_bytes(5), 'hex'), 1, 8));
    begin
      insert into public.bookings (
        reference, rider_id, service_area_id, service_id, quote_id, pricing_rule_id,
        status, dispatch_mode, payment_method, currency_code, fare_total, distance_km,
        pickup_lat, pickup_lng, pickup_address, dropoff_lat, dropoff_lng, dropoff_address,
        passenger_count, is_shared, requested_at
      ) values (
        v_ref, v_uid, v_quote.service_area_id, v_quote.service_id, v_quote.id, v_quote.pricing_rule_id,
        'requested', v_mode, v_method, v_quote.currency_code, v_quote.total_fare, v_quote.distance_km,
        v_quote.pickup_lat, v_quote.pickup_lng, v_quote.pickup_address,
        v_quote.dropoff_lat, v_quote.dropoff_lng, v_quote.dropoff_address,
        p_passenger_count, v_service.is_shared, now()
      )
      returning * into v_booking;
      exit;
    exception when unique_violation then
      if v_attempt >= 5 then raise; end if;
    end;
  end loop;

  update public.fare_quotes set consumed_at = now() where id = p_quote_id;

  insert into public.booking_events (booking_id, event_type, actor_id, actor_role, payload)
  values (v_booking.id, 'booking_created', v_uid, 'rider',
          jsonb_build_object('fare_total', v_booking.fare_total,
                             'currency', v_booking.currency_code,
                             'payment_method', v_method));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_uid, 'booking_created', 'Booking confirmed',
          format('Your %s ride is confirmed for %s %s.', v_service.name, v_booking.currency_code, v_booking.fare_total),
          jsonb_build_object('booking_id', v_booking.id, 'reference', v_booking.reference));

  v_booking := public.dispatch_booking(v_booking.id);
  return v_booking;
end;
$$;

-- ---------------------------------------------------------------------------
-- Driver accepts a booking. The booking row lock serialises concurrent
-- accepts; the partial unique index is the second line of defence.
-- ---------------------------------------------------------------------------
create or replace function public.accept_booking(p_booking_id uuid)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
  v_driver public.driver_profiles;
  v_booking public.bookings;
  v_assignment public.driver_assignments;
  v_has_offer boolean;
begin
  if v_driver_id is null then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_driver from public.driver_profiles where id = v_driver_id;
  if v_driver.status <> 'approved' then
    raise exception 'DRIVER_NOT_APPROVED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  if v_booking.status not in ('requested', 'searching') then
    raise exception 'BOOKING_ALREADY_ASSIGNED' using errcode = 'unique_violation';
  end if;

  if v_booking.service_area_id <> v_driver.service_area_id then
    raise exception 'DRIVER_OUTSIDE_SERVICE_AREA' using errcode = 'check_violation';
  end if;

  select * into v_assignment
  from public.driver_assignments
  where booking_id = p_booking_id and driver_id = v_driver_id
    and status = 'offered'
  order by offered_at desc
  limit 1;

  v_has_offer := found;

  if not v_has_offer and v_booking.dispatch_mode <> 'broadcast' then
    raise exception 'NO_OFFER_FOR_DRIVER' using errcode = 'insufficient_privilege';
  end if;

  if v_has_offer then
    update public.driver_assignments
       set status = 'accepted', responded_at = now()
     where id = v_assignment.id
     returning * into v_assignment;
  else
    insert into public.driver_assignments
      (booking_id, driver_id, status, offered_at, responded_at)
    values (p_booking_id, v_driver_id, 'accepted', now(), now())
    returning * into v_assignment;
  end if;

  update public.driver_assignments
     set status = 'cancelled', responded_at = now()
   where booking_id = p_booking_id
     and id <> v_assignment.id
     and status = 'offered';

  update public.bookings
     set status = 'assigned', assigned_at = now()
   where id = p_booking_id
   returning * into v_booking;

  insert into public.trips (booking_id, driver_id, status, fare_total, currency_code)
  values (p_booking_id, v_driver_id, 'pending', v_booking.fare_total, v_booking.currency_code)
  on conflict (booking_id) do nothing;

  update public.driver_profiles set is_available = false where id = v_driver_id;

  insert into public.booking_events (booking_id, event_type, actor_id, actor_role, payload)
  values (p_booking_id, 'driver_assigned', v_driver.user_id, 'driver',
          jsonb_build_object('driver_id', v_driver_id,
                             'distance_to_pickup_km', v_assignment.distance_to_pickup_km));

  insert into public.notifications (user_id, type, title, body, data)
  values (v_booking.rider_id, 'driver_assigned', 'Driver on the way',
          format('%s has accepted your ride.', v_driver.full_name),
          jsonb_build_object('booking_id', v_booking.id, 'driver_id', v_driver_id));

  return v_booking;
exception
  when unique_violation then
    raise exception 'BOOKING_ALREADY_ASSIGNED' using errcode = 'unique_violation';
end;
$$;

-- ---------------------------------------------------------------------------
-- Driver rejects an offer; dispatch immediately retries with another driver.
-- ---------------------------------------------------------------------------
create or replace function public.reject_booking(p_booking_id uuid, p_reason text default null)
returns public.bookings
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid := public.current_driver_id();
  v_booking public.bookings;
begin
  if v_driver_id is null then
    raise exception 'DRIVER_PROFILE_REQUIRED' using errcode = 'insufficient_privilege';
  end if;

  select * into v_booking from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'BOOKING_NOT_FOUND' using errcode = 'no_data_found';
  end if;

  update public.driver_assignments
     set status = 'rejected', responded_at = now()
   where booking_id = p_booking_id and driver_id = v_driver_id and status = 'offered';

  insert into public.booking_events (booking_id, event_type, actor_role, payload)
  values (p_booking_id, 'driver_rejected', 'driver',
          jsonb_build_object('driver_id', v_driver_id, 'reason', p_reason));

  return public.dispatch_booking(p_booking_id);
end;
$$;
